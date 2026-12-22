/** WHY: size the near grid and the far field independently of the screen. Keep
 * all weather textures and bindings alive across frames and canvas resizes. */
import type { Gpu } from './device.ts';
import type { Air } from './air.ts';
import { emptyWorld, planetWeather } from './planet-weather.ts';
import { pageDirectory } from './weather-pages.ts';
import { incidentField } from './exchange.ts';
import { makeSmoke } from './smoke.ts';
import { mediumTree, mediumNodeBytes, opticalBytes } from './medium-tree.ts';
import { makeClimate } from './climate.ts';
import { bind, computeProgram, shaderModule, shaderText } from './programs.ts';

export const PROFILES = {
    fast:     { near: [160, 90], far: [384, 216], light: [128, 16], step: 1.4 },
    balanced: { near: [224, 126], far: [480, 270], light: [192, 24], step: 1.0 },
    ultra:    { near: [320, 180], far: [640, 360], light: [256, 32], step: 0.64 },
} as const;
export type Quality = keyof typeof PROFILES;
const grid = shaderText('fog-grid');
const across = Number(/const ACROSS\s*=\s*(\d+)/.exec(grid)![1]);
const rows = Number(/const ROWS\s*=\s*(\d+)/.exec(grid)![1]);
const knots = Number(/const FAR_KNOTS\s*=\s*(\d+)/.exec(grid)![1]);
const levels = 7;

export interface Receivers {
    near: GPUTextureView; far: GPUTextureView[]; optical: GPUTextureView; repeat: GPUSampler; shafts: GPUTextureView; world: GPUTextureView; directory: GPUBuffer; grain: GPUTextureView;
}
export type Shadows = [GPUBuffer, GPUTextureView, GPUSampler];
type Named = (label: string) => GPUComputePassDescriptor;

async function makeNoise(gpu: Gpu, linear: GPUSampler): Promise<GPUTextureView> {
    const { device } = gpu;
    const [seed, down] = await Promise.all(['seed', 'down'].map((entry) => computeProgram(gpu, 'weather-noise', { entry })));
    const texture = device.createTexture({
        label: 'weather noise', size: [128, 128, 128], dimension: '3d', format: 'rgba8unorm', mipLevelCount: levels,
        usage: GPUTextureUsage.TEXTURE_BINDING | GPUTextureUsage.STORAGE_BINDING,
    });
    const level = (i: number) => texture.createView({ baseMipLevel: i, mipLevelCount: 1 });
    const encoder = device.createCommandEncoder();
    for (let i = 0; i < levels; i++) {
        const pipeline = i === 0 ? seed! : down!;
        const group = i === 0 ? bind(gpu, pipeline, level(i)) : bind(gpu, pipeline, level(i), level(i - 1), linear);
        const pass = encoder.beginComputePass({ label: i === 0 ? 'seed noise' : 'filter noise' });
        const n = Math.ceil((128 >> i) / 4);
        pass.setPipeline(pipeline);
        pass.setBindGroup(0, group);
        pass.dispatchWorkgroups(n, n, n);
        pass.end();
    }
    device.queue.submit([encoder.finish()]);
    return texture.createView();
}

export async function weatherPasses(gpu: Gpu, quality: Quality, frame: GPUBuffer, air: Air, shadows: Shadows, repeat: GPUSampler, planet: boolean) {
    const { device } = gpu;
    const { near: [w, h], far: [fw, fh], light: [n, slices] } = PROFILES[quality];
    const linear = device.createSampler({ magFilter: 'linear', minFilter: 'linear' });
    const [module, scan, map, trace, grain, reduce, shade, diffuse] = await Promise.all([
        shaderModule(gpu, 'fog-slices'), computeProgram(gpu, 'fog-scan'), computeProgram(gpu, 'weather-light-map'),
        computeProgram(gpu, 'weather-far'), makeNoise(gpu, linear), computeProgram(gpu, 'weather-depth'),
        computeProgram(gpu, 'weather-shafts'), computeProgram(gpu, 'weather-diffuse', { constants: { metadata: +planet } }),
    ]);
    const deposit = await device.createRenderPipelineAsync({
        label: 'weather slices', layout: 'auto', primitive: { topology: 'triangle-strip' },
        vertex: { module, entryPoint: 'corner' },
        fragment: { module, entryPoint: 'deposit', targets: [{ format: 'rgba16float' }] },
    });
    const { TEXTURE_BINDING, STORAGE_BINDING, RENDER_ATTACHMENT } = GPUTextureUsage;
    const volume = (label: string, size: number[], flags = STORAGE_BINDING) => device.createTexture({
        label, size, dimension: '3d', format: 'rgba16float', usage: TEXTURE_BINDING | flags,
    });
    const atlas = device.createTexture({
        label: 'weather coefficients', size: [w * across, h * rows], format: 'rgba16float', usage: RENDER_ATTACHMENT | TEXTURE_BINDING,
    }).createView();
    const fine = planet ? { fast: 48, balanced: 64, ultra: 96 }[quality] : 0;
    const near = volume('near integral', [w, h, across * rows + fine]).createView();
    const metadata = planet ? 1 : 0;
    const planes = planet ? Number(/const PLUME_PLANES = (\d+)u/.exec(shaderText('common'))![1]) : 0;
    const optical = volume('deep light', [n, n, slices + 1 + metadata + planes]).createView();
    const indirect = volume('diffuse light', [n / 2, n / 2, slices / 2 + 1 + metadata]).createView();
    const transport = bind(gpu, diffuse, optical, repeat, indirect);
    const shafts = volume('shadowed air', [w, h, slices]).createView();
    // Two additional planes hold an integral at the column's opaque hit and
    // its depth. Reserve the regular knots for sky and depth discontinuities.
    const farSize = [fw, fh, knots + 2];
    // Swap texture roles along with the bind groups. Never copy the entire
    // history volume between frames, even on the largest profile.
    const far = [0, 1].map(i => volume('distant integral ' + i, farSize).createView());
    const stops = device.createTexture({ label: 'opaque limits', size: [fw, fh], format: 'rg32float', usage: STORAGE_BINDING | TEXTURE_BINDING }).createView();
    const [through, , whole, added, left] = air.looks;
    const climate = planet ? undefined : await makeClimate(gpu, frame, grain, repeat);
    // The simulation lattice is world data. Resampling the relief at different
    // quality settings shifted a single cloud's base by 265 metres.
    const globe = planet ? await planetWeather(gpu, frame, grain, repeat) : undefined;
    const world = globe?.pages.world ?? grain;
    const detail = globe?.pages.detail ?? grain;
    const directory = globe?.pages.directory ?? pageDirectory(gpu);
    const referenceWorld = globe?.state ?? emptyWorld(gpu);
    const field = globe?.height ?? climate!.view;
    const smoke = planet ? await makeSmoke(gpu, frame, field, grain, linear, repeat, { fast: 48, balanced: 64, ultra: 96 }[quality], detail) : undefined;
    const tree = globe && smoke ? await mediumTree(gpu, frame, detail, repeat, globe, smoke, linear) : undefined;
    const noHits = device.createBuffer({ size: 8, usage: GPUBufferUsage.STORAGE });
    const cells = tree?.nodes ?? device.createBuffer({ size: mediumNodeBytes, usage: GPUBufferUsage.STORAGE });
    const samples = tree?.atlas ?? grain;
    const envelopes = tree?.envelopes ?? device.createBuffer({ size: opticalBytes, usage: GPUBufferUsage.STORAGE });
    const beam = smoke && await computeProgram(gpu, 'weather-beam');
    const projection = smoke && beam && bind(gpu, beam, frame, smoke.soot, smoke.blocks, optical);
    const sun = bind(gpu, map, frame, detail, repeat, optical, field, world, cells, directory, samples, envelopes);
    const banks = bind(gpu, deposit, frame, detail, repeat, ...shadows, optical, field, world, cells, samples, directory, envelopes);
    const beams = bind(gpu, shade, frame, optical, repeat, through!, linear, null, shafts, ...shadows);
    const incident = smoke && await incidentField(gpu, { fast: 16, balanced: 24, ultra: 32 }[quality],
        frame, detail, repeat, world, field, directory, smoke.soot, linear, optical, shadows, through!, whole!);
    const integrate = bind(gpu, scan, frame, atlas, through!, null, whole!, linear, near, shafts, added!, left!,
        indirect, repeat, smoke?.soot ?? grain, optical, smoke?.blocks ?? noHits, ...shadows, incident?.view ?? grain);
    const distant = far.map((out, i) => bind(gpu, trace, frame, detail, repeat, ...shadows, optical, through!, null, whole!, linear,
        added!, left!, near, far[1 - i]!, out, stops, shafts, field, indirect, world, globe?.bounds ?? noHits, directory, cells));
    let bound: { depth: GPUTexture; seen: GPUBuffer; group: GPUBindGroup } | undefined;
    const dispatch = (encoder: GPUCommandEncoder, named: Named, label: string, pipeline: GPUComputePipeline, group: GPUBindGroup, x: number, y: number) => {
        const pass = encoder.beginComputePass(named(label));
        pass.setPipeline(pipeline);
        pass.setBindGroup(0, group);
        pass.dispatchWorkgroups(Math.ceil(x / 8), Math.ceil(y / 8));
        pass.end();
    };
    const project = (encoder: GPUCommandEncoder, named: Named) => {
        if (beam && projection) dispatch(encoder, named, 'weather beam', beam, projection, n, n);
    };
    const light = (encoder: GPUCommandEncoder, named: Named) => {
        dispatch(encoder, named, 'weather light', map, sun, n, n);
        const pass = encoder.beginComputePass(named('weather diffuse'));
        pass.setPipeline(diffuse);
        pass.setBindGroup(0, transport);
        pass.dispatchWorkgroups(n / 8, n / 8, Math.ceil((slices / 2 + 1 + metadata) / 4));
        pass.end();
    };
    const draw = (encoder: GPUCommandEncoder, named: Named, index: number, depth: GPUTexture, rays: boolean, seen = noHits): void => {
        if (rays) dispatch(encoder, named, 'weather shafts', shade, beams, w, h);
        if (bound?.depth !== depth || bound.seen !== seen) {
            bound = { depth, seen, group: bind(gpu, reduce, frame, depth.createView(), stops, seen) };
        }
        dispatch(encoder, named, 'weather depth', reduce, bound.group, fw, fh);
        const pass = encoder.beginRenderPass({
            ...named('weather slices'), colorAttachments: [{ view: atlas, loadOp: 'clear', storeOp: 'store' }],
        });
        pass.setPipeline(deposit);
        pass.setBindGroup(0, banks);
        pass.draw(4, across * rows);
        pass.end();
        dispatch(encoder, named, 'weather scan', scan, integrate, w, h);
        dispatch(encoder, named, 'weather far', trace, distant[index]!, fw, fh);
    };
    const bytes = 8 * (fw * fh + w * h * (2 * across * rows + fine + slices) + 2 * fw * fh * (knots + 2) + n * n * (slices + 1 + metadata + planes))
        + 2 * n * n * (slices / 2 + 1 + metadata) + Array.from({ length: levels }, (_, i) => 4 * (128 >> i) ** 3).reduce((a, b) => a + b, 0);
    return {
        receivers: { near, far, optical, repeat, shafts, grain: detail, world, directory }, referenceWorld, grain, climate, field, globe, smoke, tree, incident, noHits, project, light, draw,
        bytes: bytes + (incident?.bytes ?? 0) + (climate?.bytes ?? 0) + (globe?.bytes ?? directory.size) + (smoke?.bytes ?? 0) + (tree?.bytes ?? cells.size + envelopes.size),
    };
}
