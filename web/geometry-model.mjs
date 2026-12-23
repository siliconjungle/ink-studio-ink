import {point,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const row=ids=>Array.from(ids);
const vector=p=>xyz(p).map(numberValue);
const identity=[[1,0,0],[0,1,0],[0,0,1]];

// Bone IDs can be arbitrary JS keys, including objects. Intern within one
// operation and restore the same keys when the numeric kernel returns.
function keys(){
  const ids=new Map(),values=[];
  function id(key){
    if(!ids.has(key)){
      ids.set(key,ids.size);
      values.push(key===0?0:key);
    }
    return ids.get(key);
  }
  return {id,
    pack:bones=>Array.from(bones,([key,weight])=>({key:id(key),weight:+weight})),
    unpack:bones=>bones.map(({key,weight})=>[values[key],numberValue(weight)])};
}

export function modelParts(skin,guides,parts){
  function interpolate(weights,anchor){
    const bones=keys();
    const sources=Array.from(anchor.indices,(i,j)=>({bones:bones.pack(weights[i]),gain:+anchor.barycentric[j]}));
    return bones.unpack(skin.mix(sources));
  }
  function blend(mesh,weights,zones,passes){
    if(!Number.isInteger(passes)||passes<0||passes>20)throw Error('Skin seam passes must be between zero and twenty');
    if(!passes||!zones.length)return weights;
    const bones=keys(),tags=keys();
    const id=tag=>tags.id(Number.isNaN(tag)?Symbol():tag);
    const input={points:mesh.points.map(point),faces:mesh.faces.map(row),tags:mesh.points.map((_,i)=>id(mesh.partTags[i])),
      zones:zones.map(z=>({a:id(z.a),b:id(z.b),center:point(z.center),radius:+z.radius}))};
    const result=skin.blend(input,weights.map(bones.pack),passes);
    const out=weights.slice();
    for(const [i,changed] of result.changed.entries())if(changed)out[i]=bones.unpack(result.weights[i]);
    return out;
  }
  function guideModelTopology(input,steps){
    const sections=Array.from(steps,({center,radius,axis})=>({
      center:point(center),radius:+radius,axis:point(axis||[0,0,0]),slice:!!axis}));
    const {extra,faces,locked}=guides.topology(input.points.map(point),input.faces.map(row),sections);
    return {points:input.points.concat(extra.map(vector)),
      faces:sections.some(s=>s.slice)?faces.map(f=>f.original?input.faces[f.original-1]:f.ids):input.faces,
      locked};
  }
  function analyticModelPart({analytic:shape,mat,tag,res,model},sample){
    const {center,frame=identity}=shape;
    const basis={x:point(frame[0]),y:point(frame[1]),z:point(frame[2])};
    const part=parts.analytic({center:point(center),frame:basis,torus:shape.kind==='torus',res:+res,
      radii:point(shape.radii??[0,0,0]),major:+shape.major,minor:+shape.minor});
    const points=part.points.map(vector),faces=part.faces.map(f=>f.ids);
    const uvs=part.faces.map(f=>f.uv.map(({x,y})=>[x,y]));
    const state=mat.surfaceState;
    return {...(state?.maskNames?.length&&{maskNames:state.maskNames}),...(state?.hasOpacity&&{paintedOpacity:true}),
      name:model?.name||[tag,shape.kind].filter(Boolean).join(' '),points,faces,uvs,closed:true,
      rigidPart:model?.blend!==true,bakeUVs:model?.bake===true,textureSize:model?.textureSize,
      materials:[sample(mat,center,[0,1,0])],sampleSurface:(p,n)=>sample(mat,p,n),partTags:points.map(()=>tag)};
  }
  return {modelSkin:{blend,interpolate},guideModelTopology,analyticModelPart};
}
