import {verify} from './verify.js';
import {verifyTerrain} from './verify-terrain.js';
import {device, retired} from './graph.js';
import {buildGround, roomOf, RADIUS} from '../src/world/ground.ts';
import {Renderer} from '../src/gpu/frame.ts';
import {Camera} from '../src/camera.ts';
import {Day} from '../src/world/day.ts';
import {Walker} from '../src/world/walker.ts';
import {ABOVE_CLOUD, CLOUD_VIEW, LANDING_HEIGHT, descent, placeCamera} from '../src/world/flight.ts';
import {weatherTrack} from '../src/fog-controls.ts';

async function start() {
    const gpu = {device, timed:false, errors:[]};
    const renderer = new Renderer(gpu, 'bgra8unorm');
    const fog = renderer.fog;
    fog.quality = profile;
    const scene = await buildGround(gpu, roomOf(1));
    await renderer.setScene(scene);
    const camera = new Camera(), walker = new Walker();
    camera.round = renderer.round = true;
    renderer.watch = false;
    const place = [0.2,0.6,-0.8];
    const up = place.map(x=>x/Math.hypot(...place));
    // MOTE's standard landing site, surveyed using feet.wgsl. On arrival
    // the live walker takes over from the camera route.
    const ground = LANDING_HEIGHT;
    const day = new Day(place,16.27);
    fog.orient(place);
    const track = weatherTrack(fog,h=>day.set(h));
    // An old asynchronous foot probe must never move the new camera after a cut.
    let feet = new WeakSet();
    let arrival = null;
    renderer.onFeet = (from,heights,probes,cell) => {
        if (!feet.has(from)) return;
        if (arrival) {
            // The first coarse parents can put the landing site 193 m inside
            // rock. Wait for a resolved centre ray before using either the
            // penetration or the altitude to drive the camera. Never depend
            // on distant pages, or defer contact after leaving the spawn.
            const {eye,height} = arrival;
            const moved = Math.hypot(...eye.map((x,k)=>x-from.at[k]));
            const resolved = cell>0 && cell<=Math.max(0.25,0.01*height);
            if (!resolved && moved<height && !scene.streaming.unavailable) return;
            arrival = null;
        }
        walker.hear(from,heights,probes);
    };
    camera.guide = (_,wish) => walker.guide(camera,wish);
    camera.halt = () => walker.halt(camera);
    let flight = -1;
    const normalFov=camera.fov;
    const distant=[36000000,384400000,1000000000];
    let range=-1;
    const views = { orbit:[11600000,-Math.PI/2], deck:[ABOVE_CLOUD,-0.42], cloud:[CLOUD_VIEW,-0.02,0.16,1],
                    mist:[145,-0.035], ground:[1.7,-0.08], join:descent(.288) };
    function pose(h,pitch,turn=.16,offset=0) {
        placeCamera(camera,up,RADIUS+ground,h,pitch,turn,offset);
        renderer.deep = Math.max(h,.5);
    }
    function jump(name) {
        flight = name === 'flight' ? 0 : -1;
        range=name==='distant'?(range+1)%distant.length:-1;
        const h=distant[range];
        camera.fov=range<0?normalFov:0.92*14371000/(h+RADIUS);
        pose(...(range>=0?[h,-Math.PI/2]:flight>=0?descent(0):views[name]));
        // Match the north-up Earth map when viewing the whole globe.
        if (name === 'orbit' || range>=0) camera.heading = [...fog.north];
        walker.forget();
        feet = new WeakSet();
        arrival = ['ground','mist','deck','cloud'].includes(name)
            ? {eye:[...camera.eye],height:views[name][0]} : null;
        camera.speed = name === 'ground' ? 3 : 40;
        camera.pace = 1;
        renderer.soon = renderer.feet = null;
        renderer.speed = [0,0,0];
    }
    function reset(){
        track.stop();
        fog.section=false;
        Object.assign(fog,{enabled:true,plume:0,showPuffs:false,density:.86,cloud:1,convection:.72,shafts:1,coverage:.44,
            depth:168,thickness:1180,wind:12,bearing:0,scatter:1,paused:false,temporal:true,lift:0,smokeG:.35,cloudDetail:1});
        fog.setBase(620);
        fog.resetMotion();
        day.set(16.27);
        jump('deck');
    }
    reset();
    if (verifyOnly) {
        await verify(gpu,renderer,camera,up,ground,pose);
        await verifyTerrain(gpu,renderer,scene,camera,pose);
        globalThis.started='ok';
        return;
    }
    const controls = ['KeyW','KeyA','KeyS','KeyD','Space','KeyC','ShiftLeft'];
    const ranges = {
        coverage:[0,1,.05], base:[-600,3200,100], thickness:[100,3200,100], density:[0,3,.1], depth:[10,550,10],
        cloud:[0,3,.1], plume:[0,3,.1], wind:[-40,40,2], bearing:[-180,180,15], scatter:[0,1.5,.1],
        shafts:[0,1,.1], convection:[0,1,.1], time:[0,24,.25], smokeG:[-.9,.9,.05], cloudDetail:[0,1,.25],
    };
    const clamp=(x,a,b)=>Math.min(b,Math.max(a,x));
    globalThis.frame = (slot,w,h,dt,action,held,dx,dy,wheel) => {
        retired(slot);
        renderer.resize(w,h);
        camera.held.clear();
        controls.forEach((k,i)=>{if(held & (1<<i)) camera.held.add(k);});
        if(action==='flight' && flight>=0) { flight=-1; walker.forget(); }
        else if(action==='flight' || action==='distant' || Object.hasOwn(views,action)) jump(action);
        if(action.startsWith('preset-')) track.apply(action.slice(7));
        if(action==='reset') reset();
        if(action==='cycle') track.toggle();
        if(action==='freeze') fog.paused=!fog.paused;
        if(action==='lower') { track.stop(); fog.enabled=true; fog.descend(); }
        if(action==='weather') fog.enabled=!fog.enabled;
        if(action==='history') fog.temporal=!fog.temporal;
        if(action==='section') fog.section=!fog.section;
        if(action==='puffs') {
            fog.showPuffs=!fog.showPuffs;
            if(fog.showPuffs && (!fog.plume || !fog.enabled)) action='smoke';
        }
        if(action==='smoke' || action==='preset-plume') {
            if(flight>=0 || Math.hypot(...camera.eye)-RADIUS-ground>8) jump('ground');
            fog.ignite(camera.view());
        }
        const key=action.slice(1);
        if(Object.hasOwn(ranges,key)){
            const [lo,hi,step]=ranges[key];
            track.stop();
            const next=clamp((key==='time'?day.hours:fog[key])+(action[0]==='+'?step:-step),lo,hi);
            if(key==='time') day.set(next);
            else if(key==='base') fog.setBase(next);
            else fog[key]=next;
        }
        if(held||dx||dy) { if(flight>=0) walker.forget(); flight=-1; }
        if(flight>=0){
            flight=Math.min(1,flight+dt/24);
            pose(...descent(flight));
            renderer.moving=true;
            if(flight===1){ flight=-1; walker.forget(); camera.speed=3; }
        } else {
            if(dx||dy) {
                camera.turn(dx*.003);
                camera.pitch=clamp(camera.pitch-dy*.003,-Math.PI/2,Math.PI/2);
            }
            camera.speed=clamp(camera.speed*Math.exp(-wheel*.0015),.2,2000);
            camera.step(dt);
            walker.step(camera,renderer,dt);
            if(renderer.feet) feet.add(renderer.feet);
        }
        renderer.look.sun=day.sun;
        track.animate(dt);
        fog.step(dt);
        renderer.frame(camera.view(),{swapchain:true});
        const altitude=Math.hypot(...camera.eye)-RADIUS;
        const height=altitude>10000 ? (altitude/1000).toFixed(1)+' km' : altitude.toFixed(1)+' m';
        const pages = scene.streaming;
        const progress = pages.pending ? '   |   DEM '+(pages.wanted-pages.pending)+'/'+pages.wanted : '';
        const terrain = pages.unavailable ? '   |   DEM fallback' : progress;
        return height+terrain+(flight>=0?'   |   '+Math.round(flight*100)+'%':'')+(fog.paused?'   |   PAUSED':'')+
            (fog.section && fog.enabled?'   |   F6   '+(fog.localWeather?'12 km / 12 m':'VT  globe / 262 km'):'')+(fog.enabled?'':'   |   CLEAR')+(track.active()?'   |   CYCLE':'')+';'+
            Object.keys(ranges).map(k=>(k==='time'?day.hours:fog[k]).toFixed(2)).join(';');
    };
    globalThis.started='ok';
}
start().catch(e=>{globalThis.started=String(e)+'\n'+e.stack;});
