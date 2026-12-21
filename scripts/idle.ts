// WHY: share the same idle-card check between the splat and weather measurements.
import { execFileSync } from 'node:child_process';

/** Percent busy, the highest of a few looks, or null where the tool is missing. */
export async function load(): Promise<number | null> {
    let most = 0;
    for (let i = 0; i < 5; i++) {
        try {
            const text = execFileSync('nvidia-smi', ['--query-gpu=utilization.gpu', '--format=csv,noheader,nounits'], { encoding: 'utf8' });
            most = Math.max(most, Number(text.trim().split('\n')[0]));
        } catch {
            return null;
        }
        await new Promise((done) => { setTimeout(done, 300); });
    }
    return most;
}
