/** The wind frame carries a low-rate simulation of moisture. Terrain forcing
 * stays in world space. A fixed output view keeps all consumer groups valid. */
import type { Gpu } from './device.ts';
import { bind, computeProgram } from './programs.ts';

export async function makeClimate(gpu: Gpu, frame: GPUBuffer, grain: GPUTextureView, repeat: GPUSampler) {
    const size = 512;
    const { device } = gpu;
    const { TEXTURE_BINDING, COPY_DST, COPY_SRC, STORAGE_BINDING } = GPUTextureUsage;
    const sheet = { size: [size, size], format: 'rgba16float' as const };
    const current = device.createTexture({ ...sheet, label: 'water content', usage: TEXTURE_BINDING | COPY_DST });
    const next = device.createTexture({ ...sheet, label: 'advected water', usage: STORAGE_BINDING | COPY_SRC });
    const terrain = device.createTexture({ size: sheet.size, label: 'uplift', format: 'r8unorm', usage: TEXTURE_BINDING | COPY_DST });
    const view = current.createView();
    const pipeline = await computeProgram(gpu, 'weather-climate');
    const group = bind(gpu, pipeline, frame, grain, repeat, view, terrain.createView(), next.createView());
    const setTerrain = (floor: (x: number, z: number) => number) => {
        const ground = new Uint8Array(size * size);
        for (let j = 0; j < size; j++) {
            for (let i = 0; i < size; i++) {
                const x = (i + 0.5 - size / 2) * 32, z = (j + 0.5 - size / 2) * 32;
                const fade = Math.min(1, (8192 - Math.max(Math.abs(x), Math.abs(z))) / 1800);
                const elevation = Math.min(1, Math.max(0, (floor(x, z) - 25) / 1200));
                ground[j * size + i] = Math.round(255 * (0.45 + fade * (elevation - 0.45)));
            }
        }
        device.queue.writeTexture({ texture: terrain }, ground, { bytesPerRow: size }, sheet.size);
    };
    const step = (encoder: GPUCommandEncoder, label: GPUComputePassDescriptor) => {
        const pass = encoder.beginComputePass(label);
        pass.setPipeline(pipeline);
        pass.setBindGroup(0, group);
        pass.dispatchWorkgroups(size / 8, size / 8);
        pass.end();
        encoder.copyTextureToTexture({ texture: next }, { texture: current }, sheet.size);
    };
    return { view, setTerrain, step, bytes: 17 * size * size };
}
