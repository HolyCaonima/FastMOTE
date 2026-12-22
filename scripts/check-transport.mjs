// Off-line monochromatic slab with two overlapping isotropic scatterers.
// Compare independent null-collision paths with deterministic angular sweeps.
// z is in metres. The lower boundary is dark soil, the other a white sky.
import assert from 'node:assert/strict';

function fog(z) { return 0.55 + 0.5*z; }
function smoke(z) { return 3.5*Math.max(0,1-((z-0.4)/0.31)**2)**2; }
const sky = 1, soil = 0.12;
const near = 0.06, direction = 0.43;

function trace(seed, paths, a, b) {
    // Analogue random walk, absorption by roulette. There is no spatial
    // discretisation, fixed path length, order cutoff or source cache.
    const random = () => {
        seed ^= seed<<13;
        seed ^= seed>>>17;
        seed ^= seed<<5;
        return ((seed>>>0)+0.5)/4294967296;
    };
    const majorant = 4.55;
    let mean=0, square=0, crossed=0, direct=0, single=0, events=0;
    for(let i=0;i<paths;i++) {
        let z=near, mu=direction, last=-1, mixed=false, value=0, order=0;
        for(;;) {
            z-=mu*Math.log(random())/majorant;
            if(z<0 || z>1) { value=z>1 ? sky : soil; break; }
            const u=random()*majorant;
            const f=fog(z);
            if(u>=f+smoke(z)) continue;
            const material=Number(u>=f);
            if(random()>=(material ? b : a)) break;
            mixed ||= last>=0 && last!==material;
            last=material;
            order++;
            mu=2*random()-1;
        }
        if(mixed) crossed+=value;
        if(order===0) direct+=value;
        if(order===1) single+=value;
        events+=order;
        square+=value*value;
        mean+=value;
    }
    mean/=paths;
    const se=Math.sqrt(Math.max(0,square/paths-mean**2)/(paths-1));
    return {mean,se,ci95:[mean-1.96*se,mean+1.96*se],crossed:crossed/paths,
        direct:direct/paths,single:single/paths,events:events/paths};
}

function solve(cells, angles, a, b, lower=soil) {
    const step=1/cells;
    const field=new Float64Array(cells), next=new Float64Array(cells);
    const omega=new Float64Array(cells), tau=new Float64Array(cells);
    for(let i=0;i<cells;i++) {
        const z=(i+0.5)*step;
        const f=fog(z), s=smoke(z);
        tau[i]=step*(f+s);
        omega[i]=(f*a+s*b)/(f+s);
    }
    const half=new Float64Array(cells*angles);
    for(let j=0;j<angles;j++) {
        const mu=(j+0.5)/angles;
        for(let i=0;i<cells;i++) half[i+j*cells]=Math.exp(-tau[i]/(2*mu));
    }
    let residual=Infinity, rounds=0;
    for(; rounds<300 && residual>1e-11; rounds++) {
        next.fill(0);
        for(let j=0;j<angles;j++) {
            let down=sky, up=lower;
            for(let k=0;k<cells;k++) {
                const i=cells-1-k;
                const u=half[k+j*cells], v=half[i+j*cells];
                const l=field[k]+u*(up-field[k]);
                const r=field[i]+v*(down-field[i]);
                next[k]+=l;
                next[i]+=r;
                up=field[k]+u*(l-field[k]);
                down=field[i]+v*(r-field[i]);
            }
        }
        residual=0;
        for(let k=0;k<cells;k++) {
            const source=next[k]*omega[k]/(2*angles);
            residual=Math.max(residual,Math.abs(field[k]-source));
            field[k]=source;
        }
    }
    assert.ok(residual<1e-10);
    let L=sky, depth=0;
    for(let i=cells-1;i>=Math.floor(near*cells);i--) {
        const d=tau[i]*Math.min(1,i+1-near*cells)/direction;
        L=field[i]+Math.exp(-d)*(L-field[i]);
        depth+=d;
    }
    return {L,T:Math.exp(-depth),residual,rounds};
}

for(const [a,b] of [[0,0],[0.92,0.46],[1,1]]) {
    const coarse=solve(256,64,a,b), fine=solve(512,128,a,b);
    const delta=Math.abs(fine.L-coarse.L);
    assert.ok(delta<0.00012);
    if(a===0) assert.ok(Math.abs(fine.T-fine.L)<1e-12);
    const runs=[1729,8027,30581].map(seed=>trace(seed,150000,a,b));
    for(const sample of runs) {
        assert.ok(Math.abs(sample.mean-fine.L)<4.5*sample.se+delta);
        if(a>0) assert.ok(sample.crossed>0.01 && sample.single>0);
    }
    console.log('Isotropic slab',JSON.stringify({a,b,delta,...fine,runs}));
}

// White in all directions must remain white at unit albedo, even where
// the mixture changes. This exercises the boundary and all scattering orders.
const uniform=solve(256,64,1,1,sky);
console.log('Uniform white enclosure',uniform);
assert.ok(Math.abs(uniform.L-sky)<1e-9);
