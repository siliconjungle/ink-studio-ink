import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as core} from '../build/portscene/core.mjs';
import {functions as density} from '../build/portscene/density.mjs';
import {functions as G} from '../build/geometry/implicit.mjs';
import {functions as L} from '../build/geometry/look.mjs';
import {functions as F} from '../build/geometry/field.mjs';
import {functions as M} from '../build/geometry/mesh.mjs';
import {implicit} from '../web/geometry-implicit.mjs';
import {kitMesh,proceduralMesh} from '../web/geometry-mesh.mjs';
import {install} from '../web/portscene.mjs';

const {near,report}=suite('scene and density linked extraction');
const P=original.KIT.procedural;
const mesh=proceduralMesh(M,kitMesh(M,F,L),P.transforms.local,P.data);
const geometry=implicit(G,P.data,mesh.builder);
const originalAt=path=>path.split('.').reduce((obj,k)=>obj[k],original);
const methods=new Map();
install({ink:name=>({portscene_core:core,portscene_density:density})[name],
  original:path=>path==='KIT'?{...original.KIT,sdf:{}}:originalAt(path),
  load(path){
    if(path==='KIT.procedural.geometry.implicitSurface')return geometry.implicitSurface;
    if(path==='KIT.procedural.geometry.toKitMesh')return mesh.toKitMesh;
    throw Error('Unexpected linked call '+path);
  },
  provide(path,fn){methods.set(path,fn);}});
const bounds={min:[-1,-1,-1],max:[1,1,1]};
for(const key of ['sceneGraph.sdfMesh','density.toMesh']){
  const path='KIT.procedural.'+key;
  for(const options of [{resolution:.27,maxCells:400},{resolution:.35,time:.3}]){
    const [expected,actual]=[originalAt(path),methods.get(path)].map(fn=>{
      const work=[],samples=[];
      const source={bounds,sample(x,y,z,t){
        samples.push([x,y,z,t]);
        const d=Math.hypot(x,y,z)-.6+.1*t;
        return key.startsWith('density')?Math.max(0,.5-d):d;
      }};
      const result=fn(source,{...options,onModelingWork:row=>work.push(row)});
      assert.equal(work.length,1);
      return {result,work,samples};
    });
    assert.deepStrictEqual(actual,expected);
    near(expected,actual,key,0);
  }
}
report();
