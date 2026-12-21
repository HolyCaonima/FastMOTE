/** WHY: separate GPU cost from the refresh rate. Exercise air, clear weather,
 * broken clouds and a solid overcast with the same camera and noise phase. */
import { load } from './idle.ts';
import { openPage, ready } from './chrome.ts';
import { serve } from './serve.ts';

const before = await load();
if (before === null || before > 20) {
    console.log(`The card is ${before ?? 'unknown'} % busy. No timings collected.`);
    process.exit(2);
}

const server = await serve();
try {
    const quality = process.argv[2] ?? 'balanced';
    const width = Number(process.argv[3] ?? 1920), height = Math.round(width * 9 / 16);
    if (!['fast', 'balanced', 'ultra'].includes(quality) || !Number.isInteger(width) || width < 320 || width > 8192) {
        throw new Error('Usage: npm run bench:weather -- [fast|balanced|ultra] [320..8192]');
    }
    const page = await openPage(`${server.url}?scene=fog&bench=weather&quality=${quality}`, { width, height, exactTimes: true });
    try {
        await ready(page);
        const report = await page.evaluate<string>(`(async () => {
            const { timer, errors, home, inside, above, cloud, fog, day, card, tour } = window.mote;
            if (!timer) throw new Error('GPU timestamp queries unavailable');
            const results = [];
            const n = 120;
            const q = (values, frac = 0.5) => values.length ? values.sort((a,b) => a-b)[Math.floor(values.length * frac)].toFixed(3) : '-';
            for (const view of ['clear', 'valley', 'inside', 'above', 'cloud', 'overcast', 'flight', 'smoke', 'descending', 'cycle']) {
                fog.setBase(1210);
                fog.plume = view === 'smoke' ? 1.8 : 0;
                fog.enabled = view !== 'clear';
                fog.coverage = view === 'overcast' ? 0.92 : 0.54;
                fog.cloud = 1;
                fog.wind = 14;
                fog.resetMotion(900);
                day.set(16.62);
                (view === 'above' ? above : view === 'inside' ? inside : view === 'cloud' ? cloud : home)();
                if (view === 'flight') tour();
                if (view === 'descending') fog.descend();
                if (view === 'cycle') window.dispatchEvent(new KeyboardEvent('keydown', { code: 'KeyL' }));
                const times = [];
                let count = 0, whole = 0;
                await new Promise(done => {
                    timer.onWhole = ms => { whole = ms; };
                    timer.onFrame = passes => {
                        if (++count <= 60) return;
                        const total = [...passes].reduce((s,[k,v]) => k.startsWith('weather') ? s+v : s,0);
                        times.push({whole,total,...Object.fromEntries(passes)});
                        if (times.length === n) { timer.onFrame = null; timer.onWhole = null; done(); }
                    };
                });
                const pass = key => q(times.map(t=>t[key]).filter(x=>x!==undefined));
                results.push([view, pass('whole'), q(times.map(t=>t.whole),.95), pass('total'), q(times.map(t=>t.total),.95),
                    pass('weather depth'), pass('weather slices'), pass('weather scan'), pass('weather far'),
                    pass('weather climate'), pass('weather light'), pass('weather diffuse'), pass('weather shafts'),
                    pass('valley'), pass('composite'), pass('temporal'), pass('present')].join(' | '));
            }
            if (errors.length) throw new Error(errors.join(' '));
            return [card + ' ' + fog.quality + ' ' + (fog.bytes / 1048576).toFixed(1) + ' MiB, ' + n + ' frames after 60 warm-up per view',
                    'View | Frame p50 | p95 | Weather p50 | p95 | Depth | Slices | Scan | Far | Climate | Light rebuild | Diffuse | Shafts | Terrain + sky | Composite | AA | Present', ...results].join('\\n');
        })()`, 180000);
        if (page.trouble.length) throw new Error(page.trouble.join('\n'));
        console.log(`${width} × ${height}, GPU ms\n${report}`);
    } finally {
        await page.close();
    }
} finally {
    await server.close();
}
await new Promise(done => setTimeout(done, 2500));
console.log(`GPU load ${before}% before, ${await load()}% after.`);
