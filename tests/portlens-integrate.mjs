import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portlens/integrate.mjs';
import {installIntegration} from '../web/portlens.mjs';
const {near,report}=suite('Participating media integration');
let integrate;
installIntegration({ink:name=>{assert.equal(name,'portlens_integrate');return I;},
  provide(path,fn,{partial}){
    assert.equal(path,'VolumeLight.integrate');assert(partial);integrate=fn;
  }},original.VolumeLight.addLocal);
const base={type:'fog',density:.5,rgb:[.3,.4,.5],step:.2,anisotropy:.3};
const field={...base,type:'field',lit:true,field:{sample:(x,y,z,t)=>.5+.25*Math.sin(x+t)},
  emissiveRgb:[.6,.2,.2],emissiveGain:.3,ramp:[[1,0,0],[0,1,0]]};
const make=v=>[[0,v,1],[2,v,-1]];
const media={ambient:.25,sun:{intensity:.8,direction:[1,0,0],distance:5,rgb:[.5,.3,.2]},
  point:{at:[0,1,1],radius:4,intensity:2,rgb:[1,.4,.2]}};
function compare(segments,opts){
  function run(fn){
    const counters={marchSteps:0,analyticSegments:0,densitySamples:0,skipTests:0,skippedSteps:0};
    const scatteringStats={lightingSamples:0,marchSteps:0,fieldSamples:0};
    const result=new Float64Array(4);
    assert.equal(fn(segments,[0,0,0],[1,0,0],2,result,{...opts,counters,scatteringStats}),result);
    return {result,counters,scatteringStats};
  }
  near(run(original.VolumeLight.integrate),run(integrate),'integrate',0);
}
compare([],{});
for(const extinctionOnly of [true,false]){
  compare(make(base),{extinctionOnly});
  const a={...base,density:.125},b={...base,density:.9,rgb:[.8,.1,.3]},c={...base,density:0};
  compare([[0,a,1],[0,b,1],[.2,a,1],[.4,a,-1],[.5,a,1],[1,c,1],[1,a,-1],[1.5,b,-1],[2,c,-1]],
    {extinctionOnly,fogScale:1.23});
  compare([[0,b,1],[.25,b,-1],[.5,a,1],[1,a,-1],[1.7,b,1],[2,b,-1]],{extinctionOnly});
  compare(make(base),{extinctionOnly,cloudShadow:x=>x*.4,exposure:{fogDistance:(o,d,a,b)=>(b-a)*.6}});
  compare(make(field),{media,extinctionOnly,scatteringStride:3,scatteringSeed:329857});
  compare(make({...field,bands:{sample:v=>v>.6?{at:.3,rgb:[0,1,0]}:null},
    field:{...field.field,skip:x=>x<.5?.6:0}}),{media,extinctionOnly,cloudShadow:x=>x*.45});
  compare([[0,base,1],[.2,field,1],[1,base,-1],[2,field,-1]],{extinctionOnly,media,
    flash:{step:.1,light:x=>[x,.5,.5]},exposure:{fog:()=>.5,light:()=>.7},
    cutouts:{fog:{ray:()=>({distance:(a,b)=>(b-a)*.8})}}});
  compare(make({...base,lit:true,densityField:{step:.1,sample:x=>x*.4},depthBand:{step:.2,sample:()=>.5},
    paletteField:{source:'depth',apply:(x,c)=>c.map(v=>v*x)}}),{media,extinctionOnly,depthOffset:.2,axial:.7});
}
const out=[];
assert.equal(integrate(make(base),[0,0,0],[1,0,0],2,out),out);
near(original.VolumeLight.integrate(make(base),[0,0,0],[1,0,0],2,[]),out,'default options',0);
report();
