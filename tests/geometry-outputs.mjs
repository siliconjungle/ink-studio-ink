import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {fieldOutputs} from '../web/geometry-outputs.mjs';
import {fieldViews} from '../web/geometry-views.mjs';
import {fieldVisuals} from '../web/geometry-visuals.mjs';
import {texturedSurface} from '../web/geometry-grid.mjs';
import {functions as V} from '../build/geometry/views.mjs';
import {functions as R} from '../build/geometry/recipes.mjs';
import {functions as G} from '../build/geometry/grid.mjs';
import {functions as I} from '../build/geometry/visuals.mjs';

const {KIT:K,ColorCurves}=original,P=K.procedural;
const views=fieldViews(V,P.data,null,K.fieldViews);
const services={'ColorCurves.color':ColorCurves.color,'ColorCurves.ramp':ColorCurves.ramp,
  'KIT.fieldViews.source':views.source,'KIT.fieldViews.slice':views.slice,'KIT.fieldViews.glyphs':views.glyphs,
  'KIT.world.data.id':K.world.data.id,'TexturedSurface.grid':texturedSurface(G,K.V).grid,
  'KIT.procedural.density.bounded':P.density.bounded};
services['KIT.fieldViews.stamp']=fieldVisuals(I,P.data,key=>services[key]).stamp;
const A=K.fieldOutputs.create,B=fieldOutputs(V,R,P.data,key=>services[key]);
const {near,random,report}=suite('Named field channels, mapped sources, pigment, density and raised relief');
const bounds={min:new Float64Array([-1,-1]),max:[1,1]};
const world={min:[-1,-1,-1],max:[1,1,1]};
const channels={height:{range:[-2,2],units:'m'},kind:{type:'category'},rgb:{type:'rgb'},normal:{type:'vec2'},wind:{type:'vec3'}};
const sample=(x,y,z=0)=>x<-.8?null:{height:x+y+z,kind:y>0?'cliff':0,rgb:'#123abc',
  normal:new Float32Array([x,y]),wind:[x,y,z]};
const carrier={sample:([u,v])=>({p:[u,v,u*v],n:[.1*u,1,v]})};
function compare(spec){
  const a=A(spec),b=B(spec),methods=[a,b],dim=a.dimensions;
  near(a.channels,b.channels,'channel names');
  near(a.bounds,b.bounds,'domain');
  assert.ok(Object.isFrozen(b)&&Object.isFrozen(b.channels));
  for(const name of a.channels)near(a.info(name),b.info(name),'descriptor');
  const projections=methods.map(output=>output.projected());
  assert.equal(projections[1].frame(),projections[1].frame());
  near(projections[0].channels,projections[1].channels,'projected channels');
  const lifted=methods.map(output=>output.source('normal'));
  const mapped=methods.map(output=>output.source('wind',{map:v=>Math.hypot(...v)}));
  const density=methods.map(output=>output.density('height',{bounds:world,scale:2}));
  const category=methods.map(output=>output.pigment('kind',{colors:{cliff:'#ccaabb',0:'#fedc00'}}));
  const ramps=methods.map(output=>output.pigment('height'));
  const colors=methods.map(output=>output.pigment('rgb'));
  for(let i=0;i<32;i++){
    const p=Array.from({length:dim},()=>2.2*random()-1.1),q=dim===3?p:[p[0],0,p[1]];
    near(a.read(...p),b.read(...p),'read');
    for(const name of a.channels)near(a.sample(name,...p),b.sample(name,...p),'sample');
    for(const pair of [category,ramps,colors])near(pair[0](...p),pair[1](...p),'pigment',0);
    for(const pair of [lifted,mapped,density])near(pair[0].sample(...q),pair[1].sample(...q),'world projection');
    near(projections[0].frame().sample('height',...p),projections[1].frame().sample('height',...p),'scalar');
  }
  const scalar={map:(v,x)=>v[1]-x,missing:-9};
  near(a.scalar('wind',scalar)(...spec.bounds.min),b.scalar('wind',scalar)(...spec.bounds.min),'missing');
  const settings={carrier,offset:.07,scale:-.2,segments:[7,5],flip:true,
    project:({uv,position})=>uv[0]<.2?null:dim===3?position:uv};
  const surfaces=methods.map(output=>output.relief('height',settings));
  const [{sample:one,...left},{sample:two,...right}]=surfaces;
  near(left,right,'relief grid',0);
  near(one(.35,.45),two(.35,.45),'surface sampling');
  const view={options:{counts:[7,5]}};
  near(a.view('height',view),b.view('height',view),'scalar view');
  const glyphs={kind:'glyphs',options:{counts:[3,1,3]}};
  near(a.view('wind',glyphs),b.view('wind',glyphs),'vector view');
  const builder={count:()=>0},stamp={...view,style:{opacity:0}};
  near(a.splats(builder,'height',stamp),b.splats(builder,'height',stamp),'stamp');
}
compare({bounds,channels,sample});
compare({bounds:world,channels,sampleChannel:(name,...p)=>sample(...p)?.[name]});
const both={bounds,channels:{a:{}},sample:()=>({a:1}),sampleChannel:()=>2};
assert.equal(B(both).sample('a',0,0),2);
assert.deepEqual(B(both).read(0,0),{a:1});
function reject(fn){
  let error;
  try{fn(A);}catch(e){error=e;}
  assert.ok(error);
  assert.throws(()=>fn(B),{name:error.name,message:error.message});
}
for(const opts of [{bounds:null},{channels:{}},{channels:{a:{type:'color'}}},{channels:{a:{range:[0,0]}}},
  {channels:{a:{unknown:true}}},{sample:null}])reject(create=>create({bounds,channels,sample,...opts}));
for(const fn of [o=>o.info('unknown'),o=>o.read(0),o=>o.scalar('kind'),o=>o.source('kind'),
  o=>o.source('height',{project:()=>null}),o=>o.pigment('kind'),o=>o.density('height',{scale:-2}),
  o=>o.relief('height',{carrier:{sample:()=>({p:[1,2,3],n:[0,0,0]})}}),o=>o.view('height',{kind:'other'})])
  reject(create=>fn(create({bounds,channels,sample})));
report();
