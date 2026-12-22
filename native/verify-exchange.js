// Check the actual frozen mixture twice. Reintegrate the six discrete
// directions in double precision, then price angular and order truncation
// with continuous isotropic paths through the same piecewise constant box.
import {bind,computeProgram} from '../src/gpu/programs.ts';
import {runProbe} from './verify-optics.js';

const carbon=0.455;
function ordinates(field) {
    const {n,step,density,albedo,beam,sky,ground}=field;
    const cells=n**3;
    let previous=new Float64Array(cells);
    const orders=[];
    let two;
    for(let bounce=0;bounce<40;bounce++) {
        const next=new Float64Array(cells);
        for(let axis=0;axis<3;axis++) {
            const stride=n**axis;
            for(let v=0;v<n;v++) for(let u=0;u<n;u++) {
                const first=u*n**((axis+1)%3)+v*n**((axis+2)%3);
                let up=axis===1 ? ground : (ground+sky)/2;
                let down=axis===1 ? sky : (ground+sky)/2;
                for(let k=0;k<n;k++) {
                    const i=first+k*stride, j=first+(n-1-k)*stride;
                    const s=albedo[i]*(beam[i]+previous[i]);
                    const r=albedo[j]*(beam[j]+previous[j]);
                    const a=Math.exp(-0.5*step*density[i]);
                    const b=Math.exp(-0.5*step*density[j]);
                    next[i]+=(s+(up-s)*a)/6;
                    next[j]+=(r+(down-r)*b)/6;
                    up=s+(up-s)*a*a;
                    down=r+(down-r)*b*b;
                }
            }
        }
        orders.push(next[field.at]);
        if (bounce===1) two=next;
        let residual=0;
        for(let i=0;i<cells;i++) residual=Math.max(residual,Math.abs(next[i]-previous[i]));
        if(bounce>=2 && residual<1e-8) return {two,orders,residual};
        previous=next;
    }
    throw Error('Angular reference did not converge');
}

// Sample optical free flights in the majorant. The direct beam is
// estimated at every real scattering event. Neither the direction set
// nor any attenuation or source term from the GPU sweeps is reused.
function trace(field,seed,paths) {
    const {n,step,density,water,beam,sky,ground,peak,at}=field;
    const random=()=>{
        seed^=seed<<13;
        seed^=seed>>>17;
        seed^=seed<<5;
        return ((seed>>>0)+0.5)/4294967296;
    };
    let sum=0,squares=0,switched=0;
    for(let p=0;p<paths;p++) {
        let x=at%n+0.5, y=Math.floor(at/n)%n+0.5, z=Math.floor(at/(n*n))+0.5;
        let value=0,last=-1,mixed=false;
        flight: for(;;) {
            const dy=2*random()-1, phi=2*Math.PI*random();
            const r=Math.sqrt(1-dy*dy);
            const dx=r*Math.cos(phi), dz=r*Math.sin(phi);
            for(;;) {
                const ds=-Math.log(random())/(peak*step);
                x+=dx*ds;
                y+=dy*ds;
                z+=dz*ds;
                if(x<0 || y<0 || z<0 || x>=n || y>=n || z>=n) {
                    value+=dy>0 ? sky : ground;
                    break flight;
                }
                const i=Math.floor(x)+n*(Math.floor(y)+n*Math.floor(z));
                const tau=random()*peak;
                if(tau>=density[i]) continue;
                const soot=Number(tau>=water[i]);
                if(soot && random()>carbon) break flight;
                value+=beam[i];
                mixed ||= last>=0 && last!==soot;
                last=soot;
                break;
            }
        }
        switched+=Number(mixed);
        sum+=value;
        squares+=value*value;
    }
    const mean=sum/paths;
    const se=Math.sqrt(Math.max(0,squares/paths-mean*mean)/(paths-1));
    return {mean,se,ci95:[mean-1.96*se,mean+1.96*se],switched};
}

export async function verifyExchange(gpu,renderer,output,read,assert,console) {
    const {n,view,material}=renderer.fog.passes.incident;
    const probe=await computeProgram(gpu,'weather-exchange-test');
    const linear=gpu.device.createSampler({magFilter:'linear',minFilter:'linear'});
    const [through,,whole]=renderer.air.looks;
    const group=bind(gpu,probe,renderer.uniform,through,null,whole,linear,material,view,output);
    const m=n**3;
    const data=await runProbe(gpu.device,probe,group,output,read,16*(m+1),m/64);
    const [sun,sky,mu,size]=data;
    const ground=(sky+sun*Math.max(mu,0)/Math.PI)*0.137;
    const array=()=>new Float64Array(m);
    const density=array(),water=array(),beam=array(),albedo=array();
    let at=0,peak=0;
    for(let i=0;i<m;i++) {
        const j=4*(i+1);
        water[i]=data[j];
        density[i]=water[i]+data[j+1];
        if(density[i]>peak) { at=i; peak=density[i]; }
        albedo[i]=(water[i]+carbon*data[j+1])/Math.max(1e-10,density[i]);
        beam[i]=sun*data[j+2]/(4*Math.PI);
    }
    const field={n,step:size/n,density,water,beam,albedo,sky,ground,peak,at};
    const {two:check,orders,residual}=ordinates(field);
    let max=0,mae=0;
    for(let i=0;i<m;i++) {
        const error=Math.abs(data[4*i+7]-check[i]);
        max=Math.max(max,error);
        mae+=error/m;
    }
    assert.ok(peak>0 && water[at]>0 && density[at]>water[at],'No mixed test cell');
    const paths=18000;
    const runs=[1583,7741,8423].map(seed=>trace(field,seed,paths));
    const reference=runs.reduce((s,x)=>s+x.mean,0)/runs.length;
    const actual=data[4*at+7];
    const limit=orders[orders.length-1];
    console.log('Incident field',{n,at,peak,max,mae,actual,reference,error:actual-reference,paths,runs});
    console.log('Angular orders',{first:orders.slice(0,4),rounds:orders.length,limit,residual,
        orderBias:check[at]-limit,remaining:limit-reference});
    assert.ok(max<0.002 && mae<0.0003,'Angular sweeps disagree with frozen mixture');
    assert.ok(runs.every(x=>Number.isFinite(x.mean) && x.switched>0),'No mixed scattering paths');
}
