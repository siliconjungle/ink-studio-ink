import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portauthor/tiles.mjs';
import {installTiles} from '../web/portauthor-tiles.mjs';

const {near,report,vec,random}=suite('authoring tilesets and UV placement');
const api={},covered=new Set();
installTiles(I,(path,fn)=>{
  const key=path.split('.').at(-1),ref=path.split('.').reduce((o,k)=>o[k],original);
  assert.equal(fn.length,ref.length,path);
  api[key]=(...args)=>{
    let expected;
    try{expected=ref(...args)}
    catch(error){
      assert.throws(()=>fn(...args),{name:error.name,message:error.message},key);
      return;
    }
    const actual=fn(...args);
    near(expected,actual,key,0);
    covered.add(key);
    return actual;
  };
});
const scene={id:'demo',solids:[],tilesetDefaults:{tileSize:{width:2,height:4}}};
for(const id of ['','a','9','constructor','ab9-','a_b','AB','á','a\n','a'.repeat(64),'b'.repeat(65),null,1])
  api.validId(id);
for(const size of [-1,0,.5,1,2048,2049,NaN,Infinity,null,undefined,'2',true]){
  api.dimensions(size,1);
  api.dimensions(1,size);
  api.positiveScale(size,'Density');
  api.scalePatch(scene,size);
}
api.scalePatch({},1);
const tile={width:16,height:8}, crop={tileset:'map',x:2,y:1,width:6,height:5};
const data={format:'ink-studio/tileset-face-source',version:1,selection:crop,atlasSize:[16,8]};
const binding={data,domain:'faces'};
for(const slots of [[3,0,1],[0,0,1],[1,2,4],[1,'2',3],null,[-1,1,2],[1,2,2.5]]){
  const row={...binding,data:{...data,uvCorners:slots}};
  api.sourceCorners(row,3);
  api.sourceCorners({...row,review:true},3);
  api.sourceCorners(row,4);
}
api.sourceCorners(null,3);
api.cropSource({width:1,height:1},{x:0,y:0,width:1,height:1});
api.cropSource(tile,crop,[2.1,4,2.3,4.2]);
for(const rotation of [0,90,180,270])for(const flipX of [true,false])for(const flipY of [true,false]){
  const paint={rotation,flipX,flipY};
  const uv=api.cropSource(tile,crop,undefined,paint);
  assert.equal(uv.source.selection,crop);
  const texels=uv.pigmentUV.map(([x,y])=>[x*15,y*7]);
  assert.equal(api.orientationOf(texels,paint).paint,paint);
  api.orientationOf(texels);
  api.orientationOf(texels.slice(0,3),null,[0,1,2]);
  api.recover(tile,'map',texels,{...binding,data:{...data,paint}});
  api.recover(tile,'map',texels,{...binding,review:true});
  api.recover(tile,'map',texels.slice(0,3),binding,[0,1,2]);
}
for(const points of [[],[[2,1]],[[1,1],[1,1],[1,1],[1,1]],[[3,4],[9,4],[9,2],[4,3]],
  [[2.1,4.9],[6.8,4.9],[6.8,1.2],[2.1,1.2]],[[0,0],[16,0],[16,8],[0,8]]]){
  api.orientationOf(points);
  api.recover(tile,'map',points);
  api.recover(tile,'map',points,{...binding,data:{...data,paint:{rotation:10}}});
}
const low=[0,0],high=[1,1];
for(const triangle of [[],[[.5,.5]],[[0,0],[1,1]],[[1,1],[2,2],[1,1]],[[0,0],[0,0],[0,0]],
  [[-1,2],[2,-1],[2,2]],[[0,3],[3,0],[3,3]],[[1+1e-7,0],[2,2],[3,0]]])api.touches(triangle,low,high);
for(let i=0;i<400;i++){
  api.touches([vec(2,3),vec(2,3),vec(2,3)],low,high);
  api.cropSource(tile,crop,[random()*3,random()*2,random()*16,random()*8]);
}
assert.equal(covered.size,9);
report();
