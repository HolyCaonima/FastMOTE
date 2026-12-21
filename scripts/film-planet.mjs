/**
 * Offscreen MOTE capture on native Dawn. The engine, feature requirements and
 * shaders are identical to the browser planet. See docs/weather.md for setup.
 */
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { mkdirSync } from 'node:fs';
import { createRequire } from 'node:module';
import { pathToFileURL } from 'node:url';
import { createServer } from 'vite';

const local = createRequire(new URL('../scratch/native/package.json', import.meta.url));
const { create, globals } = await import(pathToFileURL(local.resolve('webgpu')).href);
Object.assign(globalThis, globals);
navigator.gpu = create(['backend=vulkan']);
globalThis.location = { search: '?quality=ultra' };

const width = 1920, height = 1080, frames = 720;
const dir = 'scratch/showcase';
mkdirSync(dir, { recursive: true });
const server = await createServer({ server: { middlewareMode: true, hmr: false, watch: null }, appType: 'custom', logLevel: 'error' });
const load = name => server.ssrLoadModule('/src/' + name + '.ts');
const smooth = x => {
    const t = Math.min(1, Math.max(0, x));
    return t * t * (3 - 2 * t);
};

async function film(gpu) {
    const { buildGround, roomOf, RADIUS } = await load('world/ground');
    const { Renderer } = await load('gpu/frame');
    const { Camera } = await load('camera');
    const { Day } = await load('world/day');
    const { device } = gpu;
    const renderer = new Renderer(gpu, 'rgba8unorm');
    await renderer.setScene(await buildGround(gpu, roomOf(1)));
    const camera = new Camera();
    renderer.round = camera.round = true;
    renderer.watch = renderer.moving = false;
    const place = [0.2, 0.6, -0.8];
    const up = place.map(v => v / Math.hypot(...place));
    const at = h => up.map(n => n * h);
    const day = new Day(place, 15.5);
    renderer.look.sun = day.sun;
    renderer.resize(640, 360);

    async function draw(n, target = null) {
        for (let i = 0; i < n; i++) {
            renderer.frame(camera.view(), target);
            await device.queue.onSubmittedWorkDone();
            if (i % 5 === 4) await new Promise(done => setTimeout(done, 2));
            if (gpu.errors.length) throw new Error(gpu.errors.join('\n'));
        }
    }

    // Use the walker's actual height probe to find the landing datum.
    let high = RADIUS + 15000;
    for (const next of [2000, 150, 12, 180]) {
        let depth = NaN;
        renderer.onFeet = (_, h) => { depth = h[12]; };
        renderer.feet = { at: at(high), down: up.map(x => -x) };
        camera.look(at(high), [0, 0, 0]);
        renderer.deep = next;
        await draw(40);
        if (!Number.isFinite(depth) || depth < -1e8) throw new Error('Ground probe missed');
        high += depth + next;
    }
    renderer.feet = renderer.onFeet = null;
    const east = Math.hypot(place[0], place[2]);
    Object.assign(renderer.fog, {
        direction: [-place[2] / east, 0, place[0] / east], datum: high - RADIUS - 180,
        enabled: true, density: 0.86, coverage: 0.49, base: 620, thickness: 1180, depth: 168, wind: 12,
    });
    day.set(16.27);
    renderer.look.sun = day.sun;
    renderer.resize(width, height);
    const pic = device.createTexture({
        size: [width, height], format: 'rgba8unorm', usage: GPUTextureUsage.RENDER_ATTACHMENT | GPUTextureUsage.COPY_SRC,
    });
    const view = pic.createView();
    const buffer = device.createBuffer({ size: width * height * 4, usage: GPUBufferUsage.COPY_DST | GPUBufferUsage.MAP_READ });
    const position = u => {
        const h = 42 * Math.exp(Math.log(11600000 / 42) * (1 - smooth(u)) ** 1.85);
        const eye = at(RADIUS + renderer.fog.datum + h);
        camera.look(eye, [eye[0] + 30, eye[1] + 8, eye[2] + 20]);
        renderer.deep = h;
        camera.pitch = -Math.PI / 2 + 0.92 * smooth((u - 0.23) / 0.35) + 0.71 * smooth((u - 0.52) / 0.42);
        camera.turn(-0.72 + 0.88 * smooth(u));
    };
    position(0);
    await draw(90);
    await draw(15, view);
    renderer.moving = true;
    const movie = spawn('ffmpeg', [
        '-loglevel', 'error', '-y', '-f', 'rawvideo', '-pixel_format', 'rgba', '-video_size', width + 'x' + height,
        '-framerate', '30', '-i', 'pipe:0', '-an', '-c:v', 'libx264', '-crf', '16', '-pix_fmt', 'yuv420p',
        '-movflags', '+faststart', dir + '/planet.mp4',
    ], { windowsHide: true, stdio: ['pipe', 'ignore', 'inherit'] });
    const exit = once(movie, 'close');
    try {
        for (let i = 0; i < frames; i++) {
            position(i / (frames - 1));
            renderer.fog.step(1 / 30);
            await draw(1, view);
            const e = device.createCommandEncoder();
            e.copyTextureToBuffer({ texture: pic }, { buffer, bytesPerRow: width * 4 }, [width, height]);
            device.queue.submit([e.finish()]);
            await buffer.mapAsync(GPUMapMode.READ);
            const data = Buffer.from(new Uint8Array(buffer.getMappedRange()));
            buffer.unmap();
            if (!movie.stdin.write(data)) await once(movie.stdin, 'drain');
            if (!(i % 120)) console.log('Captured frame', i);
        }
    } finally {
        movie.stdin.end();
        if ((await exit)[0] !== 0) throw new Error('ffmpeg could not finish the movie');
    }
    console.log('Wrote', dir + '/planet.mp4');
}

try {
    const { openGpu } = await load('gpu/device');
    const gpu = await openGpu(console.error);
    try { await film(gpu); } finally { gpu.device.destroy(); }
} finally {
    delete navigator.gpu;
    await server.close();
}
