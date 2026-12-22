/** The corrected volume is always the one sampled by the prefix integral. */
import type { Gpu } from './device.ts';
import { bind, COMMON, computeProgram } from './programs.ts';

export async function makeSmoke(gpu: Gpu, frame: GPUBuffer, terrain: GPUTextureView, grain: GPUTextureView,
    linear: GPUSampler, repeat: GPUSampler, n: number, detail: GPUTextureView) {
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
    // One z bit per 4³ block. Preserve this mask with the smoke while frozen.
    const occupied = gpu.device.createBuffer({
        label: 'smoke blocks', size: 4 * (n/4) ** 2, usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_DST,
    });
    const project = bind(gpu, pipelines[3]!, null, advected, null, null, null, null, view, a, null, occupied);
    // Recompile only when the state changes. The last vertex closes the
    // domain. Each occupancy word covers up to 32 blocks in z.
    const cells = 2*n;
    const width = cells+1;
    const soot = gpu.device.createTexture({
        label: 'plume coefficients', size: [width,width,width], dimension: '3d', format: 'r16float',
        usage: GPUTextureUsage.TEXTURE_BINDING | GPUTextureUsage.STORAGE_BINDING,
    }).createView();
    const side = cells / Number(/const SOOT_BLOCK = (\d+)u/.exec(COMMON)![1]);
    const blocks = gpu.device.createBuffer({label: 'plume support', size: 4*side**2*Math.ceil(side/32),
        usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_DST});
    const compile = await computeProgram(gpu, 'weather-soot');
    const field = bind(gpu, compile, frame, view, linear, detail, repeat, soot, blocks);
    function step(encoder: GPUCommandEncoder, label: GPUComputePassDescriptor) {
        encoder.clearBuffer(occupied);
        encoder.clearBuffer(blocks);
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
        pass.setPipeline(compile);
        pass.setBindGroup(0,field);
        const groups = Math.ceil(width/4);
        pass.dispatchWorkgroups(groups,groups,groups);
        pass.end();
    }
    return { step, view, occupied, soot, blocks, bytes: 32 * n ** 3 + occupied.size + 2*width**3 + blocks.size };
}
