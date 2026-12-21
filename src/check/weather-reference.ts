/** WHY: dense quadrature is an offline validation tool. Only the quality test
 * requests this module, no readback or reference pipeline during normal play. */
import type { Gpu } from '../gpu/device.ts';
import { bind, computeProgram } from '../gpu/programs.ts';

export async function reference(gpu: Gpu, frame: GPUBuffer, grain: GPUTextureView, repeat: GPUSampler,
    depth: GPUTexture, stride: number, climate: GPUTextureView, world: GPUTextureView, seen: GPUBuffer): Promise<number[]> {
    if (stride !== 2 && stride !== 4) throw new Error('Reference spacing must be two or four metres');
    const width = Math.floor(depth.width / 5), height = Math.floor(depth.height / 5);
    const { device } = gpu;
    const pipeline = await computeProgram(gpu, 'weather-reference', { constants: { stride } });
    const size = width * height * 4;
    const out = device.createBuffer({ size, usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_SRC });
    const copy = device.createBuffer({ size, usage: GPUBufferUsage.MAP_READ | GPUBufferUsage.COPY_DST });
    try {
        const encoder = device.createCommandEncoder();
        const pass = encoder.beginComputePass();
        pass.setPipeline(pipeline);
        pass.setBindGroup(0, bind(gpu, pipeline, frame, grain, repeat, depth.createView(), out, climate, world, seen));
        pass.dispatchWorkgroups(Math.ceil(width / 8), Math.ceil(height / 8));
        pass.end();
        encoder.copyBufferToBuffer(out, 0, copy, 0, size);
        device.queue.submit([encoder.finish()]);
        await copy.mapAsync(GPUMapMode.READ);
        const result = Array.from(new Float32Array(copy.getMappedRange()));
        copy.unmap();
        return result;
    } finally {
        copy.destroy();
        out.destroy();
    }
}
