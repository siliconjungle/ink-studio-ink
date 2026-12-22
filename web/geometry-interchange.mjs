import {numberValue} from './numeric-values.mjs';
import {point,xyz} from './geometry-values.mjs';

const array=p=>xyz(p).map(numberValue);
const material=({name,rgb})=>({name,rgb:array(rgb)});
function tokens(text){
  const rows=[];
  for(const line of text.split('\n')){
    const [op,...args]=line.trim().split(/\s+/);
    if(!['v','vt','vn','f','newmtl','usemtl','Kd'].includes(op))continue;
    const name=op==='usemtl'||op==='newmtl'?args.join(' '):'';
    const codes=Array.from({length:name.length},(_,i)=>name.charCodeAt(i));
    const corners=op!=='f'?[]:args.map(s=>{
      const fields=s.split('/');
      return {vertex:parseInt(fields[0],10),uv:parseInt(fields[1],10),normal:parseInt(fields[2],10)};
    });
    rows.push({op,name,codes,corners,numbers:op==='v'||op==='vt'||op==='vn'||op==='Kd'?args.map(Number):[]});
  }
  return rows;
}

export function wavefront(I,mesh){
  function mtl(text){
    return Object.fromEntries(I.mtl(tokens(text)).map(({name,rgb})=>[name,array(rgb)]));
  }
  function obj(text,materialText,{attributes=false}={}){
    const library=materialText?I.mtl(tokens(materialText)):[];
    const {data,materials,triangles,error}=I.obj(tokens(text),library,!!attributes);
    if(error===1)throw Error('Profile has no area');
    if(error)throw Error('Profile is not simple or cannot be triangulated');
    const faces=[],ids=[],uvFaces=[],normalFaces=[];
    const uv=data.uv.map(({x,y})=>[numberValue(x),numberValue(y)]),normals=data.normals.map(array);
    for(const triangle of triangles){
      ids.push(triangle.material);
      for(const c of triangle.corners)faces.push(c.vertex);
      if(attributes){
        uvFaces.push(triangle.corners.map(c=>uv[c.uv]));
        normalFaces.push(triangle.corners.map(c=>normals[c.normal]));
      }
    }
    const out=mesh.make(data.points.flatMap(array),faces,data.colors.length?data.colors.flatMap(array):null,
      ids,materials.map(material));
    if(attributes&&faces.length){
      if(uvFaces.every(face=>face.every(Boolean)))out.uvs=uvFaces;
      else if(uvFaces.some(face=>face.some(Boolean)))out.uvFaces=uvFaces.map(face=>face.every(Boolean)?face:null);
      if(normalFaces.every(face=>face.every(Boolean)))out.cornerNormals=normalFaces;
    }
    return out;
  }
  function toObj(input){
    const out=[],format=n=>Number(n.toFixed(5));
    for(let i=0;i<input.pos.length;i+=3){
      const row=Array.from(input.pos.slice(i,i+3),format);
      if(input.vcol)row.push(...Array.from(input.vcol.slice(i,i+3),format));
      out.push('v '+row.join(' '));
    }
    for(const {announce,material,corners} of I.faceLines(input.tri,input.tmat)){
      if(announce)out.push('usemtl '+input.mats[material].name);
      out.push('f '+corners.join(' '));
    }
    return out.join('\n')+'\n';
  }
  return {mtl,obj,toObj};
}

function bytes(value){
  if(value instanceof Uint8Array)return value;
  return new Uint8Array(value.buffer||value,value.byteOffset||0,value.byteLength);
}
function decode(uri){
  const data=atob(uri.slice(uri.indexOf(',')+1));
  return Uint8Array.from(data,c=>c.charCodeAt(0));
}
function binary(I,input){
  const u=bytes(input),reader=new DataView(u.buffer,u.byteOffset,u.byteLength);
  if(!I.validHeader(reader.getUint32(0,true)))throw Error('not a GLB file');
  let json=null,pos=12;
  const bins=[];
  while(pos+8<=u.byteLength){
    const {start,end,kind}=I.chunk(pos,reader.getUint32(pos,true),reader.getUint32(pos+4,true));
    const data=u.subarray(start,end);
    if(kind===1)json=JSON.parse(new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(data));
    if(kind===2)bins.push(data);
    pos=end;
  }
  return {json,bins};
}
function reader(I,g,bins){
  const buffers=(g.buffers||[]).map((b,i)=>bins?.[i]?bytes(bins[i]):
    b.uri?.startsWith('data:')?decode(b.uri):null);
  return index=>{
    const entry=g.accessors[index],view=g.bufferViews[entry.bufferView],u=buffers[view.buffer];
    if(!u)throw Error('glTF: buffer '+view.buffer+' was not given');
    const a=I.accessor(entry.componentType,entry.type,!!entry.normalized,view.byteStride||0);
    if(!a.method)throw TypeError('Invalid glTF component type');
    const data=new DataView(u.buffer,u.byteOffset+(view.byteOffset||0)+(entry.byteOffset||0));
    return {n:entry.count,w:a.width,ints:a.integers,top:a.top,
      get:(i,c)=>data[a.method](i*a.stride+c*a.size,true)*a.scale};
  };
}
const layout=(I,set)=>typeof set==='number'&&I.validLayout(set);
const byName=(a,b)=>a.name<b.name?-1:a.name>b.name?1:0;
function bindings(I,value){
  if(value===undefined)return [];
  const invalid=()=>{throw TypeError('Material UV bindings need named channels and UV sets from 0 to 31');};
  if(!value||Object.getPrototypeOf(value)!==Object.prototype)invalid();
  const rows=[];
  for(const [name,set] of Object.entries(value)){
    if(!layout(I,set)||!I.binding(name,/^mask\/[a-z0-9][a-z0-9_-]{0,63}$/.test(name)))invalid();
    rows.push({name,layout:set});
  }
  return rows.sort(byName);
}
function texCoords(attribute,indices,base,n){
  if(attribute&&(attribute.n!==n||attribute.w!==2))throw TypeError('glTF UVs must match the primitive vertex count');
  const rows=[];
  for(let i=0;i<indices.length;i+=3){
    rows.push(attribute?indices.slice(i,i+3).map(k=>[attribute.get(k-base,0),attribute.get(k-base,1)]):null);
  }
  return rows;
}
function uvRegistry(I,g,accessor){
  const coordinates=new Map(),channels=new Map(),textures=new Map(),metadata=new Set();
  function add(table,name,set){
    if(!table.has(name))table.set(name,new Set());
    table.get(name).add(set);
  }
  function register(source,part,indices,start,base,count){
    const info=source.extras?.inkStudioMaterialUV,attrs=part.attributes;
    if(info&&info.version!==1)throw TypeError('Unsupported Ink material UV version');
    const padding=info?.paddingSets??[];
    if(!Array.isArray(padding)||padding.some(set=>!set||!layout(I,set)||attrs['TEXCOORD_'+set]!==attrs.TEXCOORD_0))
      throw TypeError('Invalid GLB UV padding sets');
    for(const [key,index] of Object.entries(attrs)){
      const match=/^TEXCOORD_(0|[1-9]\d*)$/.exec(key);
      if(!match)continue;
      const set=Number(match[1]);
      if(!layout(I,set)||padding.includes(set))continue;
      if(!coordinates.has(set))coordinates.set(set,[]);
      const dst=coordinates.get(set);
      for(const [i,values] of texCoords(accessor(index),indices,base,count).entries())dst[start+i]=values;
    }
    const explicit=bindings(I,info?.bindings);
    for(const {name,layout:set} of explicit){
      metadata.add(name);
      add(channels,name,set);
    }
    const mat=g.materials?.[part.material],pbr=mat?.pbrMetallicRoughness;
    for(const [name,ref] of [['pigment',pbr?.baseColorTexture],['normal',mat?.normalTexture],
      ['metallicRoughness',pbr?.metallicRoughnessTexture],['emission',mat?.emissiveTexture]]){
      if(!ref)continue;
      const set=ref.extensions?.KHR_texture_transform?.texCoord??ref.texCoord??0;
      if(info&&I.resolveUV(explicit,name)!==set)throw RangeError('GLB texture conflicts with its Ink material UV binding');
      add(textures,name,set);
      if(!info)add(channels,name,set);
    }
  }
  const choices=table=>Array.from(table,([name,sets])=>({name,sets:[...sets],metadata:metadata.has(name)}));
  function apply(out,size){
    out.uvSets=Object.fromEntries(Array.from(coordinates,([set,rows])=>
      [set,Array.from({length:size},(_,i)=>rows[i]??null)]));
    const rows=choices(channels),assignments=I.assignments(rows);
    const conflicts=I.conflicts(rows,choices(textures),assignments);
    if(assignments.length){
      const raw=Object.fromEntries(assignments.map(x=>[x.name,x.layout]));
      out.uvBindings=Object.freeze(Object.fromEntries(bindings(I,raw).map(x=>[x.name,x.layout])));
    }
    if(conflicts.length)out.uvBindingConflicts=conflicts.map(({name,sets})=>({channel:name,uvSets:sets}));
  }
  return {register,apply};
}

export function interchange(I,mesh){
  function gltf(json,bins,{visitNode,visitPrimitive,attributes=false,uvSet=0,allUVSets=false}={}){
    if(attributes&&!layout(I,uvSet))throw RangeError('glTF UV set must be an integer from 0 to 31');
    const g=typeof json==='string'?JSON.parse(json):json,accessor=reader(I,g,bins),registry=uvRegistry(I,g,accessor);
    const points=[],colors=[],faces=[],ids=[],uvs=[],tints=[];
    const mats=[{name:'default',rgb:[.7,.7,.7]}],materialMap=new Map();
    let colored=false,skipped=0;
    function materialId(i){
      if(i===undefined)return 0;
      if(!materialMap.has(i)){
        const src=g.materials[i],color=src.pbrMetallicRoughness?.baseColorFactor||[.7,.7,.7];
        materialMap.set(i,mats.length);
        mats.push({name:src.name||'material '+i,rgb:array(I.baseColor(point(color)))});
      }
      return materialMap.get(i);
    }
    function primitive(part,node,source,matrix){
      if(part.mode!==undefined&&part.mode!==4){skipped++;return;}
      const attrs=part.attributes,positions=accessor(attrs.POSITION);
      const t=attrs.COLOR_0===undefined?null:accessor(attrs.COLOR_0);
      const base=points.length/3,first=ids.length,mi=materialId(part.material);
      const p=[],c=[];
      for(let i=0;i<positions.n;i++){
        p.push({x:positions.get(i,0),y:positions.get(i,1),z:positions.get(i,2)});
        if(t){
          const k=t.ints?1/t.top:1;
          const color=[t.get(i,0)*k,t.get(i,1)*k,t.get(i,2)*k];
          c.push(point(color));
          if(attributes&&(t.w===3||t.w===4)){
            if(t.w===4)color.push(t.get(i,3)*k);
            tints[base+i]=color;
          }
          colored=true;
        }
      }
      const data=part.indices===undefined?null:accessor(part.indices);
      const indices=data?Array.from({length:data.n},(_,i)=>data.get(i,0)):[];
      const transformed=I.primitive(matrix,p,c,point(mats[mi].rgb),part.material!==undefined,!!data,indices,base);
      for(const v of transformed.points)points.push(...array(v));
      for(const v of transformed.colors)colors.push(...array(v));
      for(const [i,index] of transformed.indices.entries()){
        faces.push(index);
        if(i%3===0)ids.push(mi);
      }
      if(visitPrimitive)visitPrimitive(part,{node,firstVertex:base,vertexCount:positions.n,
        firstFace:first,faceCount:ids.length-first,accessor,matrix:matrix.slice()});
      if(allUVSets)registry.register(source,part,transformed.indices,first,base,positions.n);
      if(attributes){
        const key=attrs['TEXCOORD_'+uvSet];
        const rows=texCoords(key===undefined?null:accessor(key),transformed.indices,base,positions.n);
        for(const row of rows)uvs.push(row);
      }
    }
    const transforms=mesh.gltfTransforms;
    function walk(id,parent){
      const node=g.nodes[id],matrix=transforms.mul(parent,transforms.trs(node));
      if(visitNode&&node.name!==undefined)visitNode(node.name,matrix.slice());
      if(node.mesh!==undefined){
        const source=g.meshes[node.mesh];
        for(const part of source.primitives)primitive(part,node,source,matrix);
      }
      for(const child of node.children||[])walk(child,matrix);
    }
    const roots=g.scenes?.length?g.scenes[g.scene||0].nodes:I.roots((g.nodes||[]).map(n=>n.children||[]));
    const identity=transforms.trs({});
    for(const id of roots)walk(id,identity);
    const out=mesh.make(points,faces,colored?colors:null,ids,mats);
    if(tints.length)out.vertexTints=Array.from({length:points.length/3},(_,i)=>tints[i]??null);
    if(attributes&&uvs.some(Boolean))out[uvs.every(Boolean)?'uvs':'uvFaces']=uvs;
    if(allUVSets)registry.apply(out,ids.length);
    out.skipped=skipped;
    return out;
  }
  const glbParts=bytes=>binary(I,bytes);
  function glb(bytes,options){
    const {json,bins}=glbParts(bytes);
    return gltf(json,bins,options);
  }
  return {...wavefront(I,mesh),gltf,glbParts,glb};
}
