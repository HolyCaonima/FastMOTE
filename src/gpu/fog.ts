/**
 * WHY: one moving weather frame for low mist and rising clouds. World placement,
 * history validity and light cache decisions are made here, once per view.
 */
import type { View, Vec3 } from '../camera.ts';
import type { Air } from './air.ts';
import type { Gpu } from './device.ts';
import type { Records } from './layout.ts';
import { PROFILES, weatherPasses, type Quality, type Receivers, type Shadows } from './weather-passes.ts';

const dot = (a: Vec3, b: Vec3) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
const unit = (a: Vec3): Vec3 => { const d = Math.hypot(...a) || 1; return [a[0] / d, a[1] / d, a[2] / d]; };
type Past = {
    view: View; travel: number; cross: number; aspect: number; axis: number[]; sun: Vec3;
    water: number[]; base: number; lift: number; switches: string;
};
const close = (a: number[], b: number[], scale: number) =>
    a.length === b.length && a.every((v, i) => Math.abs(v - b[i]!) <= scale);

export class Fog {
    enabled = false;
    density = 0.92;
    plume = 0;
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
    temporal = true;
    paused = false;
    landed = false;
    private raisedBase = this.base;
    private transitioning = false;
    debug = 0;
    datum = 0;
    direction: Vec3 = [1, 0, 0];
    readonly quality: Quality;
    private north: Vec3 | null = null;
    private travel = 0;
    private cross = 0;
    private seconds = 0;
    private pending = 0;
    private advance = -1;
    private seed = true;
    private phase = 0;
    cut = true;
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
        this.inputs = { near: none, far: [none], optical: none, repeat, shafts: none, grain: none };
    }

    get bindings(): Receivers { return this.inputs; }
    get index(): number { return this.current; }
    get bytes(): number { return this.passes?.bytes ?? 0; }

    async reference(stride: number, frame: GPUBuffer, depth: GPUTexture): Promise<number[]> {
        if (!this.passes) throw new Error('Load weather before checking it');
        const { reference } = await import('../check/weather-reference.ts');
        return reference(this.gpu, frame, this.passes.grain, this.inputs.repeat, depth, stride, this.passes.climate.view);
    }

    async load(frame: GPUBuffer, air: Air, shadows: Shadows): Promise<void> {
        this.passes = await weatherPasses(this.gpu, this.quality, frame, air, shadows, this.inputs.repeat);
        this.inputs = this.passes.receivers;
        this.cache = [];
        this.past = undefined;
        this.seed = true;
    }

    setTerrain(floor: (x: number, z: number) => number): void {
        this.passes?.climate.setTerrain(floor);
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

    step(seconds: number): void {
        if (!this.enabled || this.paused) return;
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
        const y = altitude - this.datum;
        const cover = Math.max(0, Math.min(1, this.coverage));
        const cloud = cover > 0 ? Math.max(0, this.cloud) : 0;
        const fog = Math.max(0, this.density);
        const highest = Math.max(this.lift + this.depth, this.base + this.thickness);
        const use = allowed && this.enabled && !!this.passes;
        const shell = Math.max(0.1, (this.datum + this.base + this.thickness * 0.53) * 0.001);
        r.set('shell', [cover, shell, use && !flat ? cloud * this.thickness * 0.0025 : 0, altitude * 0.001 - shell]);
        if (use && !flat) {
            const drift = this.direction.map((x, i) => (x * this.travel + (this.north?.[i] ?? 0) * this.cross) * 0.001);
            r.set('shell_wind', drift);
        }
        const plume = Math.max(0, this.plume);
        this.active = use && (fog + cloud + plume > 0) && y < highest + 28672;
        r.set('plume', this.active ? plume * 0.014 : 0);
        r.set('fog_density', this.active ? fog * 0.006 : 0);
        r.set('cloud_density', this.active ? cloud * 0.012 : 0);
        if (!this.active) { this.cut = !!this.past; this.past = undefined; this.frozenView = ''; return; }
        const up: Vec3 = flat ? [0, 1, 0] : unit(view.eye);
        const east = this.direction;
        // Anchor the local tangent chart once. Re-centring it on every step would
        // make the noise move with the eye at planetary coordinates.
        this.north ??= unit([east[1] * up[2] - east[2] * up[1], east[2] * up[0] - east[0] * up[2], east[0] * up[1] - east[1] * up[0]]);
        const north = this.north;
        if (plume > 0) {
            this.vent ??= flat ? [-225, -690] : [dot(view.eye, east), dot(view.eye, north)];
            r.set('vent', this.vent);
        }
        const sunlight: Vec3 = [dot(east, sun), dot(up, sun), dot(north, sun)];
        const shear = 165 * Math.sin((this.travel + this.cross * 0.72) / 1100);
        const wind = this.bearing * Math.PI / 180 + (this.wind < 0 ? Math.PI : 0);
        r.set('weather_drift', [this.travel % 16384, this.cross % 16384]);
        r.set('wind_axis', [Math.cos(wind), Math.sin(wind)]);
        r.set('weather_time', this.seconds);
        r.set('has_relief', flat ? 1 : 0);
        this.advance = this.seed ? -1 : this.pending >= 0.125 ? Math.min(0.5, this.pending) : 0;
        r.set('climate_step', this.advance);
        // Changes are expressed in units of the smallest visible change for the
        // deep light map. Accumulate against the last rebuild, not the last frame.
        const water = [fog * 50, this.depth / 5, cloud * 60, this.thickness / 18, cover * 200,
            this.convection * 80, wind * 100, plume * 60, ...(this.vent ?? []), +!!cloud * 10, +!!fog * 10, +!!plume * 10];
        const key = [...water, ...sunlight.map(v => v * 2048)];
        const still = this.paused || this.wind === 0;
        this.refresh = this.advance !== 0 || !close(this.cache, key, still ? 0 : 1)
            || Math.abs(this.cachedShear - shear) > (still ? 0 : 1.5);
        if (this.refresh) { this.cache = key; this.cachedShear = shear; }

        r.set('fog_origin', [(dot(view.eye, east) - this.travel) % 16384, y, (dot(view.eye, north) - this.cross) % 16384]);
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
        r.set('weather_step', PROFILES[this.quality].step);
        r.set('weather_debug', this.debug);

        const past = this.past;
        const motion = view.eye.map((v, k) => past ? v - past.view.eye[k]! - east[k]! * (this.travel - past.travel)
            - north[k]! * (this.cross - past.cross) : 0);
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
        if (this.active && this.advance !== 0) {
            this.passes?.climate.step(encoder, named('weather climate'));
            this.seed = false;
            this.pending = 0;
        }
        if (this.active && this.refresh) this.passes?.light(encoder, named);
    }

    draw(encoder: GPUCommandEncoder, named: (label: string) => GPUComputePassDescriptor, depth: GPUTexture): void {
        if (!this.active || (this.unchanged && this.lastDepth === depth)) return;
        this.lastDepth = depth;
        this.current = 1 - this.current;
        this.passes?.draw(encoder, named, this.current, depth, this.rays);
    }
}
