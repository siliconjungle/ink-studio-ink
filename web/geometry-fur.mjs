import {point,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const vector=v=>xyz(v).map(numberValue);
const create=(name,material)=>({name,points:[],faces:[],colors:[],partTags:[],skinPoints:[],skinAnchors:[],
  uvs:[],materials:[{name,color:[1,1,1],roughness:1,...material}]});
function append(out,mesh,{root,anchor,tag}){
  for(const v of mesh.vertices){
    out.points.push(vector(v.p));
    out.colors.push(v.share?out.colors.at(-1):vector(v.color));
    out.partTags.push(tag);
    out.skinPoints.push(root);
    out.skinAnchors.push(anchor);
  }
  for(const f of mesh.faces){
    out.faces.push(f.ids);
    out.uvs.push(f.uv.map(({x,y})=>[x,y]));
  }
}

export function modelFur(I){
  let texture;
  function scatter(mesh,surface,density,maxLocks){
    let candidates=[];
    // Stable top-k reduction keeps the earliest candidate for equal
    // priorities while bounding memory independently of the input mesh.
    const retain=()=>I.select(candidates.map(c=>c.priority),maxLocks).map(i=>candidates[i]);
    for(const [index,face] of mesh.faces.entries()){
      const [a,b,c]=face.map(i=>mesh.points[i]);
      const {mid,area,normal}=I.surface(point(a),point(b),point(c));
      const {material}=surface.surfaceAt(...vector(mid));
      if(!material?.fur||!material.r?.length||!numberValue(area))continue;
      const seeds=I.scatter(index,numberValue(area),density,+(material.fur.len||.3));
      for(const seed of seeds){
        const {id,priority,barycentric,u,v}=seed;
        const root=vector(I.root(point(a),point(b),point(c),u,v));
        const {material:source,tag}=surface.surfaceAt(...root);
        if(source?.fur!==material.fur||!maxLocks)continue;
        const anchor={indices:face,barycentric:vector(barycentric)};
        candidates.push({root,anchor,normal,material,tag,id,priority});
      }
      if(candidates.length>2*maxLocks+256)candidates=retain();
    }
    return retain();
  }
  return function groom(mesh,surface,noise,color,{maxLocks=1000,density=20}={}){
    if(!Number.isInteger(maxLocks)||maxLocks<0||maxLocks>6000||!Number.isFinite(density)||density<=0)
      throw Error('Invalid model fur budget');
    const candidates=scatter(mesh,surface,density,maxLocks);
    if(!candidates.length)return [];
    texture??={width:64,height:64,pixels:Uint8Array.from(I.mask())};
    const locks=create('Fur locks');
    const cards=create('Fur cards',{alphaMode:'MASK',alphaCutoff:.48,doubleSided:true,texture});
    for(const candidate of candidates){
      const {id,root,normal,material}=candidate,fur=material.fur,len=+(fur.len||.3);
      const settings={len,lay:+(fur.lay??.5),droop:+(fur.droop??.35),clump:+(fur.clump??.6),
        comb:point(fur.comb||[0,-1,0])};
      const samples=I.probes(point(root),len).map(p=>+noise(...vector(p)));
      const ramp=material.r,base=color(ramp[I.base(ramp.length)]);
      const {rim,index}=I.tip(id,normal,!!fur.rim,fur.rim?.length??0);
      const end=color(rim?fur.rim[index]:ramp.at(-1));
      const output=I.groom({id,root:point(root),normal,...settings,noise:point(samples),
        base:point(base),end:point(end),rim,wide:!!fur.w},locks.points.length,cards.points.length);
      append(locks,output.locks,candidate);
      append(cards,output.cards,candidate);
    }
    return [locks,cards].filter(part=>part.faces.length);
  };
}
