import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {modelParts} from '../web/geometry-model.mjs';
import {functions as skin} from '../build/geometry/skin.mjs';
import {functions as guides} from '../build/geometry/guides.mjs';
import {functions as parts} from '../build/geometry/parts.mjs';

const {near,random,vec,report}=suite('Model skin influence blending, guide seams and analytic parts');
const A=original.KIT.procedural.geometry,B=modelParts(skin,guides,parts);
const hand={},tail={},toe=Symbol(),keys=['arm',1,'1','left',hand,tail,toe,null,undefined,-0];
for(let i=0;i<50;i++){
  const weights=Array.from({length:4},()=>Array.from({length:9},()=>[
    keys[Math.floor(random()*keys.length)],Math.floor(random()*6)-1]));
  const anchor={indices:[1,1,3,0],barycentric:[.25,.25,.5,0]};
  const a=A.modelSkin.interpolate(weights,anchor),b=B.modelSkin.interpolate(weights,anchor);
  near(a,b,'influences',0);
  a.forEach(([key],i)=>assert.equal(b[i][0],key));
}
for(const weights of [[[]],[[['a',Infinity],['b',.4]]],[[['a',NaN],['b',1]]]])
  assert.deepEqual(A.modelSkin.interpolate(weights,{indices:[0],barycentric:[1]}),
    B.modelSkin.interpolate(weights,{indices:[0],barycentric:[1]}));

const points=[],faces=[],partTags=[];
for(let y=0;y<6;y++)for(let x=0;x<9;x++){
  const k=points.length;
  points.push([x,y,Math.cos(x*.5)+Math.sin(y*.2)]);
  partTags.push(x<3?hand:x<6?tail:'third');
  if(x&&y)faces.push([k-10,k-9,k],[k,k-1,k-10]);
}
const mesh={points,faces,partTags};
const weights=points.map((_,i)=>[[partTags[i],.5],[keys[i%keys.length],.25],[keys[(i+3)%keys.length],.25]]);
const zones=[{a:tail,b:hand,center:[2.5,2,.6],radius:1.5},{a:tail,b:'third',center:[5.5,4,-.1],radius:.7}];
for(const passes of [0,1,2,5,20])for(const regions of [[],zones,zones.slice(0,1)]){
  const a=A.modelSkin.blend(mesh,weights,regions,passes),b=B.modelSkin.blend(mesh,weights,regions,passes);
  near(a,b,'seam diffusion',0);
  assert.equal(a===weights,b===weights);
  a.forEach((influences,i)=>assert.equal(influences===weights[i],b[i]===weights[i]));
}
for(const passes of [-1,21,.2,NaN])assert.throws(()=>B.modelSkin.blend(mesh,weights,[],passes),/Skin seam passes/);

function seams(input,sections){
  const a=A.guideModelTopology(input,sections),b=B.guideModelTopology(input,sections);
  near(a,b,'topology',0);
  assert.notEqual(b.points,input.points);
  assert.equal(a.faces===input.faces,b.faces===input.faces);
  input.points.forEach((p,i)=>assert.equal(b.points[i],p));
  a.faces.forEach((f,i)=>assert.equal(input.faces.indexOf(f),input.faces.indexOf(b.faces[i])));
}
const band={center:[2,3,0],radius:2};
const plane={center:[2.5,3,.5],radius:10,axis:[1,0,0]};
const horizontal={center:[2,3.2,0],radius:3,axis:[0,0,0]};
for(const sections of [[],[band],[plane],[plane,horizontal],[band,plane,band,horizontal,plane],
  [{...plane,center:[3.014,2,0]}],[{...plane,center:[3.016,2,0]}]])seams(mesh,sections);
for(let i=0;i<10;i++)seams(mesh,[{center:[4,3,0],radius:2.8,axis:vec()},{...band,axis:vec()}]);
for(const kind of ['torus','ellipsoid'])for(const res of [.8,.21,.04])for(const frame of [undefined,
  [[-1,.3,.5],[0,1,0],[.2,-.35,1]]]){
  const analytic={kind,frame,center:vec(),...(kind==='torus'?{major:.6,minor:.16}:{radii:[.71,.38,.55]})};
  const mat={surfaceState:{maskNames:['a','b'],hasOpacity:true}};
  const model=frame?{name:'shell',blend:true,bake:true,textureSize:128}:undefined;
  const read=api=>{
    const calls=[];
    const {sampleSurface,...part}=api.analyticModelPart({analytic,mat,model,res,tag:'leg'},(m,p,n)=>{
      assert.equal(m,mat);
      calls.push([p,n]);
      return {p,n};
    });
    assert.equal(calls[0][0],analytic.center);
    assert.equal(part.maskNames,mat.surfaceState.maskNames);
    return {part,sample:sampleSurface([0,.2,.3],[0,0,1]),calls};
  };
  near(read(A),read(B),'parametric tessellation',0);
}
report();
