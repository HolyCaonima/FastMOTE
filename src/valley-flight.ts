/** A continuous descent from above the deck to a few metres over the river.
 * All controls are world-space poses. Changing the clouds changes the flight
 * ceiling but leaves the shoreline and the path through the trees fixed. */
import type { Camera } from './camera.ts';

export function approach(camera: Camera, u: number, ceiling: number): void {
    const t = Math.min(1, Math.max(0, u));
    const fall = Math.min(1, t * 1.16);
    const glide = fall * fall * (3 - 2 * fall);
    const bank = Math.sin(t * Math.PI);
    const x = -790 + 420 * t + 155 * bank;
    const z = -2800 + 2220 * t;
    const y = 51 + 75 * (1 - t) + (Math.min(3820, Math.max(1550, ceiling + 380)) - 126) * (1 - glide);
    const pitch = -0.18 - 0.64 * bank * bank + 0.245 * t;
    const heading = 0.41 - 0.24 * Math.sin(2 * t * Math.PI);
    camera.look([x, y, z], [x + Math.sin(heading) * 1500, y + Math.tan(pitch) * 1500, z + Math.cos(heading) * 1500]);
}
