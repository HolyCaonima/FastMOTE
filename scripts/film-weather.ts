/** Capture real WebGPU frames with a fixed weather step. Requires ffmpeg on PATH.
 * The frame rate of this offline capture says nothing about live performance. */
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { mkdirSync, writeFileSync } from 'node:fs';
import { openPage, ready } from './chrome.ts';
import { serve } from './serve.ts';

const dir = 'scratch/showcase';
mkdirSync(dir, { recursive: true });
const server = await serve();
try {
    const page = await openPage(server.url + '?scene=fog&hud=0&quality=ultra&wind=0', { width: 1920, height: 1080 });
    try {
        await ready(page);
        await page.evaluate(`(async () => {
            const { camera, fog, day } = window.mote;
            const { approach } = await import('/src/valley-flight.ts');
            const canvas = document.getElementById('view');
            const preset = document.querySelector('#weather-tools select');
            const step = fog.step.bind(fog);
            fog.step = () => {};
            const set = (name, distance) => {
                preset.value = name;
                preset.dispatchEvent(new Event('change'));
                fog.resetMotion(distance);
            };
            const pose = (i) => {
                if (i < 120) {
                    if (!i) set('ridge', 900);
                    const t = i / 120;
                    camera.look([-400 + t*55, 260 - t*35, -1500 + t*105], [500, 380, 550]);
                } else if (i < 240) {
                    if (i === 120) set('plume', 900);
                    const t = (i - 120) / 120;
                    camera.look([-310 + t*65, 185 - 37*t, -1280 + 113*t], [170, 118, -430]);
                } else if (i < 540) {
                    if (i === 240) {
                        set('ridge', 700);
                        Object.assign(fog, { base: 890, thickness: 1310, coverage: 0.515, cloud: 0.75, wind: 19 });
                        day.set(17.17);
                    }
                    if (i === 268) fog.descend();
                    const t = (i - 240) / 300;
                    camera.look([-610 + 285*t, 396 - 213*t, -1710 + 430*t], [425, 348 - 182*t, 545]);
                } else {
                    if (i === 540) set('passage', 220);
                    approach(camera, (i - 540) / 539, fog.base + fog.thickness + fog.datum);
                }
            };
            window.take = async (first, count) => {
                const frames = [];
                for (let i = first; i < first + count; i++) {
                    pose(i);
                    if ([0,120,240,540].includes(i)) {
                        for (let k = 0; k < 12; k++) await new Promise(requestAnimationFrame);
                    }
                    step(1/30);
                    frames.push(await new Promise(resolve => requestAnimationFrame(() => {
                        resolve(canvas.toDataURL('image/jpeg', 0.978).split(',')[1]);
                    })));
                }
                return frames;
            };
        })()`);
        const movie = spawn('ffmpeg', [
            '-loglevel', 'error', '-y', '-f', 'image2pipe', '-framerate', '30', '-vcodec', 'mjpeg', '-i', 'pipe:0',
            '-an', '-c:v', 'libx264', '-crf', '16', '-pix_fmt', 'yuv420p', '-movflags', '+faststart', dir + '/weather.mp4',
        ], { windowsHide: true, stdio: ['pipe', 'ignore', 'inherit'] });
        const exit = once(movie, 'close');
        try {
            for (let i = 0; i < 1080; i += 12) {
                const frames = await page.evaluate<string[]>('take(' + i + ', 12)');
                for (const [j, encoded] of frames.entries()) {
                    const data = Buffer.from(encoded, 'base64');
                    if ((i + j) % 60 === 0 || i + j === 1079) writeFileSync(dir + '/' + (i + j) + '.jpg', data);
                    if (!movie.stdin.write(data)) await once(movie.stdin, 'drain');
                }
                if (i % 120 === 0) console.log('Captured frame', i);
            }
        } finally {
            movie.stdin.end();
            if ((await exit)[0] !== 0) throw new Error('ffmpeg could not finish the movie');
        }
        const errors = [...page.trouble, ...await page.evaluate<string[]>('window.mote.errors')];
        if (errors.length) throw new Error(errors.join('\n'));
        console.log('Wrote', dir + '/weather.mp4');
    } finally { await page.close(); }
} finally { await server.close(); }
