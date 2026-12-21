import {build} from 'vite';
import {resolve} from 'node:path';
await build({
    configFile:false, publicDir:false,
    build:{ outDir:'scratch/spv', emptyOutDir:false, minify:false, target:'es2022',
        lib:{ entry:resolve('native/planet.js'), name:'FastMOTE', formats:['iife'], fileName:()=>'mote.iife.js' } }
});
