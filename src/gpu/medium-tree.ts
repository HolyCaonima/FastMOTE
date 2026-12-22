/** The tree's keys follow the fixed world lattice. Only the resident
 * neighbourhood changes as the observer moves. All construction stays on
 * the GPU, after advection and before either shadow or camera integration. */
import type { Gpu } from './device.ts';
import type { planetWeather } from './planet-weather.ts';
import type { makeSmoke } from './smoke.ts';
import { bind, computeProgram, shaderText } from './programs.ts';
import { structLayout } from './layout.ts';

const source = shaderText('weather-tree');
const levels = Number(/const TREE_LEVELS = (\d+)u/.exec(source)![1]);
const fine = Number(/const TREE_FINE = (\d+)u/.exec(source)![1]);
const side = Number(/const TREE_SIDE = (\d+)u/.exec(source)![1]);
const layout = structLayout(source, 'MediumNode');
export const mediumNodeBytes = layout.size;
export const opticalBytes = structLayout(source, 'OpticalBounds').size;

export async function mediumTree(gpu: Gpu, frame: GPUBuffer, grain: GPUTextureView, repeat: GPUSampler,
    globe: Awaited<ReturnType<typeof planetWeather>>, smoke: Awaited<ReturnType<typeof makeSmoke>>, linear: GPUSampler) {
    const { device } = gpu;
    const count = side ** 3 * levels;
    const nodes = device.createBuffer({
        label: 'medium octrees', size: count * layout.size, usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_SRC,
    });
    const envelopes = device.createBuffer({
        label: 'optical residuals', size: count * opticalBytes, usage: GPUBufferUsage.STORAGE,
    });
    // Each layer contains shared Q1 vertices. The outer unpaired row is
    // a guard, never a source of samples from the next packed layer.
    const layers = 2 * side * (levels - fine);
    const atlas = device.createTexture({
        label: 'medium vertices', size: [2*side, 2*side, layers], dimension: '3d', format: 'rg16float',
        usage: GPUTextureUsage.TEXTURE_BINDING | GPUTextureUsage.STORAGE_BINDING,
    }).createView();
    const pipeline = await computeProgram(gpu, 'weather-branches');
    const certify = await computeProgram(gpu, 'weather-bounds');
    const bound = bind(gpu, certify, frame, atlas, envelopes);
    const cut = await computeProgram(gpu, 'weather-section');
    let shown: { image: GPUTexture; group: GPUBindGroup } | undefined;
    const inspect = (encoder: GPUCommandEncoder, image: GPUTexture) => {
        if (shown?.image !== image) shown = { image, group: bind(gpu, cut, frame, nodes, image.createView(),
            globe.pages.directory, globe.pages.world, grain, repeat, atlas, envelopes, smoke.soot) };
        const pass = encoder.beginComputePass({ label: 'medium section' });
        pass.setPipeline(cut);
        pass.setBindGroup(0, shown.group);
        pass.dispatchWorkgroups(Math.ceil(image.width/8), Math.ceil(image.height/8));
        pass.end();
    };
    const group = bind(gpu, pipeline, frame, grain, repeat, globe.pages.world, globe.height, smoke.view, linear,
        globe.bounds, nodes, atlas, null, smoke.occupied, globe.pages.directory);
    const build = (encoder: GPUCommandEncoder, named: (name: string) => GPUComputePassDescriptor) => {
        const pass = encoder.beginComputePass(named('weather branches'));
        pass.setPipeline(pipeline);
        pass.setBindGroup(0, group);
        pass.dispatchWorkgroups(side/2, side/2, levels*side/2);
        pass.end();
        const reduce = encoder.beginComputePass(named('weather bounds'));
        reduce.setPipeline(certify);
        reduce.setBindGroup(0, bound);
        reduce.dispatchWorkgroups(side/4, side/4, (levels-fine-1)*side/4);
        reduce.end();
    };
    return { pages: globe.pages, nodes, envelopes, atlas, build, inspect, layout, levels, side,
        bytes: nodes.size + envelopes.size + layers * (2 * side) ** 2 * 4 };
}
