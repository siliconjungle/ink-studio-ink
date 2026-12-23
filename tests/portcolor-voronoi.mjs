import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as V} from '../build/portcolor/voronoi.mjs';
import {textures} from '../web/portcolor-tex.mjs';
const {near,report,vec}=suite('voronoi');
const before=original.KIT.tex,after=textures(null,V);
for(const out of [undefined,'id','f1','f2','edge','other'])for(const jitter of [undefined,0,.8,2]){
  const args=[-1.25,{out,jitter,seed:-13}];
  const a=before.voronoi(...args),b=after.voronoi(...args);
  for(const point of [[0,0,0],[.4,.4,.4],[-1.6,.2,0],...Array.from({length:7},()=>vec(3,8))])
    near(a(...point),b(...point),out??'default',0);
}
for(const api of [before,after])assert.throws(()=>api.voronoi(1,{out:'edge'})(NaN,0,0),TypeError);
report();
