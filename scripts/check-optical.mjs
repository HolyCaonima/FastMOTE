// Deterministic CPU checks. Compare to separate polynomial expansions,
// numerical quadrature and adversarial chords, without using GPU timings.
import assert from 'node:assert/strict';
import { absorbed, altitude, chordTree, compose, homogeneous, kernelTau, moment, opticalSegment,
    q1, q1Tau, restrict, shellBounds, traverse } from './optical-integrals.mjs';

let seed = 0x541097;
function random() {
    seed = (Math.imul(1664525,seed) + 1013904223) >>> 0;
    return seed / 2**32;
}
const point = () => [random(),random(),random()];
const close = (x,y,e=1e-12) => assert.ok(Math.abs(x-y)<=e, `${x} vs ${y} at ${e}`);
function simpson(f,a,b,n) {
    const h=(b-a)/n;
    let s=f(a)+f(b);
    for(let i=1;i<n;i++) s += (i%2 ? 4 : 2)*f(a+i*h);
    return s*h/3;
}
function expanded(corners,a,b) {
    let sum=0;
    for (let i=0;i<8;i++) {
        let p=[corners[i]];
        for(let k=0;k<3;k++) {
            const hi=i&(1<<k);
            const x=hi?a[k]:1-a[k], d=hi?b[k]-a[k]:a[k]-b[k];
            const next=Array(p.length+1).fill(0);
            for(let j=0;j<p.length;j++) {
                next[j]+=x*p[j];
                next[j+1]+=d*p[j];
            }
            p=next;
        }
        sum+=p.reduce((u,v,j)=>u+v/(j+1),0);
    }
    return sum;
}
let qError=0,inheritError=0;
for(let i=0;i<4096;i++) {
    const a=point(), b=point(), c=Array.from({length:8},random);
    const L=Math.hypot(...a.map((x,k)=>b[k]-x));
    const tau=q1Tau(c,a,b,L);
    qError=Math.max(qError,Math.abs(tau-L*expanded(c,a,b)));
    const child=i%8, d=restrict(c,child);
    const lift=p=>p.map((x,j)=>(x+((child>>j)&1))/2);
    inheritError=Math.max(inheritError,Math.abs(q1Tau(d,a,b,L/2)-q1Tau(c,lift(a),lift(b),L/2)));
    close(q1(d,a),q1(c,lift(a)));
}
assert.ok(qError<1e-13 && inheritError<1e-13);
// A signed residual can reduce extinction without making the child negative.
const parent=Array(8).fill(2);
const updated=restrict(parent,0).map((x,i)=>x+(i===7?-1.5:0));
close(q1(updated,[1,1,1]),0.5);
close(q1Tau(restrict(parent,6),[0,0,0],[1,0,0],0.5),1);
console.log('Q1', {chords:4096,qError,inheritError});

for(const U of [0,1e-10,1e-5,0.15,0.49999,0.5,1,4,16,64]) {
    for(let k=0;k<=2;k++) {
        const truth=simpson(z=>U*Math.exp(-U*z)*z**k,0,1,65536);
        close(moment(U,k),truth,2e-12*Math.min(U,1));
    }
}
const early=compose(opticalSegment(1,1),opticalSegment(1,0));
const late=compose(opticalSegment(1,0),opticalSegment(1,1));
close(early.T,late.T);
close(early.C-late.C,absorbed(1)**2);
const together=opticalSegment(2,0.5);
assert.ok(Math.abs(early.C-together.C)>0.19);
console.log('Order', {early,late,together});

// One emitting vacuum, one optically thin interval and one overlap. A
// parent-only gap in either half must still carry the parent response.
const emission={sigma:0,q:0.8}, water={sigma:1,q:1}, soot={sigma:1,q:0};
close(homogeneous(3,[emission]).C,2.4);
close(homogeneous(3,[emission]).T,1);
close(homogeneous(3,[emission,{sigma:1e-14,q:0}]).C,2.4);
close(homogeneous(1,[water,soot]).C,together.C);
close(homogeneous(1,[soot,water]).C,together.C);
const inherited=homogeneous(0.5,[water]);
const cleared=homogeneous(0.5,[]);
const unchanged=compose(inherited,inherited);
close(unchanged.C,absorbed(1));
close(unchanged.T,Math.exp(-1));
assert.ok(compose(cleared,inherited).T-unchanged.T>0.2);
const mixture=[emission,water,soot];
const mixed=homogeneous(1,mixture);
close(mixed.C,simpson(x=>1.8*Math.exp(-2*x),0,1,1024));
const A=homogeneous(0.2,mixture), B=homogeneous(0.3,[soot]), D=homogeneous(0.5,[emission]);
const left=compose(compose(A,B),D), right=compose(A,compose(B,D));
close(left.C,right.C);
close(left.T,right.T);
console.log('PASS emission, overlap, inherited gaps and ordered composition');

// A 1 cm diameter feature centred between 5 cm sample centres.
const narrow=kernelTau([-100,0,0],[200,0,0],0,1,150);
close(narrow,0.8);
const at=t=>150*Math.max(0,1-((t-0.5)*200)**2)**2;
close(narrow,simpson(at,0,1,200000),1e-10);
close(Array.from({length:20},(_,i)=>at((i+0.5)/20)).reduce((a,b)=>a+b)/20,0);
close(kernelTau([-100,1,0],[200,0,0],0,1,150),0);
close(kernelTau([-100,0,0],[200,0,0],0.5,1,150),0.4);
for (const y of [0,0.2,0.91,0.999]) {
    const v=kernelTau([-1.2,y,0],[1.3,0,0],0.5,1.37,2.4);
    close(v,simpson(t=>2.4*Math.max(0,1-(-1.2+1.3*t)**2-y*y)**2,0.5,1.37,65536),1e-11);
}
console.log('Filament', {tau:narrow,T:Math.exp(-narrow),midpointT:1});

const R=6371000;
for(const [name,h0,mu,H,rate,end] of [
    ['vertical',0,1,8000,13.558e-6,100000],
    ['tangent',0,0,8000,13.558e-6,800000],
    ['haze',50,0,1200,4.43556e-6,300000],
    ['limb',30000,-0.09,8000,13.558e-6,1200000],
]) {
    const f=t=>rate*Math.exp(-(Math.hypot((R+h0)*Math.sqrt(1-mu*mu), (R+h0)*mu+t)-R)/H);
    const truth=simpson(f,0,end,65536);
    if(mu===1) close(truth,rate*H*absorbed(end/H),1e-12);
    close(altitude(R,h0,mu,0),h0,1e-9);
    const budget=0.001;
    const range=shellBounds(R,h0,mu,H,rate,0,end,budget);
    assert.ok(truth>=range.lo-2e-12 && truth<=range.hi+2e-12 && range.hi-range.lo<=budget+2e-12);
    const errT=Math.exp(-range.lo)-Math.exp(-range.hi);
    console.log(name,{...range,truth,errT});
}

// Direct quadrature of each fine cell, without using the moment recurrence.
function reference(cells) {
    let C=0, U=0;
    for(const {tau,left,right} of cells) {
        C+=simpson(t=>tau*Math.exp(-U-t*tau)*(left+(right-left)*t),0,1,32);
        U+=tau;
    }
    return {C,T:Math.exp(-U)};
}
function check(cells,eps) {
    const truth=reference(cells);
    const root=chordTree(cells);
    const result=traverse(root,eps), shadow=traverse(root,eps,true);
    const actual=Math.abs(result.C-truth.C);
    close(result.T,truth.T,1e-11);
    close(shadow.T,truth.T,1e-11);
    assert.equal(shadow.visits,1);
    assert.ok(actual<=result.error+1e-10 && result.error<=eps+1e-10);
    return {visits:result.visits,accepted:result.accepted,actual,bound:result.error};
}
const N=4096;
const tau=i=>(1+0.94*Math.sin(i*0.073))/N;
const make=source=>Array.from({length:N},(_,i)=>({
    tau:tau(i),left:source(i/N,i),right:source((i+1)/N,i),
}));
for(const [name,source] of [
    ['flat',()=>0.7], ['shadow edge',(_,i)=>+(i<1373)],
    ['ramp',x=>x], ['smooth',x=>0.5+0.4*Math.cos(5*x)],
    ['alternating',(_,i)=>i&1]
]) {
    const result=check(make(source),1e-3);
    if(name==='flat') assert.equal(result.accepted,1);
    if(name==='alternating') assert.equal(result.accepted,N);
    console.log(name,result);
}
// Two chords with the same total depth, identical linear source and opposite
// distributions of extinction. Omitting the prefix term predicts zero error.
for (const front of [false,true]) {
    const cells=make(x=>x).map((cell,i)=>({...cell,tau:((i<N/2)===front ? 1.9 : 0.1)/N}));
    const truth=reference(cells), root=chordTree(cells);
    const coarse=traverse(root,1,true);
    close(coarse.T,truth.T);
    const wrong=Math.abs(opticalSegment(root.U,0,1).C-truth.C);
    assert.ok(wrong>0.09 && root.eta<1e-12);
    console.log('Prefix counterexample',{front,wrong,...check(cells,1e-3)});
}
for(let i=0;i<128;i++) {
    const cells=Array.from({length:128},()=>({tau:random()*0.02,left:random(),right:random()}));
    check(cells,random());
}
console.log('PASS optical segment checks including 128 random chord hierarchies');
