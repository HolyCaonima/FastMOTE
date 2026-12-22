// Test the axial primitive bound on ordinary 3D chords, including nearly
// horizontal rays. Only the independent reference visits the fine cells.
import assert from 'node:assert/strict';
import { absorbed, axialEnvelope, depthBounds, opticalSegment } from './optical-integrals.mjs';

const tol = 0.001;
const background = 0.2;
const unit = [1,1,1];
function layeredGrid(N) {
    const values = [];
    for (let z=0;z<=4*N;z++) for (let y=0;y<=1;y++) for (let x=0;x<=1;x++)
        values.push((0.6+0.2*x+0.1*y)*[0,1,0,-1][z%4]);
    const env = axialEnvelope(values,[1,1,4*N],unit,2);
    // The positive half-wave has triangular area 1/(4N).
    assert.ok(Math.abs(env.variation-0.225/N)<1e-12 && env.opposite<1e-12);
    assert.ok(Math.abs(env.gradient[0]-0.05/N)<1e-12 && Math.abs(env.gradient[1]-0.025/N)<1e-12);
    return env;
}
function certificate(a,b,env) {
    const {L,naive,pre,end} = depthBounds(a,b,unit,env);
    const tErr=Math.exp(-Math.max(0,L-end))*absorbed(end);
    // q = sigma P + 0.02 r. The weighted primitive of the last term
    // has the same variation bound, multiplied by 0.02.
    const E = 0.45*tErr + 0.25*absorbed(pre) + 0.02*pre;
    const p=opticalSegment(L,0.4,0.25);
    return {L,naive,pre,end,E,estimate:p.C+p.T*background};
}

const nodes = [-0.8611363115940526,-0.3399810435848563,0.3399810435848563,0.8611363115940526];
const weights = [0.34785484513745385,0.6521451548625461,0.6521451548625461,0.34785484513745385];
function fine(a,b,N,pieces=1) {
    const [dx,dy,dz]=b.map((v,i)=>v-a[i]);
    const L=Math.hypot(dx,dy,dz);
    const z0=a[2]*N*4,z1=b[2]*N*4;
    const cuts=[0];
    if(z0!==z1) {
        const step=Math.sign(z1-z0);
        for(let i=(step>0?Math.floor(z0):Math.ceil(z0))+step; step*(z1-i)>0;i+=step)
            cuts.push((i-z0)/(z1-z0));
    }
    cuts.push(1);
    // Normalised fine-cell coordinates. The extinction residual is a
    // product of two linear functions, so its primitive is cubic.
    const wave=[0,1,0,-1];
    const w=t=>{
        const v=z0+t*(z1-z0), i=Math.floor(v);
        return wave[i&3]+(v-i)*(wave[(i+1)&3]-wave[i&3]);
    };
    const r=t=>(0.6+0.2*(a[0]+t*dx)+0.1*(a[1]+t*dy))*w(t);
    let C=0, residual=0, prefix=0;
    for(let i=1;i<cuts.length;i++) {
        const start=cuts[i-1],h=cuts[i]-start;
        const r0=r(start),rm=r(start+h/2),r1=r(start+h);
        const c2=2*(r0+r1-2*rm),c1=r1-r0-c2;
        const integral=u=>L*h*u*(r0+u*(c1/2+u*c2/3));
        // The sign of r cannot change between consecutive wave knots.
        // A horizontal ray may stay inside one fine interval for metres.
        const steps=pieces*Math.max(1,Math.ceil(16*L*h));
        for (let j=0;j<steps;j++) for(let k=0;k<4;k++) {
            const u=(j+0.5*(1+nodes[k]))/steps;
            const t=start+u*h;
            const v=r0+u*(c1+u*c2);
            const q=(1+v)*(0.4+0.25*t)+0.02*v;
            C+=L*h*0.5/steps*weights[k]*Math.exp(-(t*L+residual+integral(u)))*q;
        }
        residual+=integral(1);
        prefix=Math.max(prefix,Math.abs(residual));
    }
    return {depth:Math.abs(residual),prefix,radiance:C+Math.exp(-(L+residual))*background};
}

let seed=431;
function random() {
    seed=(Math.imul(1664525,seed)+1013904223)>>>0;
    return seed/2**32;
}
const rays=[];
for (let i=0;i<512;i++) {
    const a=[random(),random(),0],b=[random(),random(),1];
    if(i%4===1) { a[0]=0;b[0]=1;a[2]=random();b[2]=random(); }
    if(i%4===2) { a[2]=1;b[2]=0; }
    if(i%4===3) { a[1]=0;b[1]=1;a[2]=random();b[2]=a[2]; }
    rays.push([a,b]);
}
for(const N of [16,64,256,1024]) {
    const env=layeredGrid(N);
    let macro=0,shadow=0,naive=0,worst=0,acceptedError=0,drift=0;
    for(const [i,[a,b]] of rays.entries()) {
        const cert=certificate(a,b,env);
        const ref=fine(a,b,N);
        const err=Math.abs(ref.radiance-cert.estimate);
        if(i<32) drift=Math.max(drift,Math.abs(fine(a,b,N,2).radiance-ref.radiance));
        assert.ok(ref.depth<=cert.end+1e-11 && ref.prefix<=cert.pre+1e-11);
        assert.ok(err<=cert.E+1e-10);
        if(cert.E<=tol) {
            macro++;
            acceptedError=Math.max(acceptedError,err);
        }
        if(Math.exp(-Math.max(0,cert.L-cert.end))*absorbed(cert.end)<=tol) shadow++;
        if(0.25*absorbed(cert.naive)+0.02*cert.naive<=tol) naive++;
        worst=Math.max(worst,err);
    }
    console.log('3D',{N,chords:rays.length,macro,shadow,naive,worst,acceptedError,drift});
    assert.ok(drift<1e-10 && naive===0);
    if(N===1024) assert.ok(macro>=256 && macro<rays.length && shadow>=256);
}
// A false proof using the zero signed integral through the whole z range
// would incorrectly accept this horizontal ray inside a dense sheet.
const a=[0,0.5,1/256],b=[1,0.5,1/256];
const horizontal=certificate(a,b,layeredGrid(64));
assert.ok(horizontal.E>tol && Math.abs(fine(a,b,64,64).radiance-horizontal.estimate)>0.05);
console.log('PASS directional tests including the horizontal counterexample');

// Deliberately remove the transverse derivative. Both faces of the z
// primitive are zero, yet a tilted ray sees a changing wave amplitude.
const start=[0,0,0], finish=[1,0,1], env=layeredGrid(16);
const tilted=fine(start,finish,16);
const broken=depthBounds(start,finish,unit,{...env,gradient:[0,0,0]});
assert.ok(tilted.depth > broken.end+0.001);
assert.ok(tilted.depth <= depthBounds(start,finish,unit,env).end+1e-12);
console.log('Tilted chord without transverse correction',{predicted:broken.end,actual:tilted.depth});

// Vary the aspect ratio, direction, clipping faces and grid. Split the
// independent reference at every plane, then use Simpson on each cubic.
let tested=0;
for(let trial=0;trial<24;trial++) {
    const dims=unit.map(()=>2+Math.floor(5*random()));
    const extent=unit.map(()=>0.1+5*random());
    const [nx,ny,nz]=dims;
    const field=Array.from({length:(nx+1)*(ny+1)*(nz+1)},()=>2*random()-1);
    const envelopes=unit.map((_,i)=>axialEnvelope(field,dims,extent,i));
    for(let j=0;j<48;j++) {
        const p=extent.map(x=>x*random()), q=extent.map(x=>x*random());
        const axis=j%3;
        if (j%4===0) p[axis]=q[axis];
        if (j%4===1) {p[axis]=0;q[axis]=extent[axis];}
        if (j%4===2) {p[axis]=extent[axis];q[axis]=0;}
        const cuts=[0,1];
        for (let i=0;i<3;i++) for(let k=1;k<dims[i];k++) {
            const t=(extent[i]*k/dims[i]-p[i])/(q[i]-p[i]);
            if(t>0 && t<1) cuts.push(t);
        }
        cuts.sort((x,y)=>x-y);
        const at=t=>p.map((x,i)=>(x+t*(q[i]-x))*dims[i]/extent[i]);
        const length=Math.hypot(...p.map((x,i)=>q[i]-x));
        let sum=0,peak=0;
        for(let k=1;k<cuts.length;k++) {
            const left=cuts[k-1], right=cuts[k];
            const c=at((left+right)/2).map(Math.floor);
            function value(t) {
                const f=at(t).map((x,i)=>x-c[i]);
                let total=0;
                for(let z=0;z<2;z++) for(let y=0;y<2;y++) for(let x=0;x<2;x++) {
                    const index=c[0]+x+(nx+1)*(c[1]+y+(ny+1)*(c[2]+z));
                    total+=field[index]*(x?f[0]:1-f[0])*(y?f[1]:1-f[1])*(z?f[2]:1-f[2]);
                }
                return total;
            }
            const h=(right-left)/8;
            for(let s=0;s<8;s++) {
                const t=left+s*h;
                sum+=length*h*(value(t)+4*value(t+h/2)+value(t+h))/6;
                peak=Math.max(peak,Math.abs(sum));
            }
        }
        for (const env of envelopes) {
            const bound=depthBounds(p,q,extent,env);
            assert.ok(Math.abs(sum)<=bound.end+1e-11 && peak<=bound.pre+1e-11);
            tested++;
        }
    }
}
console.log('PASS irregular Q1 chords, three axes',{tested});
