/** Explicit capture mode is the only way to send Vulkan frames to the encoder. */
import { spawn } from 'node:child_process';
import { mkdirSync } from 'node:fs';
import { resolve } from 'node:path';
import { once } from 'node:events';
import { pipeline } from 'node:stream/promises';

mkdirSync('scratch/showcase',{recursive:true});
const dest='scratch/showcase/planet-flight.mp4';
const capture=spawn(resolve('FastMOTE.exe'),['--film','--ultra'],{cwd:'scratch',windowsHide:true,stdio:['ignore','pipe','inherit']});
const movie=spawn('ffmpeg',['-loglevel','error','-y','-f','rawvideo','-pixel_format','bgra',
    '-video_size','1920x1080','-framerate','30','-i','pipe:0','-an','-c:v','libx264','-crf','16',
    '-pix_fmt','yuv420p','-movflags','+faststart',dest],{windowsHide:true,stdio:['pipe','ignore','inherit']});
try {
    const [[renderer],[encoder]]=await Promise.all([once(capture,'close'),once(movie,'close'),pipeline(capture.stdout,movie.stdin)]);
    if(renderer!==0 || encoder!==0) throw Error('Capture failed. See scratch/native-film.log');
    console.log('Wrote',dest);
} finally {
    if(capture.exitCode===null) capture.kill();
    if(movie.exitCode===null) movie.kill();
}
