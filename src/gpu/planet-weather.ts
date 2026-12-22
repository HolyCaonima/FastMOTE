/** One global weather state, independent of the camera. World space advection
 * can cross any of the six cube boundaries. The local height cache is disposable. */
import { weatherPages } from './weather-pages.ts';
import { earthGrid, earthGroup } from './earth.ts';
import type { Gpu } from './device.ts';
import { computeProgram } from './programs.ts';

type Ground = { nodes: GPUBuffer; field: GPUBuffer };
export function emptyWorld(gpu: Gpu): GPUTextureView {
    return gpu.device.createTexture({
        size: [1, 1, 6], format: 'rgba16float', usage: GPUTextureUsage.TEXTURE_BINDING,
    }).createView({ dimension: 'cube' });
}

export async function planetWeather(gpu: Gpu, frame: GPUBuffer, grain: GPUTextureView, repeat: GPUSampler) {
    const { device } = gpu;
    const edge = 384;
    const [evolve, probe] = await Promise.all([computeProgram(gpu, 'weather-world'), computeProgram(gpu, 'weather-relief')]);
    const size = [edge, edge, 6];
    const format = 'rgba16float';
    const { TEXTURE_BINDING, STORAGE_BINDING, COPY_DST, COPY_SRC } = GPUTextureUsage;
    const front = device.createTexture({ label: 'global climate', size, format, usage: TEXTURE_BINDING | COPY_DST });
    const back = device.createTexture({ label: 'advected climate', size, format, usage: STORAGE_BINDING | COPY_SRC });
    const state = front.createView({ dimension: 'cube' });
    const faces = front.createView({ dimension: '2d-array' });
    const pages = await weatherPages(gpu, frame, grain, repeat, state, faces);
    const earth = await earthGrid(gpu);
    const sky = earthGroup(gpu, evolve, earth, frame, grain, repeat, state, back.createView({ dimension: '2d-array' }), earth.climate);
    const n = 128;
    const height = device.createTexture({ label: 'MOTE relief', size: [n, n], format, usage: TEXTURE_BINDING | STORAGE_BINDING }).createView();
    const bounds = device.createBuffer({
        label: 'weather relief bounds', size: 8 * (1 + (n / 8) ** 2), usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_DST,
    });
    let ground: GPUBindGroup | undefined;
    const attach = (terrain: Ground) => { ground = earthGroup(gpu, probe, earth, frame, terrain.nodes, terrain.field, height, bounds); };
    function step(encoder: GPUCommandEncoder, label: GPUComputePassDescriptor) {
        const pass = encoder.beginComputePass(label);
        pass.setPipeline(evolve);
        pass.setBindGroup(0, sky);
        pass.dispatchWorkgroups(edge / 8, edge / 8, 6);
        pass.end();
        encoder.copyTextureToTexture({ texture: back }, { texture: front }, size);
    }
    function relief(encoder: GPUCommandEncoder, label: GPUComputePassDescriptor) {
        if (!ground) return;
        encoder.clearBuffer(bounds);
        const pass = encoder.beginComputePass(label);
        pass.setPipeline(probe);
        pass.setBindGroup(0, ground);
        pass.dispatchWorkgroups(n / 8, n / 8);
        pass.end();
    }
    return { pages, state, height, bounds, attach, step, relief, bytes: pages.bytes + 6 * edge * edge * 16 + n * n * 8 + bounds.size };
}
