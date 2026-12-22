/**
 * WHY: one moving weather frame for low mist and rising clouds. World placement,
 * history validity and light cache decisions are made here, once per view.
 */
import type { View, Vec3 } from '../camera.ts';
import type { Air } from './air.ts';
import type { Gpu } from './device.ts';
import type { Records } from './layout.ts';
import { opticalBatch } from './optical.ts';
import { COMMON } from './programs.ts';
import { pageDirectory } from './weather-pages.ts';
import { PROFILES, weatherPasses, type Quality, type Receivers, type Shadows } from './weather-passes.ts';

const EARTH_CEILING = Number(/const EARTH_CEILING\s*=\s*([\d.]+)/.exec(COMMON)![1]);
const dot = (a: Vec3, b: Vec3) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
const unit = (a: Vec3): Vec3 => { const d = Math.hypot(...a) || 1; return [a[0] / d, a[1] / d, a[2] / d]; };
const cross = (a: Vec3, b: Vec3): Vec3 => [a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0]];
const delta = (a: Vec3, b: Vec3): Vec3 => [a[0]-b[0], a[1]-b[1], a[2]-b[2]];
type Past = {
    view: View; travel: number; cross: number; aspect: number; axis: number[]; sun: Vec3;
    water: number[]; base: number; lift: number; switches: string;
};
const close = (a: number[], b: number[], scale: number) =>
    a.length === b.length && a.every((v, i) => Math.abs(v - b[i]!) <= scale);

export interface SmokePuff {
    /** Tangent metres relative to the emitter. Rate is unit-strength extinction per metre. */
    centre: Vec3;
    radius: number;
    rate: number;
}

export class Fog {
    enabled = false;
    density = 0.92;
    plume = 0;
    smokeG = 0.35;
    puffs: SmokePuff[] = [];
    showPuffs = false;
    vent?: [number, number];
    depth = 135;
    lift = 0;
    cloud = 1;
    base = 820;
    thickness = 1260;
    coverage = 0.54;
    wind = 14;
    bearing = 0;
    scatter = 1;
    shafts = 1;
    convection = 0.72;
    cloudDetail = 1;
    temporal = true;
    paused = false;
    landed = false;
    private raisedBase = this.base;
    private transitioning = false;
    debug = 0;
    section = false;
    datum = 0;
    direction: Vec3 = [1, 0, 0];
    readonly quality: Quality;
    /** Geographic north at the landing site, also the top of the orbit view. */
    north: Vec3 = [0, 0, 1];
    private travel = 0;
    private cross = 0;
    private seconds = 0;
    private pending = 0;
    private advance = -1;
    private seed = true;
    private phase = 0;
    cut = true;
    private source?: Vec3;
    private freshSmoke = false;
    private smokeTime = 0;
    private smokePending = 0;
    private smokeStep = 0;
    private beamKey = "";
    private projectSmoke = false;
    private inPatch = false;
    private pageDrift: Vec3 = [0,0,0];
    private planet = false;
    private lightAnchor?: Vec3;
    private active = false;
    private rays = false;
    private frozenView = '';
    private unchanged = false;
    private lastDepth?: GPUTexture;
    private current = 0;
    private refresh = true;
    private cache: number[] = [];
    private cachedShear = Infinity;
    private past?: Past;
    private readonly gpu: Gpu;
    private inputs: Receivers;
    private passes?: Awaited<ReturnType<typeof weatherPasses>>;

    constructor(gpu: Gpu) {
        this.gpu = gpu;
        const choice = typeof location === 'undefined' ? null : new URLSearchParams(location.search).get('quality');
        this.quality = choice === 'fast' || choice === 'ultra' ? choice : 'balanced';
        // Marbles and plain diagnostic scenes only need valid empty bindings.
        const none = gpu.device.createTexture({
            label: 'clear air', dimension: '3d', size: [1, 1, 1], format: 'rgba16float', usage: GPUTextureUsage.TEXTURE_BINDING,
        }).createView();
        const repeat = gpu.device.createSampler({
            magFilter: 'linear', minFilter: 'linear', mipmapFilter: 'linear',
            addressModeU: 'repeat', addressModeV: 'repeat', addressModeW: 'repeat',
        });
        this.inputs = { near: none, far: [none], optical: none, repeat, shafts: none, grain: none, world: none, directory: pageDirectory(gpu) };
    }

    batch(frame: GPUBuffer, air: Air, input: GPUBuffer, output: GPUBuffer) {
        if (!this.passes) throw Error('Load weather before tracing');
        return opticalBatch(this.gpu, frame, air, this.passes, input, output);
    }

    get bindings(): Receivers { return this.inputs; }
    get localWeather(): boolean { return this.active; }
    get index(): number { return this.current; }
    get bytes(): number { return this.passes?.bytes ?? 0; }

    inspect(encoder: GPUCommandEncoder, image: GPUTexture): void {
        if (this.section && this.planet) this.passes?.tree?.inspect(encoder, image);
    }

    orient(reference: Vec3): void {
        const up = unit(reference);
        this.direction = Math.hypot(up[0], up[2]) > 1e-6 ? unit([-up[2],0,up[0]]) : [1,0,0];
        this.north = unit(cross(this.direction, up));
    }

    async reference(stride: number, frame: GPUBuffer, depth: GPUTexture, seen?: GPUBuffer): Promise<number[]> {
        if (!this.passes) throw new Error('Load weather before checking it');
        const { reference } = await import('../check/weather-reference.ts');
        return reference(this.gpu, frame, this.passes.grain, this.inputs.repeat, depth, stride, this.passes.field,
            this.passes.referenceWorld, seen ?? this.passes.noHits);
    }

    async load(frame: GPUBuffer, air: Air, shadows: Shadows, planet = false): Promise<void> {
        this.passes = await weatherPasses(this.gpu, this.quality, frame, air, shadows, this.inputs.repeat, planet);
        this.inputs = this.passes.receivers;
        this.cache = [];
        this.past = undefined;
        this.seed = true;
    }

    attachGround(ground: { nodes: GPUBuffer; field: GPUBuffer }): void {
        this.passes?.globe?.attach(ground);
    }

    setTerrain(floor: (x: number, z: number) => number): void {
        this.passes?.climate?.setTerrain(floor);
        this.seed = true;
    }

    setBase(metres: number): void {
        this.transitioning = this.landed = false;
        this.base = metres;
    }

    descend(): void {
        if (!this.landed) this.raisedBase = this.base;
        this.landed = !this.landed;
        this.transitioning = true;
    }

    /** Drop a persistent emitter several strides in front of the viewer. */
    ignite(view: View): void {
        const up = unit(view.eye);
        const heading = unit(cross(up, view.right));
        this.source = view.eye.map((x, i) => x + heading[i]! * 3.25 - up[i]! * 1.1) as Vec3;
        this.freshSmoke = true;
        this.smokeTime = this.smokePending = 0;
        this.enabled = true;
        if (this.plume <= 0) this.plume = 1.4;
    }

    step(seconds: number): void {
        if (!this.enabled || this.paused) return;
        if (this.plume > 0) this.smokePending += seconds;
        const angle = this.bearing * Math.PI / 180;
        this.travel += this.wind * seconds * Math.cos(angle);
        this.cross += this.wind * seconds * Math.sin(angle);
        if (Math.abs(this.wind) > 1e-6) {
            this.seconds += seconds;
            this.pending += seconds;
        }
        if (this.transitioning) {
            const target = this.landed ? -0.18 * this.thickness : this.raisedBase;
            const delta = target - this.base;
            const step = seconds * Math.min(195, 14 + 1.5 * Math.abs(delta));
            this.base += Math.sign(delta) * Math.min(Math.abs(delta), step);
            if (Math.abs(delta) <= step) this.transitioning = false;
        }
    }

    write(r: Records, view: View, altitude: number, sun: Vec3, aspect: number, shift: readonly [number, number],
        allowed = true, flat = false, shadows = true): void {
        const y = flat ? altitude - this.datum : altitude;
        const cover = Math.max(0, Math.min(1, this.coverage));
        const cloud = cover > 0 ? Math.max(0, this.cloud) : 0;
        const fog = Math.max(0, this.density);
        const highest = Math.max(this.lift + this.depth, this.base + this.thickness);
        const use = allowed && this.enabled && !!this.passes;
        const plume = Math.max(0, this.plume);
        const live = use && fog + cloud + plume > 0;
        this.planet = live && !flat;
        const limit = Math.max(this.lift + this.depth + 10500, this.base + this.thickness + EARTH_CEILING);
        this.active = live && y < (flat ? highest : limit) + 28672;
        r.set('planet', +this.planet);
        r.set('land_limit', limit);
        this.smokeStep = 0;
        this.projectSmoke = false;
        this.inPatch = false;
        r.set('puff_count', 0);
        r.set('plume', this.active && flat ? plume * 0.014 : 0);
        r.set('fog_density', this.active || this.planet ? fog * 0.006 : 0);
        r.set('cloud_density', this.active || this.planet ? cloud * 0.012 : 0);
        if (!this.active && !this.planet) {
            this.cut = !!this.past;
            this.past = undefined;
            this.frozenView = '';
            return;
        }
        this.advance = this.seed ? -1 : this.pending >= 0.125 ? Math.min(0.5, this.pending) : 0;
        const up: Vec3 = flat ? [0, 1, 0] : unit(view.eye);
        // The wind axis stays fixed in space even while the view crosses a pole.
        const tangent = cross([0, -1, 0], up);
        const east = flat ? this.direction : Math.hypot(...tangent) > 1e-6 ? unit(tangent) : [1, 0, 0] as Vec3;
        const north = unit(cross(east, up));
        if (this.planet) {
            const rot = (a: number, b: number): Vec3 => this.direction.map((v, i) => v * b - this.north[i]! * a) as Vec3;
            const displacement = rot(this.travel, this.cross);
            const drift = cross(displacement, up);
            const angle = this.bearing * Math.PI / 180;
            if (this.advance !== 0) this.pageDrift = displacement;
            r.set('page_drift', this.pageDrift);
            r.set('world_drift', displacement);
            r.set('globe_eye', delta(view.eye, drift).map(x => x % 65536));
            const spin = rot(this.wind * Math.cos(angle), this.wind * Math.sin(angle));
            r.set('spin', spin);
            if (this.active && plume > 0) {
                if (!this.source && y < 10500) this.ignite(view);
                if (this.source) {
                    const rel = delta(this.source, view.eye);
                    const velocity = cross(spin, up);
                    const fade = Math.max(0, Math.min(1, (85 - Math.hypot(...rel)) / 35));
                    this.smokeStep = fade > 0 ? this.freshSmoke ? -1/30 : Math.min(1/15, this.smokePending) : 0;
                    this.smokeTime += Math.abs(this.smokeStep);
                    r.set('smoke_time', this.smokeTime);
                    r.set('smoke_dt', this.smokeStep);
                    r.set('smoke_wind', [dot(velocity, east), dot(velocity, north)]);
                    r.set('smoke_site', [dot(rel, east), dot(rel, up), dot(rel, north)]);
                    r.set('plume', fade * plume * 1.8);
                    const t = this.smokeTime;
                    const layers: SmokePuff[] = this.showPuffs ? [
                        { centre: [0.38*Math.sin(t), 0.58, 0], radius: 0.34, rate: 1.2 },
                        { centre: [0, 0.77+0.25*Math.cos(1.4*t), 0.08], radius: 0.27, rate: 1.8 },
                        { centre: [-0.2, 0.45, 0.36*Math.sin(2*t)], radius: 0.08, rate: 4 },
                    ] : this.puffs;
                    if (layers.length > 4) throw Error('Four compact bases fit in a local smoke patch');
                    const weights = [0, 0, 0, 0];
                    const shape: number[] = [];
                    layers.forEach(({ centre, radius, rate }, i) => {
                        const [x, y, z] = centre;
                        if (![...centre, radius, rate].every(Number.isFinite) || radius <= 0 || rate < 0 ||
                            Math.max(Math.abs(x), Math.abs(y-2.04), Math.abs(z)) + radius > 3) {
                            throw Error('Smoke bases must fit entirely inside the six metre patch');
                        }
                        r.set('puff'+i, [...centre, radius]);
                        weights[i] = rate;
                        shape.push(...centre, radius, rate);
                    });
                    r.set('puff_count', layers.length);
                    r.set('puff_rate', weights);
                    const key = [dot(east, sun), dot(up, sun), dot(north, sun), fade * plume, ...shape].join('/');
                    this.inPatch = fade > 0;
                    this.projectSmoke = fade > 0 && (this.smokeStep !== 0 || key !== this.beamKey);
                    if (this.projectSmoke) this.beamKey = key;
                }
            }
        } else if (plume > 0) {
            this.vent ??= [-225, -690];
            r.set('vent', this.vent);
        }
        const sunlight: Vec3 = [dot(east, sun), dot(up, sun), dot(north, sun)];
        const shear = 165 * Math.sin((this.travel + this.cross * 0.72) / 1100);
        const wind = this.bearing * Math.PI / 180 + (this.wind < 0 ? Math.PI : 0);
        r.set('weather_drift', [this.travel % 16384, this.cross % 16384]);
        r.set('wind_axis', [Math.cos(wind), Math.sin(wind)]);
        r.set('weather_time', this.seconds);
        r.set('has_relief', flat ? 1 : 0);
        r.set('climate_step', this.advance);
        // Changes are expressed in units of the smallest visible change for the
        // deep light map. Accumulate against the last rebuild, not the last frame.
        const detail = Math.max(0, Math.min(1, this.cloudDetail));
        const water = [fog * 50, this.depth / 5, cloud * 60, this.thickness / 18, cover * 200, detail * 100,
            this.convection * 80, wind * 100, plume * 60, ...(this.vent ?? []), +!!cloud * 10, +!!fog * 10, +!!plume * 10];
        const offset = this.lightAnchor ? delta(this.lightAnchor, view.eye) : [0, 0, 0] as Vec3;
        const chart = [dot(offset, east), dot(offset, north)];
        const key = [...water, ...(flat ? [] : [this.lift / 2, this.base / 6]), ...sunlight.map(v => v * 2048)];
        const still = this.paused || this.wind === 0;
        this.refresh = (!flat && (!this.lightAnchor || Math.hypot(...chart) > 24)) || this.advance !== 0 || !close(this.cache, key, still ? 0 : 1)
            || Math.abs(this.cachedShear - shear) > (still ? 0 : 1.5);
        if (this.refresh && this.active) {
            this.cache = key;
            this.cachedShear = shear;
            this.lightAnchor = [...view.eye];
        }
        r.set('light_offset', this.refresh ? [0, 0] : chart);

        r.set('fog_origin', !flat ? [0, y, 0] : [(dot(view.eye, east) - this.travel) % 16384, y, (dot(view.eye, north) - this.cross) % 16384]);
        r.set('fog_top', this.lift + 0.77 * this.depth);
        r.set('fog_depth', Math.max(1, this.depth));
        r.set('cloud_base', this.base);
        r.set('cloud_depth', Math.max(1, this.thickness));
        r.set('weather_east', east);
        r.set('weather_north', north);
        r.set('weather_sun', sunlight);
        r.set('shear', shear);
        r.set('coverage', cover);
        r.set('scatter', this.scatter);
        this.rays = shadows && this.shafts > 0 && sunlight[1] > -0.065;
        r.set('shafts', this.rays ? this.shafts : 0);
        r.set('convection', this.convection);
        r.set('cloud_detail', detail);
        r.set('weather_step', PROFILES[this.quality].step);
        r.set('weather_debug', this.debug);
        r.set('smoke_g', Math.max(-0.9, Math.min(0.9, this.smokeG)));

        if (!this.active) {
            this.past = undefined;
            this.lightAnchor = undefined;
            this.cut = false;
            return;
        }
        const past = this.past;
        const dx = this.travel - (past?.travel ?? this.travel);
        const dz = this.cross - (past?.cross ?? this.cross);
        const translation = flat ? east.map((x,k) => x*dx + north[k]!*dz)
            : cross(this.direction.map((v,k) => v*dz - this.north[k]!*dx) as Vec3, up);
        const motion = view.eye.map((v, k) => past ? v - past.view.eye[k]! - translation[k]! : 0);
        const switches = [this.datum, this.scatter, this.shafts, shadows, this.temporal, this.debug, this.paused].join('/');
        // Only the static valley is safe to reuse. Streamed ground and sun charts can
        // arrive beneath a motionless camera on the planet.
        const frozen = flat && still
            ? [water, switches, this.lift, this.base, this.travel, this.cross, this.seconds, view.eye, view.ahead, view.right, view.fov, aspect, sun].join('/') : '';
        this.unchanged = !!frozen && this.frozenView === frozen && !this.refresh;
        this.frozenView = frozen;
        const base = this.base + this.thickness * 0.45;
        const lift = this.lift + this.depth * 0.2;
        this.cut = !past || dot(past.view.ahead, view.ahead) < 0.93 || Math.hypot(...motion) >= 85
            || dot(past.sun, sun) < 0.998 || past.view.fov !== view.fov || past.aspect !== aspect
            || switches !== past.switches || !close(water, past.water, 3)
            || Math.abs(base - past.base) > 28 || Math.abs(lift - past.lift) > 12;
        const valid = past && this.temporal && !still && !this.cut && dot(past.sun, sun) > 0.99998;
        r.set('history', valid ? 0.84 : 0);
        r.set('weather_phase', this.phase++ % 1024);
        if (past) {
            const fy = 0.5 / Math.tan(0.5 * past.view.fov);
            r.set('old_fx', fy / past.aspect);
            r.set('old_fy', fy);
            r.set('old_axis', past.axis);
            r.set('old_ahead', past.view.ahead);
            r.set('old_right', past.view.right);
            r.set('old_up', past.view.up);
            r.set('weather_motion', motion);
            r.set('deck_motion', [lift - past.lift, base - past.base]);
        }
        this.past = {
            view: { ...view, eye: [...view.eye] }, travel: this.travel, cross: this.cross, aspect, sun, water, switches, base, lift,
            axis: [0.5 + shift[0], 0.5 + shift[1]],
        };
    }

    resetMotion(distance = 0): void {
        this.travel = distance;
        this.cross = this.seconds = this.pending = 0;
        this.seed = true;
        this.phase = 0;
        this.cache = [];
        this.past = undefined;
    }

    light(encoder: GPUCommandEncoder, named: (label: string) => GPUComputePassDescriptor): void {
        if ((this.active || this.planet) && this.advance !== 0) {
            if (this.planet) this.passes?.globe?.step(encoder, named('weather globe'));
            else this.passes?.climate?.step(encoder, named('weather climate'));
            this.seed = false;
            this.pending = 0;
        }
        if (this.planet) this.passes?.tree?.pages.update(encoder, named, this.advance !== 0);
        if (this.active && this.planet) this.passes?.globe?.relief(encoder, named('weather relief'));
        if (this.active && this.smokeStep !== 0) {
            this.passes?.smoke?.step(encoder, named('weather smoke'));
            this.freshSmoke = false;
            this.smokePending = 0;
        }
        if (this.projectSmoke) this.passes?.project(encoder, named);
        if (this.active && this.planet) this.passes?.tree?.build(encoder, named);
        if (this.active && this.refresh) this.passes?.light(encoder, named);
        if (this.inPatch) this.passes?.incident?.solve(encoder, named('weather exchange'));
    }

    draw(encoder: GPUCommandEncoder, named: (label: string) => GPUComputePassDescriptor, depth: GPUTexture, seen?: GPUBuffer): void {
        if (!this.active || (this.unchanged && this.lastDepth === depth)) return;
        this.lastDepth = depth;
        this.current = 1 - this.current;
        this.passes?.draw(encoder, named, this.current, depth, this.rays, seen);
    }
}
