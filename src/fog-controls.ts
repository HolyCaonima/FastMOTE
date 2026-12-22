/** WHY: the same weather, presets and units over the valley and the planet.
 * Planetary mist follows the ground and cloud bases follow large-scale relief. Z translates the cloud itself. */
import type { Fog } from './gpu/fog.ts';
import type { Control, Slide } from './panel.ts';
import type { Day } from './world/day.ts';

const presets = {
    ridge:    { label: 'Sunlit ridge', time: 17.26, coverage: 0.39, cloud: 1, base: 1210, thickness: 1680, density: 0.58, depth: 185, wind: 11 },
    banks:    { label: 'Rolling fog', time: 16.86, coverage: 0.36, cloud: 0.8, base: 1240, thickness: 820, density: 1.6, depth: 245, wind: 20 },
    cumulus:  { label: 'Cumulus', time: 14.4, coverage: 0.55, cloud: 1.16, base: 790, thickness: 1690, density: 0.45, depth: 125, wind: 16 },
    inverted: { label: 'Cloud sea', time: 16.7, coverage: 0.78, cloud: 0.95, base: 220, thickness: 840, density: 0.76, depth: 190, wind: 9 },
    stratus:  { label: 'Low stratus', time: 7.32, coverage: 0.62, cloud: 0.78, base: -95, thickness: 610, density: 0.55, depth: 195, wind: -18 },
    storm:    { label: 'Storm front', time: 15.9, coverage: 0.87, cloud: 1.72, base: 610, thickness: 2170, density: 1.4, depth: 195, wind: 30 },
    plume:    { label: 'River smoke', time: 16.96, coverage: 0.26, cloud: 0.84, base: 1650, thickness: 1380, density: 0.085, depth: 345, wind: 19 },
    passage:  { label: 'Cloud break', time: 17.29, coverage: 0.54, cloud: 1.05, base: 980, thickness: 1690, density: 0.56, depth: 185, wind: 14 },
    sunset:   { label: 'After the rain', time: 17.46, coverage: 0.32, cloud: 0.91, base: 1410, thickness: 2050, density: 0.79, depth: 205, wind: 7 },
    landing:  { label: 'Settled cloud', time: 16.92, coverage: 0.55, cloud: 0.64, base: -260, thickness: 1120, density: 0.26, depth: 112, wind: 12 },
};
type Preset = keyof typeof presets;
type Field = 'density' | 'depth' | 'lift' | 'wind' | 'base' | 'thickness' | 'coverage' | 'cloud' | 'cloudDetail' | 'scatter' | 'convection' | 'shafts' | 'bearing' | 'plume';
const convection: Record<Preset, number> = { ridge: 0.72, banks: 0.43, inverted: 0.22, stratus: 0.05, storm: 0.86, cumulus: 1, sunset: 0.88, passage: 1, landing: 0.56, plume: 0.55 };

export function weatherTrack(fog: Fog, set: (hours: number) => void) {
    let cycle = false, elapsed = 0;
    const snapshot = () => ({
        base: fog.base, thickness: fog.thickness, convection: fog.convection, density: fog.density,
        depth: fog.depth, cloud: fog.cloud, coverage: fog.coverage, wind: fog.wind, bearing: fog.bearing,
    });
    let origin = snapshot();
    const sequence: Preset[] = ['cumulus', 'storm', 'landing', 'banks', 'sunset'];
    const begin = () => {
        cycle = true;
        elapsed = 0;
        fog.enabled = true;
        fog.setBase(fog.base);
        origin = snapshot();
    };
    // Interpolate the weather parameters. The moving water and illumination
    // are never reset. The clock and camera are independent of this track.
    const animate = (dt: number) => {
        if (!cycle || fog.paused || !fog.enabled) return;
        const count = sequence.length + 1;
        elapsed = (elapsed + dt) % (12 * count);
        const i = Math.floor(elapsed / 12);
        const state = (k: number) => {
            if (!k || k === count) return origin;
            const name = sequence[k - 1]!;
            return { ...presets[name], convection: convection[name], bearing: origin.bearing + 27 * Math.sin(k * 1.16) };
        };
        const a = state(i), b = state(i + 1);
        const s = 0.5 - 0.5 * Math.cos(Math.PI * (elapsed / 12 - i));
        for (const k of Object.keys(origin) as (keyof typeof origin)[]) fog[k] = a[k] + s * (b[k] - a[k]);
    };
    const apply = (name: Preset) => {
        if (!Object.hasOwn(presets, name)) return;
        cycle = false;
        const { time, label: _, ...values } = presets[name];
        Object.assign(fog, values, { enabled: true, plume: name === 'plume' ? 1.85 : 0, bearing: 0, lift: 0, scatter: 1, convection: convection[name], shafts: 1, debug: 0, paused: false });
        fog.setBase(values.base);
        set(time);
    };
    return {
        apply, animate, begin, active: () => cycle,
        stop: () => { cycle = false; },
        toggle: () => { if (cycle) cycle = false; else begin(); },
    };
}

export function fogControls(fog: Fog, day: Day, set: (hours: number) => void) {
    const options = new URLSearchParams(location.search);
    const valley = options.get('scene') === 'fog';
    const { apply, animate, begin, stop, active, toggle } = weatherTrack(fog, set);
    const menu = document.createElement('div');
    menu.id = 'weather-tools';
    const select = document.createElement('select');
    select.setAttribute('aria-label', 'Weather preset');
    for (const [key, p] of Object.entries(presets)) select.add(new Option(p.label, key));
    const initial = options.get('preset') ?? (valley ? 'ridge' : '');
    if (Object.hasOwn(presets, initial)) {
        select.value = initial;
        apply(initial as Preset);
    } else {
        select.add(new Option('Weather presets', '', true, true), 0);
    }
    select.onchange = () => { if (select.value) apply(select.value as Preset); };
    const quality = document.createElement('select');
    quality.setAttribute('aria-label', 'Weather quality');
    for (const name of ['fast', 'balanced', 'ultra']) quality.add(new Option(name[0]!.toUpperCase() + name.slice(1), name));
    quality.value = fog.quality;
    quality.title = 'Change grid resolutions and reload the scene';
    quality.onchange = () => {
        const next = new URL(location.href);
        next.searchParams.set('quality', quality.value);
        if (select.value) next.searchParams.set('preset', select.value);
        for (const key of fields) next.searchParams.set(key, String(fog[key]));
        next.searchParams.set('time', String(day.hours));
        next.searchParams.set('fog', fog.enabled ? '1' : '0');
        location.href = next.href;
    };
    menu.append(select, quality);
    document.getElementById('panel-body')!.prepend(menu);
    fog.enabled = options.get('fog') !== '0';
    fog.temporal = options.get('history') !== '0';
    const hour = Number(options.get('time') ?? day.hours);
    if (Number.isFinite(hour)) set(hour);
    const fields: Field[] = [];
    const slider = (key: Field, label: string, least: number, most: number, step: number, unit: string): Slide => {
        fields.push(key);
        const initial = Number(options.get(key) ?? fog[key]);
        const update = (v: number) => { stop(); if (key === 'base') fog.setBase(v); else fog[key] = v; };
        if (Number.isFinite(initial)) update(Math.min(most, Math.max(least, initial)));
        return {
            label, least, most, step, value: () => fog[key], set: update,
            said: () => key === 'coverage' ? Math.round(fog.coverage * 100) + '%' : fog[key].toFixed(step < 1 ? 2 : 0) + unit,
        };
    };
    const slides: Slide[] = [
        { label: 'Time of day', least: 0, most: 24, step: 0.02, value: () => day.hours, said: () => day.clock, set },
        slider('coverage', 'Cloud cover', 0, 1, 0.01, ''),
        slider('base', 'Cloud base', -600, 3200, 5, ' m'),
        slider('thickness', 'Cloud depth', 100, 3200, 10, ' m'),
        slider('cloud', 'Cloud density', 0, 3, 0.05, '×'),
        slider('convection', 'Convection', 0, 1, 0.01, ''),
        ...(valley ? [] : [slider('cloudDetail', 'Cloud edge detail', 0, 1, 0.05, '')]),
        slider('density', 'Fog density', 0, 3, 0.05, '×'),
        slider('depth', 'Fog depth', 10, 550, 1, ' m'),
        slider('plume', 'Thin smoke', 0, 3, 0.05, '×'),
        slider('lift', 'Fog lift', -150, 1200, 1, ' m'),
        slider('wind', 'Wind', -40, 40, 1, ' m/s'),
        slider('bearing', 'Direction', -180, 180, 1, '°'),
        slider('scatter', 'Multi-scatter', 0, 1.5, 0.05, '×'),
        slider('shafts', 'Light shafts', 0, 1, 0.05, '×'),
    ];
    if (options.get('cycle') === '1') begin();
    return {
        animate, slides,
        controls: [
            { label: 'Clouds and fog', key: 'Y', quick: valley, state: () => fog.enabled, act: () => { fog.enabled = !fog.enabled; } },
            { label: 'Lower cloud', key: 'Z', quick: valley, state: () => fog.landed, act: () => { stop(); fog.descend(); } },
            { label: 'Weather cycle', key: valley ? 'L' : '1', quick: valley, state: active, act: toggle },
            { label: 'Freeze wind and lift', key: 'E', state: () => fog.paused, act: () => { fog.paused = !fog.paused; } },
            { label: 'Temporal reconstruction', key: 'Q', state: () => fog.temporal, act: () => { fog.temporal = !fog.temporal; } },
        ] satisfies Control[],
    };
}
