/**
 * WHY: exercise the weather passes on the real GPU, including on a machine that
 * cannot draw atomic splats. Read pixels from the canvas before presentation.
 */
import { openPage, ready } from './chrome.ts';
import { serve } from './serve.ts';

const server = await serve();
try {
    const page = await openPage(server.url + '?scene=fog&wind=0', { width: 800, height: 450 });
    try {
        await ready(page);
        const result = await page.evaluate<string[]>(`(async () => {
            const passed = [];
            function check(test, message) {
                if (!test) throw new Error(message);
                passed.push(message);
            }
            const { fog, day, camera, errors } = window.mote;
            const { density, cloud, base, thickness, coverage, convection } = fog;
            const canvas = document.getElementById('view');
            const ctx = new OffscreenCanvas(200, 112).getContext('2d', { willReadFrequently: true });
            const frame = () => new Promise(done => requestAnimationFrame(() => {
                ctx.drawImage(canvas, 0, 0, 200, 112);
                done(ctx.getImageData(0, 0, 200, 112).data);
            }));
            const key = (k) => window.dispatchEvent(new KeyboardEvent('keydown', { code: 'Key' + k }));
            const changed = (a, b, y = 0, end = 112) => {
                let total = 0;
                for (let i = y * 800; i < end * 800; i += 4) {
                    if (Math.abs(a[i] - b[i]) + Math.abs(a[i+1] - b[i+1]) + Math.abs(a[i+2] - b[i+2]) > 3) total++;
                }
                return total;
            };
            const still = await frame();
            check(changed(still, await frame()) === 0, 'Still air gives a stable view');
            key('Y');
            const clear = await frame();
            check(!fog.enabled && changed(still, clear, 55) > 1000, 'Fog changes the valley floor');
            check(changed(still, clear, 0, 36) > 200, 'Clouds change the upper view');
            key('Y');
            fog.density = 0;
            const clouds = await frame();
            check(changed(still, clouds, 55) > 600 && changed(clouds, clear) > 600, 'Clouds persist independently of ground fog');
            fog.cloud = 0;
            check(changed(clear, await frame()) === 0, 'With both densities zero the clear scene is identical');
            fog.density = density;
            // Isolate the water here. The terrain now also throws a shadow
            // through clear air, even above the top of a low bank.
            fog.shafts = 0;
            const mist = await frame();
            check(changed(mist, clear, 0, 24) === 0 && changed(mist, clear, 55) > 600, 'Isolated low fog leaves the upper view clear');
            fog.shafts = 1;
            key('U');
            const over = await frame();
            check(over.subarray(0, 24 * 800).every(v => v === 255), 'Low fog has unit transmittance above the bank with shafts on');
            key('U');
            fog.cloud = cloud;
            check(changed(still, await frame()) === 0, 'Re-enabling both layers restores the view');
            fog.scatter = 0;
            check(changed(still, await frame()) > 500, 'Higher scattering orders contribute light');
            fog.scatter = 1;
            fog.shafts = 0;
            check(changed(still, await frame()) > 50, 'Cloud shadow changes the single-scattered light in air');
            fog.shafts = 1;
            fog.convection = 0.05;
            check(changed(still, await frame()) > 500, 'Changing the vertical profile reshapes the cloud deck');
            fog.convection = convection;
            key('Z');
            fog.step(30);
            check(fog.landed && fog.base < 0 && changed(still, await frame()) > 1000, 'A cloud can settle onto the ground');
            key('Z');
            fog.step(30);
            check(!fog.landed && fog.base === base && changed(still, await frame()) === 0, 'Lifting restores the same cloud');

            // Optical depths add where two media occupy the same cell. The debug
            // view returns raw transmittance, before tone mapping or dithering.
            key('U');
            key('F');
            Object.assign(fog, {base:-168, thickness:690, cloud:0.28, density:0.32, coverage:0.64});
            const together = await frame();
            fog.cloud = 0;
            const fogT = await frame();
            fog.cloud = 0.28;
            fog.density = 0;
            const cloudT = await frame();
            let residual = 0, overlap = 0, brighter = 0;
            for (let i = 0; i < together.length; i += 4) {
                const a = fogT[i] / 255, b = cloudT[i] / 255, t = together[i] / 255;
                if (a > .02 && a < .98 && b > .02 && b < .98) {
                    overlap++;
                    residual += Math.abs(t - a*b);
                    if (t > Math.min(a,b) + .02) brighter++;
                }
            }
            check(overlap > 200 && residual/overlap < .015 && brighter < .01 * overlap,
                'T(mixed) = T(fog) × T(cloud), samples ' + overlap + ', mean error ' + (residual/overlap).toFixed(5) + ', leaks ' + brighter);
            key('U');
            key('R');
            Object.assign(fog, {density, cloud, base, thickness, coverage});
            fog.wind = 7;
            fog.step(9);
            fog.wind = 0;
            const moved = await frame();
            check(changed(still, moved) > 1000 && changed(moved, await frame()) === 0, 'Wind advances and freezes without resetting');
            fog.lift = 300;
            check(changed(moved, await frame()) > 1000, 'A lifted bank leaves the valley');
            fog.lift = 0;
            key('F');
            const low = await frame();
            check(camera.eye[1] < 100 && changed(moved, low) > 1000, 'The camera flies inside');
            key('X');
            check(changed(low, await frame()) > 100, 'Sun shadows affect the view');
            key('X');
            key('R');
            check(changed(moved, await frame()) === 0, 'Returning to the ridge keeps the world placement');
            key('B');
            const inCloud = await frame();
            key('O');
            check(camera.eye[1] > base + thickness && changed(inCloud, await frame()) > 1000, 'Both cloud viewpoints are reachable');
            // An arbitrarily slow wind enables jitter while keeping world
            // coordinates unchanged to shader precision over this test.
            fog.wind = 1e-12;
            await frame();
            await frame();
            key('F');
            const cut = await frame();
            fog.wind = 0;
            check(changed(cut, await frame()) === 0, 'A cut from the cloud tops to the river rejects the old image');
            key('R');
            fog.wind = -18;
            await frame();
            await frame();
            key('E');
            const frozen = await frame();
            check(fog.paused && changed(frozen, await frame()) === 0, 'Freezing reversed wind clears temporal jitter');
            key('E');
            key('Q');
            check(!fog.temporal && !fog.paused, 'Temporal integration can be disabled');
            key('Q');
            key('P');
            await frame();
            check(fog.temporal && camera.eye[1] < 180, 'The flight starts below the cloud deck');
            key('R');
            fog.wind = 0;
            Object.assign(fog, { density: 0, cloud: 0, plume: 1.7, depth: 345, bearing: 0 });
            key('U');
            const plume = await frame();
            check(plume.filter((v, i) => !(i % 4) && v < 242).length > 25, 'The local plume works without global fog or clouds');
            fog.bearing = 90;
            check(changed(plume, await frame()) > 50, 'Turning the wind bends a world-anchored plume');
            key('U');
            Object.assign(fog, { density, cloud, plume: 0, bearing: 0, depth: 185, wind: 14 });
            key('L');
            await frame();
            await frame();
            check(fog.coverage !== coverage && fog.bearing !== 0, 'The weather cycle evolves coverage and wind direction');
            key('E');
            const hold = await frame();
            check(changed(hold, await frame()) === 0, 'Freeze stops the weather cycle, advection and jitter together');
            key('E');
            key('L');
            const stopped = fog.coverage;
            await frame();
            check(stopped === fog.coverage, 'Stopping the cycle retains the current state');
            fog.wind = 0;
            const sunlit = await frame();
            day.set(0);
            check(changed(sunlit, await frame()) > 1000, 'Night changes the scattered light');

            // Validate the planet composition shader even when the splat writer is unavailable.
            const { computeProgram } = await import('/src/gpu/programs.ts');
            const adapter = await navigator.gpu.requestAdapter();
            const device = await adapter.requestDevice();
            try {
                await computeProgram({ device }, 'shade');
                passed.push('The planet shading pipeline compiles');
            } finally { device.destroy(); }
            check(document.getElementById('trouble').hidden && !errors.length, 'No WebGPU errors on the page');
            return passed;
        })()`);
        if (page.trouble.length) throw new Error(page.trouble.join('\n'));
        for (const line of result) console.log('PASS', line);
    } finally {
        await page.close();
    }
} finally {
    await server.close();
}
