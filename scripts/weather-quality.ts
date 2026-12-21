/**
 * WHY: compare the same wind phase, pose and light across the three profiles.
 * Read raw T separately from display luma. Compare T to independent two-
 * and four-metre quadrature. All profiles share the same lighting model.
 */
import { openPage, ready } from './chrome.ts';
import { serve } from './serve.ts';

const server = await serve();
const width = 960, height = 540;

async function frames(quality: string): Promise<Record<string, string>> {
    const page = await openPage(server.url + '?scene=fog&wind=0&hud=0&quality=' + quality + (quality === 'ultra' ? '&reference' : ''), { width, height });
    try {
        await ready(page);
        const data = await page.evaluate<Record<string, string>>(`(async () => {
            const { fog, home, above, inside, cloud, camera, errors, reference } = window.mote;
            const { approach } = await import('/src/valley-flight.ts');
            const dive = () => {
                const preset = document.querySelector('#weather-tools select');
                preset.value = 'passage';
                preset.dispatchEvent(new Event('change'));
                fog.resetMotion(220);
                fog.step(6);
                fog.wind = 0;
                approach(camera, 180 / 539, 2695);
            };
            const canvas = document.getElementById('view');
            const { width, height } = canvas;
            const ctx = new OffscreenCanvas(width, height).getContext('2d', {willReadFrequently:true});
            const images = {};
            for (const [view, place] of Object.entries({home, above, inside, cloud, landed:home, dive})) {
                if (view === 'landed') { fog.descend(); fog.step(30); }
                place();
                for (const debug of [0,1]) {
                    fog.debug = debug;
                    const pixels = await new Promise(resolve => requestAnimationFrame(() => {
                        ctx.drawImage(canvas, 0, 0);
                        resolve(ctx.getImageData(0,0,width,height).data);
                    }));
                    const grey = new Uint8Array(width*height);
                    for (let k=0; k<grey.length; k++) {
                        const i = k*4;
                        grey[k] = debug ? pixels[i] : Math.round(.2126*pixels[i]+.7152*pixels[i+1]+.0722*pixels[i+2]);
                    }
                    let text = '';
                    for (let i=0; i<grey.length; i+=8192) text += String.fromCharCode(...grey.subarray(i,i+8192));
                    images[view + (debug ? ' T' : ' Y')] = btoa(text);
                }
                if (reference) {
                    images[view + ' fine'] = JSON.stringify(await reference(2));
                    images[view + ' coarse'] = JSON.stringify(await reference(4));
                }
            }
            if (errors.length) throw new Error(errors.join(' '));
            return images;
        })()`);
        if (page.trouble.length) throw new Error(page.trouble.join('\n'));
        return data;
    } finally { await page.close(); }
}

try {
    const reference = await frames('ultra');
    console.log('960 × 540, absolute differences vs Ultra in 8-bit display luma (Y) and transmittance (T)');
    console.log('Profile | View | Mean | p95 | p99');
    for (const profile of ['ultra', 'balanced', 'fast']) {
        const values = profile === 'ultra' ? reference : await frames(profile);
        for (const [key, text] of Object.entries(reference)) {
            if (!key.endsWith(' Y') && !key.endsWith(' T')) continue;
            const a = Buffer.from(text, 'base64');
            const b = Buffer.from(values[key]!, 'base64');
            if (a.length !== width * height || b.length !== a.length) throw new Error('Inconsistent viewport');
            const errors = a.map((v, i) => Math.abs(v - b[i]!)).sort();
            const mean = errors.reduce((sum, e) => sum + e, 0) / errors.length;
            if (profile !== 'ultra') console.log([profile, key, mean.toFixed(3), errors[Math.floor(a.length*.95)], errors[Math.floor(a.length*.99)]].join(' | '));
            if (key.endsWith(' T')) {
                const prefix = key.slice(0, -1);
                const fine = JSON.parse(reference[prefix + 'fine']!) as number[];
                const coarse = JSON.parse(reference[prefix + 'coarse']!) as number[];
                if (fine.length !== width * height / 25 || fine.length !== coarse.length ||
                    ![...fine, ...coarse].every(v => Number.isFinite(v) && v >= 0 && v <= 1)) throw new Error('Invalid reference');
                const drift = fine.reduce((s, v, i) => s + Math.abs(v - coarse[i]!), 0) / fine.length;
                if (drift > 0.001) throw new Error('Reference has not converged');
                const error = fine.map((v, i) => {
                    const x = (i % (width / 5)) * 5 + 2, y = Math.floor(i / (width / 5)) * 5 + 2;
                    return Math.abs(v - b[y * width + x]! / 255);
                }).sort((x, y) => x - y);
                const mae = error.reduce((s, e) => s + e, 0) / error.length;
                if (mae > 0.02) throw new Error(profile + ' ' + key + ' transmittance MAE ' + mae + ' exceeds 0.02');
                console.log([profile, key + ' vs 2 m [0..1]', mae, error[Math.floor(error.length*.95)]!, error[Math.floor(error.length*.99)]!]
                    .map(v => typeof v === 'number' ? v.toFixed(5) : v).join(' | ') + ' (4 m drift ' + drift.toFixed(6) + ')');
            }
        }
    }
} finally { await server.close(); }
