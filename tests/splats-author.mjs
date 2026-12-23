import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/splats/author.mjs';
import {functions as D} from '../build/splats/drivers.mjs';
import {functions as G} from '../build/splats/growth.mjs';
import {installAuthor} from '../web/splats-author.mjs';
const {near,report}=suite('Curve documents, native builders, retained poses and growth');
const A=original.KIT.curveSplats,B={...A};
const K={...original.KIT,curveSplats:B};
installAuthor({ink:key=>({splats_author:I,splats_drivers:D,splats_growth:G})[key],
  load:key=>key==='KIT'?K:original[key],provide:(path,fn)=>{B[path.split('.').at(-1)]=fn;}});
const guide=[[0,0,0],[1,1,0],[2,.25,1],[4,0,1]];
const packed=world=>Object.fromEntries(['count','data','renderMetadata','curveClips','curveRest','curveLighting',
  'curveMaterials','curvePattern','curveTiming','curveStations','curveShadows','curveLod','splatIds','pal'].map(k=>[k,world[k]]));
for(const style of ['twisted-cable','clumped-hair','frayed-hem','braid']){
  const spec={guide:style==='braid'?[[0,0,0],[10,0,0]]:guide,style,seed:7,count:3,lengthVariation:.35,radius:.02};
  near(A.bundle(spec),B.bundle(spec),style);
}
const opts=[{}, {edge:'hard',lighting:'glossy-hair',section:'elliptical',twist:.75},
  {edge:'beta',section:'flattened',width:{samples:[.07,.02,.12]},profileSamples:10,
    joins:[{type:'pool',at:.4,color:'#3288ff'},{type:'break',at:.8}],caps:'tapered'},
  {along:{pigment:{samples:['#123456','#ffeedd']},emission:.4},profileSamples:12,shadow:{cast:true}},
  {pattern:{dash:{anchor:'arc',spacing:.1}},lod:true}];
function build(api,options){
  const builder=original.makeBuilder(1,[0,0xffffff],{initialCapacity:32});
  const range=api.draw(builder,guide,options);
  const world=builder.finish({id:'fixture'});
  return {range,...packed(world)};
}
opts.push({caps:{start:'blunt',end:'fading'},joins:[{type:'break',at:.2,length:.12},
  {type:'break',at:.23,length:.2},{type:'pool',at:.4,strength:.2,color:'#ff4466'}]},
  {caps:'blunt',joins:[{type:'break',at:0},{type:'break',at:1}]});
for(const options of opts)near(build(A,options),build(B,options),'draw');
const recipe={format:A.format,id:'study',version:1,strands:[{source:guide},{source:{kind:'spline',points:guide},edge:'hard'}],
  look:{curveWidth:{default:{mode:'minimum',pixels:1.2}}}};
near(packed(A.world(recipe)),packed(B.world(recipe)),'world');
function bind(api){
  const builder=original.makeBuilder(1,[0,0xffffff],{initialCapacity:32});
  const handle=api.bind(builder,guide,({points},{scale})=>({points:points.map(p=>p.map(x=>x*scale))}),opts[1]);
  const world=builder.finish({id:'posed'}),frames=[];
  for(const scale of [1,0,.5,1.2]){
    handle.pose(world,{scale});
    frames.push(world.data.slice());
  }
  return frames;
}
near(bind(A),bind(B),'bind');
function grow(api){
  const builder=original.makeBuilder(1,[0,0xffffff],{initialCapacity:32});
  const host={kind:'uv',chart:{sample:([x,z])=>({p:[x,0,z],n:[0,1,0],tangent:[1,0,0]})}};
  const handle=api.grow(builder,host,{scatter:{cells:[2,2]},segments:4,stitches:[{from:{uv:[0,0]},to:{uv:[1,1]}}]});
  const world=builder.finish({id:'hair'});
  handle.pose(world);
  return {data:world.data,snapshot:handle.snapshot()};
}
near(grow(A),grow(B),'growth');
assert.throws(()=>B.world({...recipe,strands:[]}),RangeError);
report();
