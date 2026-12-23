import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {fieldViews} from '../web/geometry-views.mjs';
import {contours} from '../web/geometry-contours.mjs';
import {implicit} from '../web/geometry-implicit.mjs';
import {flow} from '../web/geometry-flow.mjs';
import {spatial} from '../web/geometry-spatial.mjs';
import {functions as F} from '../build/geometry/flow.mjs';
import {functions as S} from '../build/geometry/spatial.mjs';
import {functions as T} from '../build/geometry/implicit.mjs';
import {functions as I} from '../build/geometry/views.mjs';
import {functions as C} from '../build/geometry/contours.mjs';

const {near,vec,report}=suite('Field source domains, chart slicing, contour promotion, streamlines and glyphs');
const {fieldViews:A,procedural:P}=original.KIT;
const services={'KIT.procedural.contours.march':contours(C,P.data).march,
  'KIT.procedural.geometry.implicitSurface':implicit(T,P.data,P.geometry.builder).implicitSurface,
  'KIT.procedural.motion.streamline':flow(F,P.data,spatial(S)).streamline};
const B=fieldViews(I,P.data,key=>services[key],A);
const bounds={min:[-1,-2,-3],max:[1,2,3]};
const scalar={bounds,type:'number',units:'Pa',sample:(x,y,z)=>x*x+y*y+z*z-.6};
const vector={bounds,type:'vec3',units:'m/s',sample:(x,y,z)=>z>.9?null:[z-y,x+z,x-y]};
function compare(config,method,options){
  function run(api){
    const log=[],source=api.source({...config,sample(...p){log.push(p);return config.sample(...p);}});
    const view=api[method](source,options);
    assert.ok(Object.isFrozen(view));
    return {log,view};
  }
  near(run(A),run(B),method);
}
function reject(fn){
  let error;
  try{fn(A);}catch(e){error=e;}
  assert.ok(error);
  assert.throws(()=>fn(B),{name:error.name,message:error.message});
}
const probes=[...Array.from({length:36},()=>vec(3,1.5)),bounds.min,bounds.max,
  [1+Number.EPSILON,0,0],[1+1e-8,0,0],[0,-2-Number.EPSILON*2,1],[0,0,-3-Number.EPSILON*4]];
for(const config of [scalar,vector,...['xy','xz','yz'].map(components=>({
  type:'vec2',bounds,components,sample:(x,y,z)=>[x+z,y-z]}))]){
  const a=A.source(config),b=B.source(config);
  const fields=[a,b];
  if(a.type==='vec3')fields.push(A.magnitude(a),B.magnitude(b));
  for(const p of probes)for(let i=0;i<fields.length;i+=2)
    near(fields[i].sample(...p),fields[i+1].sample(...p),'bounded sample');
}
const angle={origin:[-.9,-1,-1],u:[1,1,0],v:[0,0,2],size:[2,1.5]};
for(const plane of [{axis:'x'},{axis:'y',at:.2},{axis:'z'},angle]){
  compare(scalar,'slice',{plane,counts:[37,19]});
  compare(scalar,'contours',{plane,levels:[-.5,0,.35,.35],cell:.17});
  compare(vector,'glyphs',{plane,counts:[12,9],normalize:true,scale:.32,maxLength:.24});
}
compare({...scalar,sample:()=>null},'slice',{counts:[1,2]});
compare(vector,'glyphs',{counts:[11,7,9],minLength:.35});
compare(vector,'glyphs',{points:probes});
compare({...vector,sample:()=>[0,0,0]},'glyphs',{});
compare(scalar,'isosurface',{resolution:.6,inside:'below',edgeRefinements:1});
for(const maxChecks of [10,1000]){
  compare(vector,'streamlines',{seeds:[[0,.3,0],[2,0,0],[0,0,2],[.3,.4,0]],maxChecks,
    direction:'both',maxSteps:10,mask:(x,y,z)=>x>-.6});
}
const query={field:name=>name==='x'?{type:'vec2',spatial:{space:'world',axes:'xyz',components:'xy',bounds}}:null,
  sampler:(name,{args})=>(x,y)=>[x,args*y]};
const a=A.fromQuery(query,'x',{args:2}),b=B.fromQuery(query,'x',{args:2});
for(const p of probes)near(a.sample(...p),b.sample(...p),'query');
near(A.glyphs(a),B.glyphs(a),'legacy registered source');
for(const config of [{type:'vec4'},{units:''},{sample:null},{bounds:{min:[0,0],max:[1,1]}},{type:'vec2',components:'zz'}])
  reject(api=>api.source({...vector,...config}));
for(const invoke of [
  (api,s,v)=>api.magnitude(s),(api,s,v)=>api.slice(v),
  (api,s)=>api.slice(s,{plane:{axis:'x',at:'1'}}),(api,s)=>api.slice(s,{counts:[1,70000]}),
  (api,s)=>api.slice(s,{plane:{...angle,u:[0,0,0]}}),(api,s)=>api.slice(s,{plane:{...angle,v:[1,1,0]}}),
  (api,s)=>api.contours(s,{levels:[]}),(api,s)=>api.isosurface(s,{maxCells:0}),
  (api,s,v)=>api.streamlines(v,{seeds:[]}),(api,s,v)=>api.glyphs(v,{maxLength:-1}),
  (api,s,v)=>api.glyphs(v,{points:[],plane:{axis:'x'}}),(api,s)=>api.slice({...s}),
  api=>api.fromQuery(query,'missing'),(api,s)=>s.sample(NaN,0,0)
])reject(api=>invoke(api,api.source(scalar),api.source(vector)));
report();
