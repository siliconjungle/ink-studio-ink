import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {waves} from '../web/geometry-waves.mjs';
import {fieldOutputs} from '../web/geometry-outputs.mjs';
import {fieldViews} from '../web/geometry-views.mjs';
import {functions as V} from '../build/geometry/views.mjs';
import {functions as R} from '../build/geometry/recipes.mjs';
import {contours} from '../web/geometry-contours.mjs';
import * as W from '../build/geometry/waves.mjs';
import {functions as S} from '../build/geometry/spectral.mjs';
import {functions as C} from '../build/geometry/contours.mjs';

const P=original.KIT.procedural,A=P.fields.spectral;
const services={'KIT.procedural.contours.march':contours(C,P.data).march};
services['KIT.fieldViews.source']=fieldViews(V,P.data,path=>services[path]).source;
services['KIT.fieldOutputs.create']=fieldOutputs(V,R,P.data,path=>services[path]);
const B=waves(W,S,P.data,path=>services[path]);
const {near,random,report}=suite('Fourier waves, driven membrane modes, analytic gradients and nodal sets');
const world={min:[-2,-2,-2],max:[2,2,2]};
function replay(name,options){
  const a=A[name](options),b=B[name](options),{bounds:{min,max},dimensions}=a;
  const metadata=({bounds,modes,channels,dimensions})=>({bounds,modes,channels,dimensions});
  near(metadata(a),metadata(b),'metadata',1e-13);
  assert.ok(Object.isFrozen(b)&&Object.isFrozen(b.modes[0])&&Object.isFrozen(b.channels));
  assert.equal(b.frame(),b.frame(0));
  assert.notEqual(b.frame(),b.frame(0,{drive:{}}));
  const center=min.map((v,i)=>(v+max[i])/2);
  const points=[min,max,center,[max[0],...center.slice(1)],min.map(x=>x-1),
    ...Array.from({length:16},()=>min.map((v,i)=>v+(max[i]-v)*random()))];
  const id=a.modes[0].id;
  for(const [time,drive] of [[0],[.447],[.447,{[id]:-.8}],[-.232,{[id]:{gain:1.8,phase:-2.3}}],
    [1e6,Object.fromEntries(a.modes.map(({id})=>[id,0]))]]){
    const f=a.frame(time,{drive}),g=b.frame(time,{drive});
    assert.ok(Object.isFrozen(g));
    near(metadata(f),metadata(g),'frame');
    for(const p of points){
      near(f.details(...p),g.details(...p),'details');
      for(const channel of f.channels){
        near(f.sample(channel,...p),g.sample(channel,...p),'sample '+channel);
        near(f.gradient(channel,...p),g.gradient(channel,...p),'gradient '+channel);
      }
      for(const channel of ['signed','quadrature']){
        const options={channel,limit:.03};
        near(f.towardNodes(p,options),g.towardNodes(p,options),'toward nodes');
      }
    }
    assert.equal(g.details(NaN,0),null);
    assert.equal(g.sample('missing',...center),null);
    assert.equal(g.gradient('missing',...center),null);
    if(dimensions===2&&time===.447){
      for(const channel of ['signed','quadrature']){
        const settings={channel,cell:.125};
        near(f.nodalLines(settings),g.nodalLines(settings),'nodal '+channel);
      }
    }
  }
  const outputs=[a,b].map(v=>v.frame(.125).outputs());
  near(outputs[0].read(...center),outputs[1].read(...center),'channel outputs');
  const views=[a,b].map(v=>v.frame(.125).source('signed',dimensions===3?undefined:
    {bounds:world,project:([x,,z])=>[x,z],units:'m'}));
  near(views[0].sample(.2,.3,.4),views[1].sample(.2,.3,.4),'projected sampling');
}

const chart={terms:[{cycles:[1,-.25],id:'wave',frequency:3.2},
  {cycles:[.2,2],spatialPhase:.3,kind:'standing',phase:-.53,amplitude:-.9}]};
replay('fourier',chart);
replay('fourier',{bounds:world,terms:[{cycles:[1,0,-2],frequency:-3,phase:.4},
  {cycles:[.25,1.1,0],kind:'standing',spatialPhase:1.23}]});
replay('membrane',{modes:[{m:1,n:2},{m:3,n:2,phase:1.25}]});
replay('membrane',{edge:'free',speed:2.4,bounds:{min:[-1,-.5],max:[.5,1]},
  modes:[{m:0,n:0},{m:0,n:2,amplitude:-.8},{m:2,n:3,frequency:-.75}]});
replay('membrane',{shape:'disk',radius:.75,center:[.25,.5],
  modes:[{m:0,n:1},{m:1,n:2,angle:1.1},{m:4,n:1,angle:-2,phase:.23}]});
const direct=waves({functions:W.functions},S,P.data,path=>services[path]);
near(A.fourier(chart).frame(1.5).details(.5,.25),direct.fourier(chart).frame(1.5).details(.5,.25),'direct ABI');

function reject(fn){
  let error;
  try{fn(A);}catch(e){error=e;}
  assert.ok(error);
  assert.throws(()=>fn(B),{name:error.name,message:error.message});
}
for(const options of [{},{bounds:{min:[0],max:[1]}},{terms:Array(25).fill({cycles:[1,1]})},
  {terms:[null]},{terms:[{cycles:[1,129]}]},{terms:[{id:'bad?',cycles:[1,2]}]},
  {terms:[{id:'a',cycles:[0,0]},{id:'a',cycles:[1,0]}]}])reject(api=>api.fourier(options));
for(const options of [{edge:'other'},{shape:'disk',edge:'free'},{modes:[{m:0,n:1}]},
  {shape:'disk',modes:[{m:13,n:2}]},{speed:-1},{modes:[{m:2,n:3,phase:NaN}]}])reject(api=>api.membrane(options));
for(const drive of [{unknown:1},{wave:NaN},{wave:{phase:Infinity}}])reject(api=>api.fourier(chart).frame(0,{drive}));
for(const invoke of [
  frame=>frame.towardNodes([0,0],{channel:'phase'}),frame=>frame.nodalLines({cell:0}),
  frame=>frame.nodalLines({channel:'phase'}),frame=>frame.source('energy')
])reject(api=>invoke(api.fourier(chart).frame()));
report();
