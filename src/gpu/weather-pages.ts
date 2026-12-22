/** The atmosphere is thin on a planetary scale. Virtualise its columns
 * at the sphere before the local octrees resolve height and smoke. */
import type { Gpu } from './device.ts';
import { bind, computeProgram, shaderText } from './programs.ts';

const source = shaderText('weather-page-grid');
const constant = (key: string) => Number(new RegExp('const PAGE_' + key + ' = (\\d+)u').exec(source)![1]);
const slots = constant('SLOTS'), edge = constant('EDGE'), depth = constant('DEPTH');

export function pageDirectory(gpu: Gpu): GPUBuffer {
    return gpu.device.createBuffer({
        label: 'medium page keys', size: slots * 16,
        usage: GPUBufferUsage.STORAGE | GPUBufferUsage.UNIFORM | GPUBufferUsage.COPY_SRC,
    });
}

export async function weatherPages(gpu: Gpu, frame: GPUBuffer, grain: GPUTextureView, repeat: GPUSampler, state: GPUTextureView, faces: GPUTextureView) {
    const { device } = gpu;
    const directory = pageDirectory(gpu);
    const dictionary = shaderText('weather-dictionary');
    const size = /NOISE_EXTENT = vec3u\(([^)]+)\)/.exec(dictionary)![1]!.split(',').map(x=>parseInt(x,10));
    const count = Number(/NOISE_LEVELS = (\d+)u/.exec(dictionary)![1]);
    const pool = device.createTexture({
        label: 'procedural field pages', mipLevelCount: count, dimension: '3d', size, format: 'rgba8unorm',
        usage: GPUTextureUsage.TEXTURE_BINDING | GPUTextureUsage.STORAGE_BINDING,
    });
    const detail = pool.createView();
    const paint = await computeProgram(gpu, 'weather-paint');
    const encoder = device.createCommandEncoder();
    let detailBytes = 0;
    for (let level=0; level<count; level++) {
        const layer = pool.createView({baseMipLevel: level, mipLevelCount: 1});
        const pass = encoder.beginComputePass({ label: 'procedural mip pages' });
        const [x,y,z] = size.map(n=>n>>level) as [number,number,number];
        detailBytes += 4*x*y*z;
        pass.setPipeline(paint);
        pass.setBindGroup(0, bind(gpu,paint,grain,layer));
        pass.dispatchWorkgroups(Math.ceil(x/4),Math.ceil(y/4),Math.ceil(z/4));
        pass.end();
    }
    device.queue.submit([encoder.finish()]);
    const world = device.createTexture({
        label: 'medium virtual texture', dimension: '3d', size: [edge,edge,depth], format: 'rgba16float',
        usage: GPUTextureUsage.TEXTURE_BINDING | GPUTextureUsage.STORAGE_BINDING,
    }).createView();
    const [tail, fill] = await Promise.all([
        computeProgram(gpu, 'weather-fill', {entry: 'tail'}),
        computeProgram(gpu, 'weather-fill', {entry: 'bricks'}),
    ]);
    const root = bind(gpu, tail, null, null, null, null, world, null, faces);
    const group = bind(gpu, fill, frame, detail, repeat, state, world, directory);
    function update(encoder: GPUCommandEncoder, named: (name: string) => GPUComputePassDescriptor, changed: boolean) {
        if (changed) {
            const pass = encoder.beginComputePass(named('weather tail'));
            pass.setPipeline(tail);
            pass.setBindGroup(0, root);
            pass.dispatchWorkgroups(9,9,216);
            pass.end();
        }
        const pass = encoder.beginComputePass(named('weather pages'));
        pass.setPipeline(fill);
        pass.setBindGroup(0, group);
        pass.dispatchWorkgroups(slots);
        pass.end();
    }
    return { world, detail, directory, slots, update, bytes: detailBytes + edge * edge * depth * 8 + directory.size };
}
