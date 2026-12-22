import assert from 'node:assert/strict';
import {KIT,suite,benchmark,referencePackage} from './physics-reference.mjs';
import {createStudio} from '../build/studio.mjs';

const {near,report,vec,number,random}=suite('physics-world');
const bound=createStudio(referencePackage()),engines=[KIT,bound.studio.load().KIT];
for(const seed of [0,1,-1,0xefffffff,3.94,NaN]){
  const streams=engines.map(k=>k.grow.dice(seed));
  for(let i=0;i<256;i++)near(streams[0](),streams[1](),'world RNG',0);
}
const lights=Array.from({length:18},()=>({point:vec(3,2),radius:.4+random()*2,strength:random()*1.5,
  color:[random(),random(),random()],wrap:random()}));
const shades=engines.map(K=>K.procedural.biomeWorld.pointLighting({ambient:.4,lights}));
for(let i=0;i<320;i++){
  const color=[46,120,214],surface={point:i<lights.length?lights[i].point:vec(3,2),normal:vec()};
  near(...shades.map(f=>f(color,surface)),'point lamps');
}
function setup(k){
  const P=engines[k].procedural;
  const author=P.biomeRecipes.create({
    seed:63,fallback:'grass',conditions:(x,y,z)=>({moisture:.55+x*.18,shade:.5-z*.1}),
    regions:[{id:'coast',biome:'clay',weight:.8,bounds:{min:[-2,-2,-1],max:[2,2,2]}}],
    recipes:[
      {id:'grass',materials:{turf:[0x123344,0x57754c,0xc6bc6a]},landform:{height:.02},
       populations:[{id:'fern',density:.8,habitat:{media:['air']}}]},
      {id:'clay',materials:{earth:[0x443311,0xaa5522],rocks:[0x665533]},landform:{height:.08},
       strata:{fallback:'earth',layers:[{min:-4,max:-.4,material:'rocks'}]},
       habitat:{ranges:{moisture:{min:.43,max:.81,fade:.24}}},
       landmarks:[{id:'lamp',at:[.6,.63,.5],jitter:.17,clearance:.12}],
       routes:[{id:'lane',points:[[0,.58,.4],{landmark:'lamp'},[1,.56,.65]],clearance:.11}],
       ambient:[{id:'waves',gain:.48}],traversal:['walk'],
       populations:[{id:'grass',density:.72,habitat:{ranges:{shade:{max:.44,fade:.32}}}},
         {id:'reed',density:.7,habitat:{ranges:{elevation:{min:0,max:.35,fade:.1}}}}]}
    ]
  });
  const world=P.biomeWorld.create({height:(x,z)=>Math.cos(z*1.32)*.09+x*.16,cell:.25,
    verticalCells:[-5,4],chunkCells:4,surfaceScatter:.26,shadeSurface:shades[k],
    caves:[{bounds:{min:[-.38,-1,.14],max:[.47,-.12,.95]},sdf:(x,y,z)=>Math.hypot(x,y+.57,z-.51)-.36}],
    layers:[{id:'surface',habitatOffset:.08,options:{spacing:.27,slots:2,exclusion:{distance:.17}}}]});
  const view=author.view(),frame=world.prepare(view);
  return {author,world,frame,view};
}
const cases=[setup(0),setup(1)];
function check(fn,key,tolerance){near(...cases.map(fn),key,tolerance);}
check(({frame})=>frame.view.layout,'projected landmarks and lanes');
for(const x of [-1,-.95,-.07,0,.06,.32,.98,1]){
  check(({frame})=>frame.supports(x,.54,-1.5,1.5),'support crossings');
  check(({frame})=>frame.traceRoute([[x,.81,0],[x,.6,.7],[x,.21,.9]]),'route clearance');
}
assert.equal(cases[1].frame.supports(0,.5,-1,1).length,2);
const indices=[[-1,0],[0,-1],[0,0],[1,0]];
function chunkValues({field,...chunk}){
  return {...chunk,size:field.size,origin:field.origin,samples:field.values()};
}
function realization({sequence,removed,replaced,chunks}){
  return {sequence,removed,replaced:replaced.map(row=>row.key),chunks:chunks.map(chunkValues)};
}
for(const [k,c] of cases.entries()){
  c.initial=await c.world.realize(c.frame,k?indices:indices.toReversed());
  c.merged=c.world.makeWorld(c.frame,c.initial.chunks);
}
check(c=>realization(c.initial),'chunk realization');
check(({merged})=>[merged.ids,merged.count,merged.data,merged.renderMetadata],'joined world',0);
assert.ok(cases[1].merged.count>65);
for(const ix of indices){
  for(let j=0;j<80;j++){
    const p=[ix[0]+random(),number(1.25),ix[1]+random()];
    check(c=>c.initial.chunks.find(row=>row.key===ix.join('/')).field.sample(...p),'interpolation');
  }
}
for(const c of cases){
  const byKey=new Map(c.initial.chunks.map(chunk=>[chunk.key,chunk.field]));
  for(let z=0;z<=1;z+=.125)for(let y=-1.25;y<=1;y+=.125)
    near(byKey.get('-1/0').sample(0,y,z),byKey.get('0/0').sample(0,y,z),'shared edge',0);
  assert.equal(byKey.get('0/0').sample(-.01,0,.1),null);
  c.author.paint({id:'soil',channel:'biome',target:'grass',strength:.7,points:[[.15,.1],[.67,.41]],width:.43});
  c.author.paint({id:'clear',channel:'population',target:'*',strength:.47,points:[[.18,.1],[.53,.58]],width:.4});
  c.author.paint({id:'weed',channel:'population',target:'fern',strength:.84,points:[[.2,.2],[.42,.56]],width:.5});
  c.author.pinLandmark('coast','lamp',[.56,.15,.38]);
  c.author.pinRoute('coast','lane',[[-1.5,.14,.49],[.87,.13,.21],[1.45,.12,.09]]);
  c.edit=c.world.prepare(c.author.view());
  c.next=await c.world.realize(c.edit,indices.slice(0,-1),{previous:c.initial});
  c.relight=await c.world.realize(c.edit,indices.slice(0,-1),{previous:c.next,changes:[
    {field:'surface/paint',bounds:{min:[.3,-.1,.2],max:[.7,.2,.7]}}]});
  assert.ok(c.relight.replaced.length>0&&c.relight.replaced.every(row=>row.work.reusedSurface));
  const updates=await Promise.all([c.world.update(c.frame,indices),c.world.update(c.edit,[[0,0]])]);
  assert.equal(c.world.frame(),c.edit);
  assert.ok(updates[1].sequence>updates[0].sequence);
  assert.throws(()=>c.world.build(c.edit,[1.2,0]),/integer/);
  assert.throws(()=>c.world.makeWorld(c.edit,[c.initial.chunks[1],c.initial.chunks[1]]),/distinct/);
}
for(let i=0;i<140;i++){
  const p=[number(1.5),number(.4),number(.9)];
  check(c=>c.edit.view.inspect(...p,{time:.23,surfaceY:.15,habitatOffset:.13}),'biome inspection');
}
check(c=>realization(c.next),'paint and pins');
check(c=>realization(c.relight),'retained surfaces');
check(c=>c.world.chunks().map(chunkValues),'queued world commits');
report();
benchmark('biome terrain, population, caves and point lights',k=>cases[k],
  ({world,frame},i)=>world.build(frame,indices[i%indices.length]),8);
benchmark('sample retained lattice',k=>cases[k].initial.chunks.find(c=>c.key==='0/0').field,
  (field,i)=>field.sample(.52,i%50/25-1,.89),1000);
