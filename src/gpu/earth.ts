/** One signed elevation grid and one climate normal per device. Terrain and
 * weather must agree on the datum even when the weather simulation is off. */
import type { Gpu } from './device.ts';
import { bind } from './programs.ts';

const pixels = 3600 * 1802;
const states = 144 * 146;
const bytes = pixels * 2 + states * 8;
type Embedded = { uploadEarth?: (terrain: GPUTexture, climate: GPUTexture) => void };

async function load(device: GPUDevice) {
    const usage = GPUTextureUsage.TEXTURE_BINDING | GPUTextureUsage.COPY_DST;
    const terrain = device.createTexture({ label: 'SRTM15+ v2.7', size: [3600, 1802], format: 'r16float', usage });
    const climate = device.createTexture({ label: 'NCEP 1991-2020', size: [144, 146], format: 'rgba16float', usage });
    const embedded = (device as GPUDevice & Embedded).uploadEarth;
    if (embedded) embedded(terrain, climate);
    else {
        const response = await fetch(import.meta.env.BASE_URL + 'earth-v1.bin');
        if (!response.ok) throw new Error('Cannot load Earth data');
        const data = await response.arrayBuffer();
        if (data.byteLength !== bytes) throw new Error('Incorrect Earth grid size');
        device.queue.writeTexture({ texture: terrain }, data, { bytesPerRow: 7200 }, [3600, 1802]);
        device.queue.writeTexture({ texture: climate }, data, { offset: pixels * 2, bytesPerRow: 1152 }, [144, 146]);
    }
    const linear = device.createSampler({ addressModeU: 'repeat', magFilter: 'linear', minFilter: 'linear' });
    return { terrain: terrain.createView(), climate: climate.createView(), linear, bytes };
}

type Earth = Awaited<ReturnType<typeof load>>;
const cache = new WeakMap<GPUDevice, Promise<Earth>>();
export function earthGrid({ device }: Gpu): Promise<Earth> {
    let grid = cache.get(device);
    if (!grid) {
        grid = load(device);
        cache.set(device, grid);
    }
    return grid;
}

export function earthGroup(gpu: Gpu, pipeline: GPUPipelineBase, earth: Earth,
    ...inputs: (GPUBuffer | GPUBufferBinding | GPUTextureView | GPUSampler | null)[]): GPUBindGroup {
    while (inputs.length < 9) inputs.push(null);
    return bind(gpu, pipeline, ...inputs, earth.terrain, earth.linear);
}
