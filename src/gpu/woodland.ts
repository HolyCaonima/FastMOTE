/** Static forest for testing partial shadow and atmospheric scale in the valley.
 * Each instance has a world position, signed height and deterministic crown.
 * A small atlas of branch clusters supplies the same cutouts to sun and eye. */
import type { Gpu } from './device.ts';
import { bind, shaderModule } from './programs.ts';
import type { Air } from './air.ts';
import type { Receivers, Shadows } from './weather-passes.ts';

const EDGE = 128;
const TYPES = 12;

function sequence(seed: number): () => number {
    let x = seed;
    return () => { x = (Math.imul(x, 1664525) + 1013904223) >>> 0; return x / 4294967296; };
}

function canopies(gpu: Gpu): GPUTextureView {
    const random = sequence(1071);
    const atlas = new Uint8Array(EDGE * EDGE * TYPES * 4);
    const heights = new Float32Array(EDGE * EDGE);
    for (let type = 0; type < TYPES; type++) {
        const fir = type < TYPES / 2;
        const start = type * EDGE * EDGE;
        heights.fill(-100);
        const ball = (cx: number, cy: number, cz: number, radius: number, value: number) => {
            for (let y = Math.max(0, Math.floor(cy - radius)); y <= Math.min(EDGE - 1, cy + radius); y++) {
                for (let x = Math.max(0, Math.floor(cx - radius)); x <= Math.min(EDGE - 1, cx + radius); x++) {
                    const nx = (x - cx) / radius, ny = (y - cy) / radius;
                    const rr = nx * nx + ny * ny;
                    if (rr > 1) continue;
                    const nz = Math.sqrt(1 - rr);
                    const depth = cz + nz * radius;
                    const id = y * EDGE + x;
                    if (depth < heights[id]!) continue;
                    heights[id] = depth;
                    const k = (start + id) * 4;
                    atlas[k] = 128 + 108 * (0.55 * nx + 0.45 * (cx - 64) / 64);
                    atlas[k + 1] = 128 + 98 * ny;
                    atlas[k + 2] = Math.min(255, value * (0.58 + random() * 0.42) * (0.82 + 0.18 * nz));
                    atlas[k + 3] = 255;
                }
            }
        };
        for (let y = 0; y < (fir ? 122 : 90); y++) ball(64, y, 0, 0.82 + 1.7 * (1 - y / 128), 49);
        const count = fir ? 138 : 55;
        for (let i = 0; i < count; i++) {
            const h = i / count;
            const angle = i * 2.39996 + random() * 0.4;
            const length = fir ? (1 - h) ** 0.76 * (35 + random() * 23) : (17 + 34 * random()) * Math.sqrt(1 - h * h);
            const cx = 64 + Math.sin(angle) * length, cz = Math.cos(angle) * length * 0.6;
            const cy = fir ? 18 + h * 104 : 55 + h * 52 + random() * 6;
            for (let j = 0; j < (fir ? 27 : 70); j++) {
                const f = fir ? random() : 0.67 + random() * 0.33;
                const width = fir ? 0.25 + (1 - h) ** 0.55 : 1;
                const x = 64 + (cx - 64) * f + (random() - 0.5) * (fir ? 6 : 22) * width;
                const y = cy + (random() - 0.5) * (fir ? 7 : 20) * width + (1 - f) * (fir ? 5 : -7);
                ball(x, y, cz * f + random() * 6, (fir ? 1 + 3.2 * random() : 1.2 + 5.0 * random()) * width,
                    (140 + 104 * h) * (0.63 + 0.37 * f));
            }
        }
    }
    const size = [EDGE, EDGE, TYPES];
    const texture = gpu.device.createTexture({ size, format: 'rgba8unorm', label: 'crowns',
        usage: GPUTextureUsage.TEXTURE_BINDING | GPUTextureUsage.COPY_DST });
    gpu.device.queue.writeTexture({ texture }, atlas, { bytesPerRow: 4 * EDGE, rowsPerImage: EDGE }, size);
    return texture.createView({ dimension: '2d-array' });
}

function plant(floor: (x: number, z: number) => number): Float32Array {
    const random = sequence(232);
    const points: number[] = [];
    // Stratified placement. Thin inaccessible slopes, taper towards the alpine zone.
    for (let j = -460; j < 610; j++) {
        for (let i = -520; i < 520; i++) {
            const x = (i + random()) * 7.6, z = (j + random()) * 7.6;
            const r = Math.hypot(x, z);
            if (r > 4140 || random() > Math.min(0.98, 2200 / r)) continue;
            const grove = Math.sin(x * 0.019 + 2 * Math.cos(z * 0.013)) + Math.cos(z * 0.023 - 2.7 * Math.sin(x * 0.007));
            if (grove < -0.45 - random()) continue;
            const y = floor(x, z);
            if (y < 26 || y > 565 + 95 * grove + random() * 155) continue;
            const slope = Math.hypot(floor(x + 5, z) - y, floor(x, z + 5) - y) / 5;
            if (slope > 0.52 + 0.57 * random()) continue;
            const fir = random() < 0.48 + y / 1350 + 0.25 * Math.sin(x * 0.014 + z * 0.009);
            const h = (fir ? 14 + random() * 17 : 10 + random() * 12) * (1.0 - 0.32 * slope);
            points.push(x, y - 1.4, z, fir ? h : -h);
        }
    }
    return Float32Array.from(points);
}

export async function woodland(gpu: Gpu, frame: GPUBuffer, floor: (x: number, z: number) => number,
    shadows: Shadows, air: Air, weather: Receivers) {
    const { device } = gpu;
    const module = await shaderModule(gpu, 'woodland');
    const make = (shadow: boolean) => device.createRenderPipelineAsync({
        label: shadow ? 'crown shadows' : 'forest', layout: 'auto',
        primitive: { topology: 'triangle-strip' },
        vertex: { module, entryPoint: shadow ? 'sun_tree' : 'tree' },
        fragment: { module, entryPoint: shadow ? 'cutout' : 'foliage', targets: shadow ? [] : [{ format: 'rgba16float' }] },
        depthStencil: { format: shadow ? 'depth16unorm' : 'depth32float', depthWriteEnabled: true, depthCompare: 'greater-equal' },
    });
    const pipelines = Promise.all([make(true), make(false)]);
    const crowns = canopies(gpu);
    const positions = plant(floor);
    const trees = device.createBuffer({ label: 'trees', size: positions.byteLength, usage: GPUBufferUsage.STORAGE, mappedAtCreation: true });
    new Float32Array(trees.getMappedRange()).set(positions);
    trees.unmap();
    const [shadow, visible] = await pipelines;
    const sampler = device.createSampler({ magFilter: 'linear', minFilter: 'linear' });
    const [through, , whole, added, left] = air.looks;
    const toSun = bind(gpu, shadow, frame, trees, crowns, sampler, shadows[0]);
    const toEye = bind(gpu, visible, frame, trees, crowns, sampler, ...shadows, through!, whole!, added!, left!, weather.optical, weather.repeat);
    return (pass: GPURenderPassEncoder, sun: boolean) => {
        pass.setPipeline(sun ? shadow : visible);
        pass.setBindGroup(0, sun ? toSun : toEye);
        pass.draw(4, positions.length / 4);
    };
}
