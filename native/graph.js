// MOTE's render graph describes resources and passes using GPU-shaped objects.
// These are direct calls into the embedded C++ Vulkan recorder. The host owns
// command buffers, queue submission and the fences for both frames in flight.
const pending = [[], []];
let slot = 0;
class Buffer {
    constructor({ size, usage, mappedAtCreation = false }) {
        this.ref = vk('buffer', size, usage, mappedAtCreation);
        this.size = size;
        if (mappedAtCreation) this.upload = new ArrayBuffer(size);
    }
    mapAsync() { if (verifyOnly) { vk("flush"); return Promise.resolve(); } return new Promise(resolve => pending[slot].push(resolve)); }
    getMappedRange(start = 0, length = this.size) {
        if (this.upload) return this.upload;
        return vk('read', this.ref, start, length);
    }
    unmap() {
        if (this.upload) device.queue.writeBuffer(this, 0, this.upload);
        this.upload = undefined;
    }
    destroy() { this.ref = undefined; }
}
class Image {
    constructor({ size, dimension, format, usage, mipLevelCount = 1 }) {
        const [x, y, z = 1] = size;
        this.ref = vk('image', format, x, y, z, dimension === '3d', mipLevelCount, usage,
                      dimension !== '3d' && z === 6 && x === y);
        this.width = x; this.height = y;
    }
    createView(v = {}) {
        return vk('view', this.ref, v.dimension ?? '', v.baseMipLevel ?? 0, v.mipLevelCount ?? 0,
                  v.baseArrayLayer ?? 0, v.arrayLayerCount ?? 0);
    }
    destroy() { this.ref = undefined; }
}
class Pass {
    constructor(info) {
        this.color = info?.colorAttachments[0]?.view;
        this.depth = info?.depthStencilAttachment;
    }
    setPipeline(p) { this.pipeline = p.ref; }
    setBindGroup(_, g) { this.group = g; }
    dispatchWorkgroups(x, y = 1, z = 1) {
        vk('dispatch', this.pipeline, this.group, x, y, z, null);
    }
    dispatchWorkgroupsIndirect(buffer, offset) {
        vk('dispatch', this.pipeline, this.group, offset, 0, 0, buffer.ref);
    }
    draw(n, instances = 1, first = 0, base = 0, indirect = null) {
        vk('draw', this.pipeline, this.group, this.color?.swapchain ? null : this.color,
           this.depth?.view, !!this.depth?.depthReadOnly, n, instances, first, base, indirect);
    }
    drawIndirect(buffer, offset) { this.draw(offset, 0, 0, 0, buffer.ref); }
    end() { this.pipeline = this.group = undefined; }
}
class Commands {
    beginComputePass() { return new Pass(); }
    beginRenderPass(d) { return new Pass(d); }
    clearBuffer(buffer, at = 0, size = buffer.size - at) { vk('clear', buffer.ref, at, size); }
    copyBufferToBuffer(from, offset, to, start, size) { vk('copy', from.ref, offset, to.ref, start, size); }
    copyTextureToBuffer({texture}, {buffer,bytesPerRow}, [x,y]) {
        vk('copyPixels',texture.ref,buffer.ref,x,y,bytesPerRow);
    }
    copyTextureToTexture(a, b, [x, y, z = 1]) {
        vk('copyImage', a.texture.ref, b.texture.ref, a.origin?.[2] ?? 0, b.origin?.[2] ?? 0, x, y, z);
    }
    finish() { return this; }
}
class Pipeline {
    constructor(a,b='',color='',depth='',write=false,strip=false) {
        this.ref = vk('pipeline', a,b,color,depth,write,strip);
        this.name = a;
    }
    getBindGroupLayout() { return this; }
}
export function retired(index) {
    slot = index;
    for (const done of pending[index].splice(0)) done();
}
export const device = {
    uploadEarth: (terrain, climate) => vk('earth',terrain.ref,climate.ref),
    terrainPages: (atlas,orders) => new Uint32Array(vk('terrain',atlas.ref,orders?.buffer ?? null)),
    queue: {
        writeBuffer(buffer, offset, data) {
            vk('write',buffer.ref,offset,data.buffer ?? data,data.byteOffset ?? 0,data.byteLength);
        },
        submit(commands) {
            if (commands.length !== 1 || !(commands[0] instanceof Commands)) throw Error('Invalid command stream');
            // vkQueueSubmit is issued once by the host at the end of the frame.
        },
    },
    // Native allocations throw synchronously on failure.
    pushErrorScope() {},
    popErrorScope() { return null; },
    createBuffer: d => new Buffer(d),
    createTexture: d => new Image(d),
    createSampler: d => vk('sampler', d.addressModeU === 'repeat', !!d.compare, d.mipmapFilter === 'linear'),
    createCommandEncoder: () => new Commands(),
    // Every entry point has already been compiled and validated before linking.
    createShaderModule: ({label}) => ({label, getCompilationInfo: () => Promise.resolve({messages:[]})}),
    createBindGroupLayout: () => ({}),
    createPipelineLayout: d => d.bindGroupLayouts[0],
    createComputePipelineAsync: async ({compute:c, layout}) => {
        const k = c.constants;
        if (k.FAMILIES && (k.FAMILIES !== 57344 || k.FIELDS !== 57344 || k.CHUNKS !== 983040 || k.MOST_KIDS !== 3072))
            throw Error('Ground store must match the compiled shader constants');
        const p = new Pipeline(c.module.label + (k.FOR_SPLITS ? '_splits' : '') + '.' + c.entryPoint);
        if (layout !== 'auto') layout.ref = p.ref;
        return p;
    },
    createRenderPipelineAsync: async ({vertex:v,fragment:f,depthStencil:d,primitive:p}) =>
        new Pipeline(v.module.label+'.'+v.entryPoint, f ? f.module.label+'.'+f.entryPoint : '',
            f?.targets[0]?.format, d?.format, !!d?.depthWriteEnabled, p?.topology === 'triangle-strip'),
    createBindGroup({layout,entries}) {
        try {
            return vk('group',layout.ref,...entries.flatMap(({binding,resource:r}) => [binding, r.buffer?.ref ?? r]));
        } catch(e) { throw Error(layout.name + ' ' + e.message); }
    }
};
Object.assign(globalThis, {
    performance:{ now: () => vk('now') },
    GPUBuffer:Buffer, GPUMapMode:{READ:1}, GPUShaderStage:{COMPUTE:4},
    GPUBufferUsage:{ MAP_READ:1,COPY_SRC:4,COPY_DST:8,UNIFORM:64,STORAGE:128,INDIRECT:256 },
    GPUTextureUsage:{ COPY_SRC:1,COPY_DST:2,TEXTURE_BINDING:4,STORAGE_BINDING:8,RENDER_ATTACHMENT:16 },
});
