import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/portals.mjs';
import {installPortals} from '../web/portagents.mjs';

const {near,report,vec}=suite('portal frames and crossings'),A=original.KIT.world.portals,B={};
let installed=false;
installPortals({ink(name){assert.equal(name,'portagents_portals');return I;},
  load(name){assert(installed);return name.split('.').reduce((value,key)=>value[key],original);},
  provide(name,fn,{partial}){
    const key=name.split('.').pop();assert.equal(name,'KIT.world.portals.'+key);assert(!partial&&!B[key]);B[key]=fn;
  }});
installed=true;
function compare(x,y,name){near(x,y,name,0);assert.deepEqual(y,x);}
function failure(fn){try{fn();}catch(e){return [e.name,e.message];}assert.fail('expected rejection');}
const origin=[0,0,0],from={origin},to={origin:[2,3,4],normal:[1,-2,3],up:[4,1,7]};
const aperture={from,to,halfWidth:2,halfHeight:1};
for(let i=0;i<32;i++){
  const basis={origin:vec(),normal:vec(),up:vec()};
  const anchor=B.anchor(basis);compare(A.anchor(basis),anchor,'basis');
  assert(Object.isFrozen(anchor)&&Object.isFrozen(anchor.normal));
  assert.notEqual(anchor.origin,basis.origin);
}
const masks=[undefined,...[1,2,3,4].map(channels=>({width:4,height:2,channels,
  data:Uint8Array.from({length:8*channels},(_,i)=>[255,0,128,127,0,255,255,255][Math.floor(i/channels)])}))];
for(const shape of ['rect','ellipse'])for(const mask of masks){
  const settings={...aperture,shape,mask},a=A.doorway(settings),b=B.doorway(settings);
  assert(Object.isFrozen(b));
  for(const key of ['from','to','mask','shape','halfWidth','halfHeight'])compare(a[key],b[key],key);
  for(const p of [origin,[1,2,3],vec(),[-2,1,0]]){
    compare(a.point(p),b.point(p),'point');compare(a.direction(p),b.direction(p),'direction');
  }
  const camera={eye:[1,2,3],target:origin,up:[0,1,0],right:[1,0,0],back:[0,0,1],extra:{zoom:3}};
  compare(a.camera(camera),b.camera(camera),'camera');assert.equal(b.camera(null),null);
  assert(!Object.isFrozen(camera.extra));assert(Object.isFrozen(b.camera(camera).extra));
  for(const radius of [0,.01,.25,.5,1])for(const x of [-2,-1.25,-1,0,.5,1,1.5,2])
    for(const y of [-1,-.5,0,.25,.75,1]){
      const args=[[x,y,1],[x,y,-3],{radius}];
      compare(a.hit(...args),b.hit(...args),'crossing');
    }
  for(const args of [[origin,[0,0,-1]],[[0,0,-1],[0,0,1]],[[1,1,1],origin],[vec(),vec()]])
    compare(a.hit(...args),b.hit(...args),'directionality');
}
for(const call of [p=>p.anchor(),p=>p.anchor({origin,normal:origin}),p=>p.anchor({origin,up:[0,0,1]}),
  p=>p.anchor({origin:[NaN,0,0]}),p=>p.doorway(),p=>p.doorway({...aperture,shape:'arch'}),
  p=>p.doorway({...aperture,mask:{}}),p=>p.doorway({...aperture,mask:masks[1],maskThreshold:0}),
  p=>p.doorway(aperture).point(null),p=>p.doorway(aperture).hit(origin,origin,{radius:-1})])
  compare(failure(()=>call(A)),failure(()=>call(B)),'errors');
report();
