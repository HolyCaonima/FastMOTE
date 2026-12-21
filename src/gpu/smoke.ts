/** The corrected volume is always the one sampled by the prefix integral. */
import type { Gpu } from './device.ts';
import { bind, computeProgram } from './programs.ts';

export async function makeSmoke(gpu: Gpu, frame: GPUBuffer, terrain: GPUTextureView, grain: GPUTextureView,
    linear: GPUSampler, repeat: GPUSampler, n: number) {
    const pipelines = await Promise.all(['advect', 'divergence', 'relax', 'project'].map(entry =>
        computeProgram(gpu, 'weather-smoke', { entry })));
    const volume = (label: string, format: GPUTextureFormat) => gpu.device.createTexture({
        label, size: [n, n, n], dimension: '3d', format,
        usage: GPUTextureUsage.TEXTURE_BINDING | GPUTextureUsage.STORAGE_BINDING,
    }).createView();
    const view = volume('smoke', 'rgba16float');
    const advected = volume('advected smoke', 'rgba16float');
    const a = volume('pressure A', 'rg32float'), b = volume('pressure B', 'rg32float');
    const advect = bind(gpu, pipelines[0]!, frame, view, linear, grain, repeat, terrain, advected);
    const div = bind(gpu, pipelines[1]!, null, advected, null, null, null, null, null, null, a);
    const solve = (p: GPUTextureView, q: GPUTextureView) => bind(gpu, pipelines[2]!, null, null, null, null, null, null, null, p, q);
    const ab = solve(a, b), ba = solve(b, a);
    const project = bind(gpu, pipelines[3]!, null, advected, null, null, null, null, view, a);
    function step(encoder: GPUCommandEncoder, label: GPUComputePassDescriptor) {
        const pass = encoder.beginComputePass(label);
        const run = (i: number, group: GPUBindGroup) => {
            pass.setPipeline(pipelines[i]!);
            pass.setBindGroup(0, group);
            pass.dispatchWorkgroups(n / 4, n / 4, n / 4);
        };
        run(0, advect);
        run(1, div);
        for (let i = 0; i < (n > 64 ? 5 : 3); i++) { run(2, ab); run(2, ba); }
        run(3, project);
        pass.end();
    }
    return { step, view, bytes: 32 * n ** 3 };
}
