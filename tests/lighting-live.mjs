import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/lighting/live.mjs';
import {functions as P} from '../build/lighting/proxies.mjs';
import {installLive} from '../web/lighting-live.mjs';
const {near,vec,report}=suite('Live lamps, rig shadows, ramp packing and scheduled repaints');
const A=original.KIT.light,B={};
installLive({ink:key=>key==='lighting_live'?I:P,load:p=>p.split('.').reduce((v,k)=>v[k],original),
  provide:(p,f)=>B[p.split('.').pop()]=f});
const rays=Array.from({length:140},()=>vec(3,2));
function run(api,keep,withProxies){
  const N=18,D=new Float32Array(16*N);
  const rig={bid:Uint16Array.from({length:N},(_,i)=>i%3),M:new Float32Array(36),
    has:n=>['a','b'].includes(n),part:n=>n==='a'?1:2};
  for(let i=0;i<3;i++)rig.M.set([1,0,0,0,1,0,0,0,1,.03*i,.06*i,.12*i],12*i);
  const calls=[],pal=[0,0x885533,0xffbb22,0xffffff],W={count:N,data:D,pal,look:{shadowArt:{ramp:[.1,.5,1]}}};
  const st={W,rig,N,D,repaint:i=>calls.push(i)};
  const ramps=[[0,1,2,3],[3,2,1]],S={shSteps:0};
  let i=0;
  const cap=api.capture({count:()=>i},S);
  for(;i<N;i++){
    S.tap(ramps[i%2],i/20,0,1,0,i%7===0);
    D.set([i*.1-.9,.1*i-.9,.2,1,0,0,0,0x335588],16*i);
  }
  st.base=D.slice();
  const lamp={p:[0,.8,0],r:2,s:.75,ramp:[3,1,2]};
  const hits=api.shadow(st,cap,lamp,(x,y,z)=>Math.abs(y-.3)-.08);
  const lights=[lamp,{p:[.2,.9,.2],r:.7,s:.6}];
  const shadows=withProxies?{bake:'unshadowed',casters:[
    {type:'box',part:'b',receivers:['a'],halfSize:[.4,.5,.7],center:[.1,.5,.2]},
    {type:'capsule',part:'a',receivers:['a','b'],a:[.2,0,0],b:[1,.5,0],radius:.35,feather:.2}]}:false;
  const sun={parts:['a','b'],dir:[0,1,0],amb:.1,sky:.23,k:.4,lights:[lights[1]],shade:x=>.9+x*.05,keep,shadows};
  const packed=api.pack(st,cap,{sun});
  const vis=[];
  if(withProxies){
    for(const angle of [0,.4,1,2,3]){
      rig.M.set(original.KIT.M.rot([0,0,1],angle),24);
      const frame=api.proxyFrame(packed);
      vis.push(frame.uniforms.slice());
      for(const p of rays)vis.push(api.proxyVisibility(frame,3,p,[0,1,0],[0,1,.1]));
    }
    assert.throws(()=>api.proxyFrame(packed,[]),RangeError);
  }
  const sys=api.system(st,cap,lights,{sun}),flicker=api.flicker(sys,lamp,{depth:.4,rate:6});
  const snapshots=[];
  for(let j=0;j<10;j++){
    flicker.update(.04,.04*j);
    lamp.off=j===5;
    if(j===3)sys.flash(.3,.06);
    if(j===6)sys.touch();
    sys.update(.04);
    const colors=[];
    for(let i=0;i<N;i++){
      const c=[0,0,0];
      sys.paint(i,c);
      colors.push([c,api.step(packed,i,D.subarray(i*16,i*16+3),[0,1,0],lights)]);
    }
    snapshots.push([lamp.s,colors,calls.splice(0)]);
  }
  return {packed:{...packed,sun:null},hits,vis,snapshots};
}
for(const keep of [.05,Infinity])for(const shadows of [true,false])near(run(A,keep,shadows),run(B,keep,shadows));
report();
