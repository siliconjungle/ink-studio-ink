import {numberValue} from './numeric-values.mjs';

export function installDiorama({ink,provide,load}){
  const I=ink('portsky_diorama');
  const values=v=>Array.from(v,numberValue);
  const pack=frame=>({basis:values(frame.basis),scale:frame.scale,offset:values(frame.mesh.position)});
  function solidTransform(value){
    if(value===undefined)return null;
    const fields=['translation','rotation','scale','pivot'];
    if(!value||typeof value!=='object'||Array.isArray(value)||Object.keys(value).some(key=>!fields.includes(key)))
      throw new TypeError('A solid transform supports translation, rotation, scale and pivot');
    const {translation=[0,0,0],rotation=[0,0,0],scale=1,pivot}=value;
    if(typeof scale!=='number'||![translation,rotation,...(pivot===undefined?[]:[pivot])].every(v=>
      Array.isArray(v)&&v.length===3&&Array.from(v).every(n=>typeof n==='number'))||
      !I.valid(translation,rotation,scale,pivot??[0,0,0]))
      throw new RangeError('A transform needs finite XYZ vectors and uniform scale from 0.02 to 20');
    return {translation,rotation,scale,pivot};
  }
  function affine(basis,scale,offset){
    const direction=value=>values(I.direction(values(basis),values(value)));
    const point=value=>values(I.point({basis:values(basis),scale,offset:values(offset)},values(value)));
    const matrix=I.scaled(values(basis),scale);
    return {scale,basis,direction,point,mesh:{matrix:basis.map((v,i)=>numberValue(matrix[i])),position:offset}};
  }
  const unpack=({basis,scale,offset})=>affine(values(basis),numberValue(scale),values(offset));
  function authored(raw,fallback){
    const {translation,rotation,scale,pivot=fallback??[0,0,0]}=solidTransform(raw===undefined?{}:raw);
    return unpack(I.authored(translation,rotation,scale,values(pivot)));
  }
  function reflection(origin,normal){return unpack(I.reflection(values(origin),values(normal)));}
  function inverse(frame){return unpack(I.inverse(pack(frame)));}
  function compose(outer,inner){
    const f=I.compose(pack(outer),pack(inner));
    return affine(values(f.basis),numberValue(f.scale),outer.point(inner.mesh.position));
  }
  function transform(frame){return I.transform(pack(frame));}
  function rest(solid){
    const rigid=authored(solid.transform,solid.at).mesh;
    if(solid.restAffine===undefined)return rigid;
    const a=load('KIT.sceneGraph.transform')(solid.restAffine);
    const f=I.compose({basis:a.matrix,scale:1,offset:a.position},{basis:rigid.matrix,scale:1,offset:rigid.position});
    const position=values(f.offset),matrix=values(f.basis);
    if(!position.every(v=>Number.isFinite(v)&&Math.abs(v)<=1e8))throw new TypeError('Scene hierarchy: invalid position');
    if(!matrix.every(v=>Number.isFinite(v)&&Math.abs(v)<=1e8))throw new TypeError('Scene hierarchy: matrix replaces rotation and scale');
    if(!I.nonsingular(matrix))throw new TypeError('Scene hierarchy: transform is singular or ill-conditioned');
    return Object.freeze({position:Object.freeze(position),matrix:Object.freeze(matrix)});
  }
  function operandFields(solid){
    const need=load('KIT.diorama.kinds')[solid?.kind]?.need??{};
    return I.operands(Object.entries(need).map(([name,type])=>({name,solid:type==='solid'})));
  }
  function* solids(spec,{activeOnly=false}={}){
    function* walk(solid){
      if(!solid||typeof solid!=='object'||Array.isArray(solid))return;
      yield solid;
      for(const key of operandFields(solid))yield* walk(solid[key]);
      if(Array.isArray(solid.modifiers)){
        for(const mod of solid.modifiers)
          if(I.descend(!!mod?.shape,!!activeOnly,mod?.enabled===false))yield* walk(mod.shape);
      }
    }
    if(Array.isArray(spec?.solids))for(const solid of spec.solids)yield* walk(solid);
  }
  function report(list){
    return list.map(p=>I.reportLine(p.level==='error'?'error':'',p.path?''+p.path:'',''+p.problem,p.hint?''+p.hint:'')).join('\n');
  }
  function merge(...layers){
    const keys=new Map(),slots=[],values=[];
    for(const layer of layers){
      if(layer==null)continue;
      for(const key of Reflect.ownKeys(Object(layer))){
        if(!Object.prototype.propertyIsEnumerable.call(layer,key))continue;
        if(!keys.has(key))keys.set(key,keys.size);
        slots.push(keys.get(key));
        values.push(layer[key]);
      }
    }
    const indices=I.merge(slots,keys.size);
    const out={};
    for(const [key,slot] of keys)out[key]=values[indices[slot]];
    return out;
  }
  function styleOf(spec){
    const styles=load('KIT.diorama.styles'),s=spec.style===undefined?'slate':spec.style;
    const base=typeof s==='string'?styles[s]:s?.extends?styles[s.extends]:s;
    if(!base)return null;
    const own=typeof s==='object'?s:{};
    const source=I.paletteSource(!!own.palette,!!spec.palette);
    return {palette:[base,own,spec][source].palette.slice(),roles:merge(base.roles,own.roles,spec.roles),
      finish:merge(base.finish,own.finish,spec.finish)};
  }
  function sceneLook(spec){return styleOf(spec)?.finish.look;}
  function sceneMaterials(spec){
    const {palette,roles}=styleOf(spec);
    return {palette,roles};
  }
  for(const [name,fn] of Object.entries({solidTransform,report,operandFields,solids,sceneLook,sceneMaterials}))
    provide('KIT.diorama.'+name,fn,{partial:['solids','sceneLook','sceneMaterials'].includes(name)});
  for(const [name,fn] of Object.entries({authored,reflection,inverse,affine,compose,transform,rest}))
    provide('KIT.diorama.solidFrames.'+name,fn,{partial:name==='rest'});
}
