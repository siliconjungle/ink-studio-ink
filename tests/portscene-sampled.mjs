import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as core} from '../build/portscene/core.mjs';
import {functions as I} from '../build/geometry/sampled.mjs';
import {functions as R} from '../build/geometry/sampled_trace.mjs';
import {functions as T} from '../build/geometry/sampled_tiles.mjs';
import {sampledFields,sampledSDFTrace} from '../web/geometry-sampled.mjs';
import {install} from '../web/portscene.mjs';

const {near,report}=suite('scene sampled trace integration');
const P=original.KIT.procedural;
const lookup=path=>path.split('.').reduce((o,k)=>o[k],original);
let render;
install({ink(name){assert.equal(name,'portscene_core');return core;},load:lookup,original:lookup,
  provide(path,fn){
    assert.ok(!path.endsWith('.sampledSDFTrace'));
    if(path==='KIT.procedural.sceneGraph.renderSDF')render=fn;
  }});
const grid={origin:[-1,-1,-1],spacing:.5,shape:[5,5,5],values:[]};
for(let z=-2;z<=2;z++)for(let y=-2;y<=2;y++)for(let x=-2;x<=2;x++)
  grid.values.push(Math.hypot(x,y,z)*.5-.78);
const host=P.geometry.sampledSDF(grid),linked=sampledFields(I,R,T).sampledSDF(grid);
assert.ok(sampledSDFTrace(linked));
assert.equal(sampledSDFTrace(host),undefined);
for(const options of [{width:32,height:32},{width:12,height:9,bounds:host.bounds,shadows:false}]){
  const ref=P.sceneGraph.renderSDF(host,options);
  assert.ok(ref.report.hits>0);
  for(const field of [host,linked]){
    const {frame,report:stats}=render(field,options);
    assert.ok(stats.sampledRays>0);
    assert.deepStrictEqual(stats,ref.report);
    near(frame,ref.frame,'sampled frame',0);
  }
}
report();
