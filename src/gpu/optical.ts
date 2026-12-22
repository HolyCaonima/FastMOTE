/** Bind finite connections to a snapshot after weather light and before
 * the next update. Neither CPU readback nor a camera buffer is required. */
import type { Gpu } from './device.ts';
import { Records, structLayout } from './layout.ts';
import { bind, computeProgram, shaderText } from './programs.ts';
import type { weatherPasses } from './weather-passes.ts';
import type { Air } from './air.ts';

const source = shaderText('optical-query');
export const queryLayout = structLayout(source, 'OpticalQuery');
export const resultLayout = structLayout(source, 'OpticalResult');
export const opticalQueries = (count: number) => new Records(queryLayout, count);
export const Trace = { light: 1, air: 2, water: 4, smoke: 8 } as const;
export const Outcome = { collision: 1, solid: 2, unresolved: 4, incomplete: 8, estimated: 16, invalid: 32 } as const;

export function opticalResources(gpu: Gpu, frame: GPUBuffer, air: Air,
    passes: Awaited<ReturnType<typeof weatherPasses>>, input: GPUBuffer, output: GPUBuffer) {
    const { smoke, tree, receivers: r } = passes;
    if (!tree || !smoke) throw Error('Optical queries require the planetary field');
    const linear = gpu.device.createSampler({ magFilter: 'linear', minFilter: 'linear' });
    return [frame, r.grain, r.repeat, r.world, passes.field, r.directory,
        tree.nodes, tree.atlas, tree.envelopes, smoke.soot, smoke.blocks, r.optical,
        air.looks[0]!, air.looks[1]!, linear, input, output, passes.incident!.view];
}

export async function opticalBatch(gpu: Gpu, frame: GPUBuffer, air: Air,
    passes: Awaited<ReturnType<typeof weatherPasses>>, input: GPUBuffer, output: GPUBuffer) {
    const count = input.size / queryLayout.size;
    if (!Number.isInteger(count) || count < 1 || output.size < count * resultLayout.size ||
        count > 65535 * 32) throw Error('Invalid optical batch size');
    const pipeline = await computeProgram(gpu, 'weather-trace');
    const group = bind(gpu, pipeline, ...opticalResources(gpu,frame,air,passes,input,output));
    return (encoder: GPUCommandEncoder) => {
        const pass = encoder.beginComputePass({ label: 'finite optical paths' });
        pass.setPipeline(pipeline);
        pass.setBindGroup(0, group);
        pass.dispatchWorkgroups(Math.ceil(count / 32));
        pass.end();
    };
}
