import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {fieldViews} from '../web/geometry-views.mjs';
import {fieldVisuals} from '../web/geometry-visuals.mjs';
import {contours} from '../web/geometry-contours.mjs';
import {functions as I} from '../build/geometry/visuals.mjs';
import {functions as V} from '../build/geometry/views.mjs';
import {functions as C} from '../build/geometry/contours.mjs';

const {near,report}=suite('Field view splat placement, lighting, transfer ramps and atomic multi-layer budgets');
const {KIT:K}=original,{fieldViews:A,procedural:P}=K;
const services={'KIT.world.data.id':K.world.data.id,'KIT.world.data.record':K.world.data.record,
  'KIT.world.fields.bounds':K.world.fields.bounds,'KIT.procedural.contours.march':contours(C,P.data).march};
const load=key=>services[key],B=fieldVisuals(I,P.data,load);
for(const [name,fn] of Object.entries(fieldViews(V,P.data,load,A)))services['KIT.fieldViews.'+name]=fn;
const bounds={min:[-1,-1,-1],max:[1,1,1]};
const density=(x,y,z)=>x*x+y*y+z*z-.45;
const flow=(x,y,z)=>[-z,.1,x+y];
const scalar=A.source({type:'number',bounds,sample:density,units:'kg'});
const vector=A.source({type:'vec3',bounds,sample:flow});
function capture(api,operation){
  const rows=[],tags=[],builder={count:()=>rows.length+3,
    dab:(...args)=>rows.push(['dab',...args]),stick:(...args)=>rows.push(['stick',...args]),
    describeSplats:(...args)=>tags.push(args)};
  const output=operation(api,builder);
  return {rows,tags,output};
}
function replay(operation,label){
  near(capture(A,operation),capture(B,operation),label);
}
for(const view of [
  A.slice(scalar,{counts:[24,17]}),
  A.contours(scalar,{cell:.15,levels:[-.2,0,.5]}),
  A.glyphs(vector,{counts:[3,2,4]}),
  A.glyphs(vector,{plane:{axis:'y'},counts:[5,7]}),
  A.isosurface(scalar,{resolution:.35}),
  A.lic(vector,{counts:[8,6],length:.15}),
  A.streamlines(vector,{seeds:[[.3,0,.3],[0,0,.2]],maxSteps:10})
]){
  for(const style of [undefined,{color:'#AABbcc',opacity:.7,width:.08,head:.5},
    {ramp:['#112233','#ff6745','#bbcc11'],domain:[-.25,.25],light:[1,.2,.15],ambient:.12},{opacity:0}]){
    replay((api,builder)=>api.stamp(builder,view,{style,id:'heat-map'}),view.kind);
  }
}
const layers=[
  {id:'heat',field:'heat',kind:'slice',bounds,options:{counts:[9,7]},style:{ramp:['#00bbcc','#ff1122']}},
  {id:'speed',field:'wind',kind:'contours',measure:'magnitude',options:{levels:[.3,.6],cell:.125}},
  {id:'flow',field:'wind',kind:'glyphs',args:{t:.1},options:{counts:[3,1,3]}}
];
const query={field:name=>({type:name==='heat'?'number':'vec3',spatial:{space:'world',axes:'xyz',bounds}}),
  sampler:name=>name==='heat'?density:flow};
near(A.prepare(layers),B.prepare(layers),'layers');
near(A.prepare(),B.prepare(),'empty');
replay((api,builder)=>api.stampQuery(builder,query,layers),'query');
function reject(fn){
  let error;
  try{fn(A);}catch(e){error=e;}
  assert.ok(error);
  assert.throws(()=>fn(B),{name:error.name,message:error.message});
}
for(const input of [null,[...layers,layers[0]],[{...layers[0],args:1}],[{...layers[0],extra:1}],
  [{...layers[0],style:{opacity:1.1}}],[{...layers[0],style:{bad:true}}],
  [{...layers[0],style:{light:[0,0,0]}}],[{...layers[0],style:{color:'red'}}],[{...layers[0],options:{bad:1}}]])
  reject(api=>api.prepare(input));
let count=0;
const untouched={count:()=>count,dab:()=>count++,stick:()=>count++};
reject(api=>api.stampQuery(untouched,query,layers,{maxSplats:64}));
reject(api=>api.stamp(untouched,A.slice(scalar,{counts:[3,4]}),{maxSplats:11}));
assert.equal(count,0);
report();
