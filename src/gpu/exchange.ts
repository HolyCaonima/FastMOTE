/** Six sweeps in one dispatch, with separate generations for the next
 * scattering order. Read and write views never alias within a pass. */
import type { Gpu } from './device.ts';
import { bind, computeProgram } from './programs.ts';

export async function incidentField(gpu: Gpu, n: number, frame: GPUBuffer, grain: GPUTextureView,
    repeat: GPUSampler, world: GPUTextureView, climate: GPUTextureView, directory: GPUBuffer,
    soot: GPUTextureView, linear: GPUSampler, optical: GPUTextureView,
    shadows: [GPUBuffer, GPUTextureView, GPUSampler], through: GPUTextureView, whole: GPUTextureView) {
    const table = (label: string, layers: number) => gpu.device.createTexture({
        label, size: [n, n, layers*n], dimension: '3d', format: 'rgba16float',
        usage: GPUTextureUsage.TEXTURE_BINDING | GPUTextureUsage.STORAGE_BINDING,
    }).createView();
    const material = table('mixture', 1), one = table('first order', 6), two = table('second order', 6);
    const [coefficients, first, second] = await Promise.all(['coefficients','first','second'].map(
        entry => computeProgram(gpu, 'weather-exchange', { entry })));
    const seed = bind(gpu, coefficients!, frame, grain, repeat, world, climate, directory, soot, linear,
        optical, ...shadows, null, null, material);
    const sweep = (pipeline: GPUComputePipeline, prior: GPUTextureView, out: GPUTextureView) =>
        bind(gpu, pipeline, frame, null, null, null, null, null, null, linear, null, null, null, null,
            through, whole, null, material, prior, out);
    const a = sweep(first!, two, one), b = sweep(second!, one, two);
    function solve(encoder: GPUCommandEncoder, label: GPUComputePassDescriptor) {
        const pass = encoder.beginComputePass(label);
        pass.setPipeline(coefficients!);
        pass.setBindGroup(0,seed);
        pass.dispatchWorkgroups(n/4,n/4,n/4);
        pass.setPipeline(first!);
        pass.setBindGroup(0,a);
        pass.dispatchWorkgroups(n/8,n/8,6);
        pass.setPipeline(second!);
        pass.setBindGroup(0,b);
        pass.dispatchWorkgroups(n/8,n/8,6);
        pass.end();
    }
    return { solve, view: two, material, n, bytes: 13 * 8 * n ** 3 };
}
