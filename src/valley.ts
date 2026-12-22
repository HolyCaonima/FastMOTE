/**
 * WHY: an isolated weather scene, always the same valley, without streaming bricks.
 * It exercises the planet's sky, shadow coordinates and participating media.
 */
import { Camera, type Vec3 } from './camera.ts';
import { fogControls } from './fog-controls.ts';
import { Air, exposureFor, hazeRange } from './gpu/air.ts';
import { ON_HAND, SUN_SIZE } from './gpu/charts.ts';
import { NoGpu, openGpu, type Gpu } from './gpu/device.ts';
import { Fog } from './gpu/fog.ts';
import { woodland } from './gpu/woodland.ts';
import { Upscaler } from './gpu/upscaler.ts';
import { Records, structLayout } from './gpu/layout.ts';
import { COMMON, bind, computeProgram, shaderModule, shaderText } from './gpu/programs.ts';
import { PassTimer } from './gpu/timing.ts';
import type { Loading } from './loading.ts';
import { byId, Panel, showTrouble } from './panel.ts';
import { Day } from './world/day.ts';
import { RADIUS } from './world/ground.ts';
import { approach } from './valley-flight.ts';

const SIDE = 1025;
const SUN_HALF = 5200;

/** Read the static mesh once for flying just above the surface, without a readback on each frame. */
async function makeValley(gpu: Gpu, mesh: GPUBuffer): Promise<(x: number, z: number) => number> {
    const { device } = gpu;
    const bake = await computeProgram(gpu, 'valley-bake');
    const copy = device.createBuffer({ size: mesh.size, usage: GPUBufferUsage.COPY_DST | GPUBufferUsage.MAP_READ });
    const encoder = device.createCommandEncoder();
    const pass = encoder.beginComputePass();
    pass.setPipeline(bake);
    pass.setBindGroup(0, bind(gpu, bake, mesh));
    pass.dispatchWorkgroups(Math.ceil(SIDE / 8), Math.ceil(SIDE / 8));
    pass.end();
    encoder.copyBufferToBuffer(mesh, 0, copy, 0, mesh.size);
    device.queue.submit([encoder.finish()]);
    await copy.mapAsync(GPUMapMode.READ);
    const vertices = new Float32Array(copy.getMappedRange());
    const axis = Float32Array.from({ length: SIDE }, (_, i) => vertices[4 * i]!);
    const heights = Float32Array.from({ length: SIDE * SIDE }, (_, i) => vertices[4 * i + 1]!);
    copy.unmap();
    copy.destroy();
    const cell = (value: number): number => {
        let a = 0, b = SIDE - 1;
        while (a + 1 < b) {
            const m = (a + b) >> 1;
            if (axis[m]! < value) a = m; else b = m;
        }
        return a;
    };
    return (x, z) => {
        const i = cell(x), j = cell(z);
        const u = (x - axis[i]!) / (axis[i + 1]! - axis[i]!);
        const v = (z - axis[j]!) / (axis[j + 1]! - axis[j]!);
        const k = j * SIDE + i;
        return (u + v <= 1 ? heights[k]! * (1 - u - v) + heights[k + 1]! * u + heights[k + SIDE]! * v
            : heights[k + SIDE + 1]! * (u + v - 1) + heights[k + 1]! * (1 - v) + heights[k + SIDE]! * (1 - u));
    };
}

export async function valley(loading: Loading): Promise<void> {
    const canvas = byId<HTMLCanvasElement>('view');
    document.title = 'mote.gs · Clouds and fog';
    canvas.setAttribute('aria-label', 'Moving clouds casting shadows through fog in a mountain valley');
    byId('help').textContent = 'Click to look around, Esc to release. W A S D to fly, Space up, C down. Shift faster, wheel sets speed. H hides the panel.';
    const context = canvas.getContext('webgpu');
    const gpu = await openGpu(showTrouble, 'valley');
    if (!context) throw new NoGpu('The browser would not draw WebGPU on this page.');
    loading.detail('card', gpu.card);
    loading.begin('shaders');
    const { device } = gpu;
    const format = navigator.gpu.getPreferredCanvasFormat();
    context.configure({ device, format, alphaMode: 'opaque' });
    const air = new Air(gpu);
    const resolve = new Upscaler(gpu, format);
    resolve.most = 8;
    resolve.sharpness = 0.28;
    const fog = new Fog(gpu);
    const frame = new Records(structLayout(COMMON, 'Frame'));
    const chart = new Records(structLayout(shaderText('chart'), 'Chart'), ON_HAND);
    const uniform = (r: Records) => device.createBuffer({ size: r.bytes.byteLength, usage: GPUBufferUsage.UNIFORM | GPUBufferUsage.COPY_DST });
    const f = uniform(frame), charts = uniform(chart);
    const mesh = device.createBuffer({ label: 'valley', size: SIDE * SIDE * 16, usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_SRC });
    const map = device.createTexture({
        label: 'valley sun', size: [SUN_SIZE, SUN_SIZE], format: 'depth16unorm',
        usage: GPUTextureUsage.RENDER_ATTACHMENT | GPUTextureUsage.TEXTURE_BINDING,
    });
    const depths = map.createView({ dimension: '2d-array' });
    const nearer = device.createSampler({ compare: 'less', magFilter: 'linear', minFilter: 'linear' });
    const linear = device.createSampler({ magFilter: 'linear', minFilter: 'linear' });
    const [module] = await Promise.all([
        shaderModule(gpu, 'valley'), air.load(f), fog.load(f, air, [charts, depths, nearer]), resolve.load(),
    ]);
    const pipeline = (vertex: string, fragment?: string) => device.createRenderPipelineAsync({
        label: vertex, layout: 'auto', primitive: { topology: 'triangle-strip' }, vertex: { module, entryPoint: vertex },
        fragment: fragment ? { module, entryPoint: fragment, targets: [{ format: fragment === 'display' ? format : 'rgba16float' }] } : undefined,
        depthStencil: vertex === 'far_corner' && fragment !== 'sky_colour' ? undefined : {
            format: fragment ? 'depth32float' : 'depth16unorm',
            depthWriteEnabled: fragment !== 'sky_colour', depthCompare: 'greater-equal',
        },
    });
    const [sun, land, sky, display, integrate] = await Promise.all([
        pipeline('shadow'), pipeline('project', 'ground'), pipeline('far_corner', 'sky_colour'), pipeline('far_corner', 'display'),
        pipeline('far_corner', 'integrate'),
    ]);
    const [t, m, w, a, l] = air.looks;
    const sunGroup = bind(gpu, sun, f, mesh, charts);
    const { near, far, optical, repeat, shafts } = fog.bindings;
    const landGroup = bind(gpu, land, f, mesh, charts, depths, nearer, t!, null, w!, linear, a!, l!, null, null, optical, repeat);
    // The shared sky shader also binds the angular layers of the haze volumes.
    const skyGroup = bind(gpu, sky, f, null, null, null, null, t!, m!, null, linear, a!, l!);
    loading.begin('ground');
    const floor = await makeValley(gpu, mesh);
    fog.setTerrain(floor);
    const camera = new Camera();
    camera.attach(canvas);
    camera.speed = 85;
    const options = new URLSearchParams(location.search);
    const forest = options.get('trees') === '0' ? null : await woodland(gpu, f, floor, [charts, depths, nearer], air, fog.bindings);
    let flying = false, elapsed = 0, descending = false, ceiling = 0;
    const stop = () => { flying = descending = false; };
    const go = (eye: Vec3, towards: Vec3) => { stop(); camera.look(eye, towards); };
    const home = () => go([-400, 260, -1500], [500, 380, 550]);
    const inside = () => go([0, 52, 0], [200, 60, 460]);
    const above = () => go([-420, Math.min(3960, fog.datum + fog.base + fog.thickness + 440), -1800], [100, 1130, 1150]);
    const cloud = () => go([-350, fog.datum + fog.base + fog.thickness * 0.25, -1450], [0, fog.datum + fog.base + fog.thickness * 0.36, 250]);
    const tour = () => { descending = false; flying = !flying; elapsed = 0; };
    const descend = () => {
        flying = false;
        descending = !descending;
        ceiling = fog.datum + fog.base + fog.thickness;
        elapsed = 0;
    };
    canvas.addEventListener('pointerdown', stop);
    const day = new Day([1, 0, 0], 16.62);
    let shadows = true;
    fog.datum = 25;
    fog.depth = 150;
    fog.resetMotion(options.get('tour') === 'descent' ? 220 : 900);
    const weather = fogControls(fog, day, (v) => day.set(v));
    const viewName = options.get('view');
    if (viewName === 'above') above();
    else if (viewName === 'cloud') cloud();
    else if (viewName === 'inside') inside();
    else home();
    if (options.get('tour') === '1') tour();
    if (options.get('tour') === 'descent') descend();
    const panel = new Panel([
        ...weather.controls,
        { label: 'Valley', key: 'R', act: home, quick: true },
        { label: 'Fog', key: 'F', act: inside, quick: true },
        { label: 'Cloud base', key: 'B', act: cloud, quick: true },
        { label: 'Cloud tops', key: 'O', act: above, quick: true },
        { label: 'Fly through', key: 'P', state: () => flying, act: tour, quick: true },
        { label: 'Descend to river', key: 'G', state: () => descending, act: descend, quick: true },
        { label: 'Transmittance', key: 'U', state: () => fog.debug !== 0, act: () => { fog.debug = fog.debug === 0 ? 1 : 0; }, quick: true },
        { label: 'Terrain and cloud shadows', key: 'X', state: () => shadows, act: () => { shadows = !shadows; } },
        { label: 'Let the day run', key: 'T', state: () => day.running, act: () => { day.running = !day.running; } },
    ], weather.slides);
    const timer = options.get('bench') === 'weather' && gpu.timed ? new PassTimer(gpu) : null;
    let depth: GPUTexture, colour: GPUTexture, picture: GPUTexture, composite: GPUBindGroup[][];
    const reference = options.has('reference') ? (stride: number) => fog.reference(stride, f, depth) : undefined;
    window.mote = { camera, fog, day, home, inside, above, cloud, tour, timer, card: gpu.card, errors: gpu.errors, reference };
    const fit = () => {
        const dpr = window.devicePixelRatio || 1;
        canvas.width = Math.max(1, Math.round(canvas.clientWidth * dpr));
        canvas.height = Math.max(1, Math.round(canvas.clientHeight * dpr));
        depth?.destroy();
        colour?.destroy();
        picture?.destroy();
        const target = { size: [canvas.width, canvas.height], usage: GPUTextureUsage.RENDER_ATTACHMENT | GPUTextureUsage.TEXTURE_BINDING };
        depth = device.createTexture({ ...target, format: 'depth32float' });
        colour = device.createTexture({ ...target, format: 'rgba16float' });
        picture = device.createTexture({ ...target, format: 'rgba16float' });
        composite = [display, integrate].map(program => far.map(out => bind(gpu, program, f, null, null, null, null, null, null, null, linear,
            null, null, near, out, null, null, colour.createView(), depth.createView(), shafts)));
    };
    new ResizeObserver(fit).observe(canvas);
    fit();

    let last = performance.now(), counted = last, frames = 0, mapped = NaN;
    const draw = (now: number) => {
        const dt = timer ? 1 / 60 : Math.min(Math.max(0, (now - last) / 1000), 0.1);
        last = now;
        weather.animate(dt);
        if (camera.held.size) stop();
        if (descending) {
            elapsed += dt;
            approach(camera, elapsed / 22, ceiling);
            if (elapsed >= 22) stop();
        } else if (flying) {
            elapsed += dt;
            const a = elapsed * Math.PI / 16;
            const u = (1 - Math.cos(a)) * 0.5;
            const h = 58 + (Math.min(fog.datum + fog.base + fog.thickness + 450, 3900) - 58) * u;
            const x = -335 - 155 * Math.sin(a), z = -1040 + 560 * Math.cos(a);
            camera.look([x, h, z], [x + 525, h + 150 - 900 * u + 255 * Math.sin(a), z + 1550]);
        } else camera.step(dt);
        const eye = camera.eye;
        for (const k of [0, 2] as const) eye[k] = Math.max(-3000, Math.min(3000, eye[k]));
        const ground = floor(eye[0], eye[2]);
        eye[1] = Math.min(4000, Math.max(ground + 1.8, eye[1]));
        const view = camera.view();
        if (day.running) day.step(dt);
        const [up, north, west] = day.sun;
        const light: Vec3 = [0.6 * west - 0.8 * north, up, 0.8 * west + 0.6 * north];
        const h = eye[1] * 0.001;
        frame.set('eye_rest', eye);
        frame.set('middle', [0, -RADIUS - eye[1], 0]);
        frame.set('high', h);
        const dust = 4.5;
        frame.set('haze', dust);
        frame.set('haze_far', Math.min(32, hazeRange(h)[1]));
        const exposure = exposureFor(up, h);
        frame.set('exposure', exposure);
        frame.set('sun', light);
        frame.set('flags', shadows ? 0 : 512);
        frame.set('width', canvas.width);
        frame.set('near', 0.1);
        frame.set('height', canvas.height);
        frame.set('right', view.right);
        frame.set('up', view.up);
        frame.set('ahead', view.ahead);
        const focal = 0.5 * canvas.height / Math.tan(0.5 * view.fov);
        frame.set('focal', focal);
        frame.set('deep', 1024);
        fog.step(dt);
        const aa = fog.temporal && !fog.paused && !fog.debug && Math.abs(fog.wind) > 1e-6;
        if (aa) resolve.size(canvas.width, canvas.height, canvas.width, canvas.height);
        const [dx, dy] = aa ? resolve.shift() : [0, 0];
        frame.set('shift', [dx, dy]);
        fog.write(frame, view, eye[1], light, canvas.width / canvas.height, [dx / canvas.width, dy / canvas.height], true, true, shadows);
        if (!aa || fog.cut) resolve.forget();
        device.queue.writeBuffer(f, 0, frame.bytes);
        // The depth texture is fixed in world space. Only the eye offset changes while flying.
        const d = Math.hypot(light[0], light[2]);
        chart.set('right', [light[2] / d, 0, -light[0] / d]);
        chart.set('up', [-up * light[0] / d, d, -up * light[2] / d]);
        chart.set('towards', light);
        chart.set('half_', SUN_HALF);
        chart.set('texel', 2 * SUN_HALF / SUN_SIZE);
        chart.set('offset', eye);
        device.queue.writeBuffer(charts, 0, chart.bytes);
        const encoder = device.createCommandEncoder();
        timer?.begin(true);
        const named = (label: string) => ({ label, ...timer?.pass(label) });
        const drawMesh = (pass: GPURenderPassEncoder, program: GPURenderPipeline, group: GPUBindGroup) => {
            pass.setPipeline(program);
            pass.setBindGroup(0, group);
            pass.draw(2 * SIDE, SIDE - 1);
        };
        if (shadows && mapped !== day.hours) {
            const pass = encoder.beginRenderPass({
                ...named('sun map'), colorAttachments: [],
                depthStencilAttachment: { view: map.createView(), depthClearValue: 0, depthLoadOp: 'clear', depthStoreOp: 'store' },
            });
            drawMesh(pass, sun, sunGroup);
            forest?.(pass, true);
            pass.end();
            mapped = day.hours;
        }
        air.draw(encoder, dust, named);
        fog.light(encoder, named);
        const pass = encoder.beginRenderPass({
            ...named('valley'),
            colorAttachments: [{ view: colour.createView(), loadOp: 'clear', storeOp: 'store' }],
            depthStencilAttachment: { view: depth.createView(), depthClearValue: 0, depthLoadOp: 'clear', depthStoreOp: 'store' },
        });
        drawMesh(pass, land, landGroup);
        forest?.(pass, false);
        pass.setPipeline(sky);
        pass.setBindGroup(0, skyGroup);
        pass.draw(3);
        pass.end();
        fog.draw(encoder, named, depth);
        const output = encoder.beginRenderPass({
            ...named('composite'),
            colorAttachments: [{ view: (aa ? picture : context.getCurrentTexture()).createView(), loadOp: 'clear', storeOp: 'store' }],
        });
        output.setPipeline(aa ? integrate : display);
        output.setBindGroup(0, composite[Number(aa)]![fog.index]!);
        output.draw(3);
        output.end();
        if (aa) {
            resolve.gather(encoder, named('temporal'), f, picture, view, focal, exposure);
            resolve.show(encoder, named('present'), f, context.getCurrentTexture().createView());
        }
        timer?.end(encoder);
        device.queue.submit([encoder.finish()]);
        timer?.collect();
        frames++;
        if (now - counted >= 250) {
            panel.rate(`${Math.round(frames * 1000 / (now - counted))} fps`);
            panel.row('Above ground', `${(eye[1] - ground).toFixed(1)} m`);
            panel.row('Weather textures', (fog.bytes / 1048576).toFixed(1) + ' MiB');
            panel.refresh();
            counted = now;
            frames = 0;
        }
        if (!timer) requestAnimationFrame(draw);
    };
    if (timer) {
        // Keep GPU clocks steady without building up a long queue. Only used by bench:weather.
        const batch = () => {
            for (let i = 0; i < 5; i++) draw(performance.now());
            void device.queue.onSubmittedWorkDone().then(() => setTimeout(batch, 0));
        };
        batch();
    } else draw(last);
    await loading.finish();
    panel.show();
    if (options.get('hud') === '0') {
        panel.toggle();
        byId('panel').hidden = true;
        byId('rate').hidden = true;
    }
    document.documentElement.dataset.ready = 'true';
}
