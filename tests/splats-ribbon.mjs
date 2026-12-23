import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/splats/ribbon.mjs';
import {bakedRibbon} from '../web/splats-ribbon.mjs';
const {near,report}=suite('Baked ribbons, depth breaks, UVs and tangent-space normals');
const load=key=>key.split('.').reduce((v,k)=>v[k],original);
const A=original.KIT.curveSplats.bakedRibbon,B=bakedRibbon(I,load);
const width=11,height=6;
function make(depthFormat,normalSpace){
  const color=new Uint8Array(width*height*4),depth=color.slice(),normal=color.slice();
  for(let i=0;i<width*height;i++){
    color.set([55,66,i,i%13===0?0:255],i*4);
    depth.set([i%9===0?233:10+(i*i)%27,i*3,i,i===14?0:255],i*4);
    normal.set([134,i*3,237,i%5?255:0],i*4);
  }
  return {images:{color,depth,normal},metadata:{width,height,depthFormat,normalSpace,pivot:[1,2,3],
    curveBake:{version:1,format:'ink-studio/curve-bake',object:'braid',part:'edge',material:'paint'},
    frames:[{rect:{x:1,y:1,width:9,height:5},pivot:{x:3,y:2},unitsPerPixel:.15,depthOrigin:.4,yaw:.7,pitch:.1}],
    encodings:{depth:{range:[.1,1.1]}}}};
}
for(const format of ['gray','rgb24'])for(const space of ['view','asset']){
  const atlas=make(format,space);
  for(const axis of ['auto','x','y'])for(const depthTolerance of [0,.02,.4]){
    const options={axis,depthTolerance};
    const a=A(atlas,options),b=B(atlas,options);
    near(a,b);
    near(original.SceneMeshes.geometry(a.mesh),original.SceneMeshes.geometry(b.mesh));
    const state=Object.getOwnPropertySymbols(a.mesh)[0];
    near(a.mesh[state].uvs,b.mesh[state].uvs);
    near(a.mesh[state].layer,b.mesh[state].layer);
  }
  atlas.images.color.fill(0);
  assert.throws(()=>B(atlas),RangeError);
}
report();
