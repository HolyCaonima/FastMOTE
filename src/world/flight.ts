/** Shared trajectory for the MOTE page, native preview and film. Heights are
 * metres above the landing point. Only the camera needs this elevation. */
import type { Camera, Vec3 } from '../camera.ts';

// Ground reported by the native foot rays at the standard landing site.
export const LANDING_HEIGHT = 1553.43;

// The default route descends through a high-density column, then curves back
// over the ridge as the ground nears.
// Keep the surveyed cloud column at its original altitude above sea level.
export const CLOUD_VIEW = 2792.70 - LANDING_HEIGHT;
export const ABOVE_CLOUD = CLOUD_VIEW + 1350;

export function placeCamera(camera: Camera, up: Vec3, radius: number, h: number, pitch: number, turn: number, offset: number) {
    const d = Math.hypot(up[0], up[2]);
    const west: Vec3 = d > 1e-6 ? [-up[2]/d,0,up[0]/d] : [1,0,0];
    const north: Vec3 = [-west[2]*up[1],west[2]*up[0]-west[0]*up[2],west[0]*up[1]];
    const v = up.map((x,k) => x*radius + offset*(250*west[k]! + 2750*north[k]!));
    const len = Math.hypot(...v);
    const eye = v.map(x => x*(radius+h)/len) as Vec3;
    camera.look(eye, [eye[0]+30,eye[1]+8,eye[2]+20]);
    camera.pitch = pitch;
    camera.turn(turn);
}

export function descent(u: number): [number, number, number, number] {
    const smooth = (v: number) => {
        const t = Math.min(1, Math.max(0, v));
        return t*t*(3-2*t);
    };
    // Interpolate log distance so the clouds get several seconds of flight.
    const keys = [11600000, 3400000, 248000, 21800, 4700, 2490, 1340, 294, 43, 5.6, 1.7].map(Math.log);
    const x = Math.max(0, Math.min(1,u)) * (keys.length-1);
    const i = Math.min(keys.length-2, Math.floor(x));
    const t = x-i;
    const a = keys[i]!, b = keys[i+1]!;
    const m = i ? (b-keys[i-1]!) * 0.5 : 0;
    const n = i+2 < keys.length ? (keys[i+2]!-a) * 0.5 : 0;
    const height = Math.exp(a + (b-a)*smooth(t) + t*(1-t)*(m*(1-t)-n*t));
    const pitch = -Math.PI/2 + 1.16*smooth((u-0.21)/0.23) + 0.48*smooth((u-0.44)/0.21) - 0.15*smooth((u-0.85)/0.15);
    return [height, pitch, -0.72 + 0.88*smooth(u), 1 - smooth((u-0.56)/0.118)];
}
