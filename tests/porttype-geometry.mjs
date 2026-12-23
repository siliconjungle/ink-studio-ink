import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/porttype/geometry.mjs';
import {installGeometry} from '../web/porttype-geometry.mjs';
const {near,report}=suite('typography geometry'),before=original.KIT.typography,after={};
const load=path=>path.split('.').reduce((v,k)=>v[k],original);
installGeometry({ink:key=>{assert.equal(key,'porttype_geometry');return I;},load,
  provide(path,fn,{partial}){assert.equal(partial,true);after[path.split('.').pop()]=fn;}});
const run=before.layout('AB '),position=[.5,.3,-.7];
const sample=t=>original.Typography.pose(run,t,{position,writeOn:{duration:1},rotation:[.1,0,.3]});
function extrusion(api){
  const log=[],calls=[],tags=[],base=new Float32Array(4*16);
  base.set([.7,.4]);base.set([1,.55],16);base.set([1.4,.25],32);
  const stage={base,N:4,repaintAll:ids=>calls.push(ids)};
  const rig={st:stage,list:[[0,1],[2],[]],part:name=>tags.push(name)-1,set:(...args)=>calls.push(args),apply:()=>calls.push('apply')};
  const text=api.extrude({}, {extrude:(...args)=>log.push(args)},run,{id:'test',position,rig,material:g=>g.index});
  const bound=text.bind(stage,{sample});
  const colors=[];
  for(const t of [0,.32,.77,1]){
    bound.update(0,t);
    for(let i=0;i<4;i++){
      const color=[1,1,1,.75];
      bound.paint(i,color);
      colors.push(color);
    }
  }
  assert.throws(()=>text.bind(stage),/once/);
  return {ids:text.ids,parts:text.parts,log,tags,calls,colors,frames:bound.inspect()};
}
near(extrusion(before),extrusion(after));
function sprites(api){
  const log=[],regions=[];
  const builder={finish:()=>({vertices:new Float32Array(15)}),
    reserve:(width,height,get)=>{
      const r={x:regions.length*30,y:2,width,height};regions.push([r,get(0,0),get(4,5)]);return r;
    },faceRegion:(...args)=>log.push(args)};
  const sprite=api.sprites(builder,run,{position,pixelsPerEm:16,scrambleChars:'Z'});
  const atlas={vertices:new Float32Array((sprite.first+sprite.count)*5)};
  const bound=sprite.bind(atlas,{sample});
  const frames=[];
  for(const t of [0,.75,.75,1]){
    bound.update(0,t);
    frames.push(atlas.vertices.slice());
  }
  assert.throws(()=>sprite.bind(atlas),/once/);
  return {log,regions,frames,revision:atlas.geometryRevision,first:sprite.first,count:sprite.count};
}
near(sprites(before),sprites(after));
for(const t of [0,.45,1])near(before.outlineStrokes(run,t,{position,writeOn:{}}),after.outlineStrokes(run,t,{position,writeOn:{}}));
for(const api of [before,after]){
  assert.throws(()=>api.extrude({}, {},run,{}),RangeError);
  assert.throws(()=>api.outlineStrokes(run,1,{scale:-1}),RangeError);
}
report();
