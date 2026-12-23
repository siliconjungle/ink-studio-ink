import {all,check,fields,integer,label,list,select} from './portgraph-abi.mjs';

const field='ink-studio/grid-field',points='ink-studio/point-buffer';
const finite=Number.isFinite;
const vec=(v,n)=>Array.isArray(v)&&v.length===n&&all(v,finite);
const coordinate=x=>finite(x)&&x>=-1e6&&x<=1e6;
const validShape=s=>Array.isArray(s)&&integer(s.length,1,3)&&all(s,n=>integer(n,1,2097152));
const f64=a=>Float64Array.from(a);
const f32=a=>Float32Array.from(a);
const u32=a=>Uint32Array.from(a);
const bytes=a=>a instanceof Uint8Array||a instanceof Uint8ClampedArray;
const defaults=()=>[{name:'default',rgb:[.7,.7,.7]}];

export function geometryOutputs(K){
  function validateGrid(v,message='Invalid simulation gridField output'){
    const {shape,origin,spacing,components,data}=v??{};
    check(v?.format===field&&v.version===1&&validShape(shape)&&integer(components,1,4)&&
      vec(origin,shape.length)&&vec(spacing,shape.length)&&spacing.every(n=>n>0)&&integer(data?.length,0,2097152)&&
      data.length===K.dimensions(shape.length,shape[0],shape[1]??1,shape[2]??1,components,0).count&&
      all(data,finite)&&label(v.unit)&&label(v.frame),message);
  }
  function outputField({source,options:o={}}){
    check(fields(o,['path','shape','origin','spacing','components','unit','frame']),'Invalid simulation field options');
    const raw=select(source,o.path);
    const image=Number.isSafeInteger(raw.width)&&Number.isSafeInteger(raw.height)&&raw.shape===undefined;
    const shape=o.shape??raw.shape??(image?[raw.width,raw.height]:undefined);
    check(Array.isArray(shape),'Simulation field needs an explicit regular grid shape');
    const message='Expected a finite regular grid with one to four components and matching data';
    check(validShape(shape),message);
    const data=raw.data??raw.values??raw;
    const components=o.components??raw.components??raw.channels??(image?K.channels(Number(data.length),raw.width,raw.height):1);
    check(integer(components,1,4),message);
    const fallback=K.fieldDefaults(image);
    const init=K.dimensions(shape.length,shape[0],shape[1]??1,shape[2]??1,components,fallback.origin);
    const origin=o.origin??raw.origin??init.origin,spacing=o.spacing??raw.spacing??init.spacing;
    const value={format:field,version:1,shape,components,origin,spacing,unit:o.unit??raw.unit??'1',frame:o.frame??raw.frame??fallback.frame,data};
    validateGrid(value,message);
    return {value:{...value,shape:shape.slice(),origin:origin.slice(),spacing:spacing.slice(),data:f64(data)}};
  }
  function layout(v,o,extra){
    validateGrid(v);
    check(fields(o,['axis','index','component',...extra]),'Invalid field slice options');
    const {shape,components:lanes}=v,n=shape.length;
    const {axis=n===3?'z':undefined,index:at=0,component}=o;
    const direction=['x','y','z'].indexOf(axis);
    check((n===3?direction>=0&&typeof at==='number'&&K.index(at,shape[direction]):axis===undefined&&at===0)&&
      (component===undefined||typeof component==='number'&&K.index(component,lanes)),
      'Field slice is outside the grid or component range');
    const [x,y=1,z=1]=shape;
    const {width,height,channels,offset,column,row,...plan}=K.slice({x,y,z,n,axis:direction,at,lanes,channel:component??-1});
    return {axis,at,...plan,grid:{width,height,channels,offset,column,row}};
  }
  function fieldRaster({source,options={}}){
    const {share=false}=options;
    check(typeof share==='boolean','Field slice share must be a boolean');
    const {axis,at,grid,u,v,total,contiguous}=layout(source,options,['share']);
    const axes=v<0?[u]:[u,v],{width,height,channels,offset}=grid;
    const borrowed=share&&contiguous&&source.data instanceof Float64Array;
    const data=borrowed?source.data.subarray(offset,offset+total):f64(K.plane(source.data,grid));
    return {value:{width,height,channels,data},report:{axes,origin:axes.map(i=>source.origin[i]),
      spacing:axes.map(i=>source.spacing[i]),unit:source.unit,frame:source.frame,...(share&&{borrowed}),
      ...(axis!==undefined&&{axis,index:at})}};
  }
  function fieldMesh({source,options={}}){
    const {grid,u,v}=layout(source,options,['heightScale','heightOffset']);
    const {heightScale:scale=1,heightOffset:bias=0}=options;
    check(grid.channels===1&&grid.width>=2&&grid.height>=2&&grid.width*grid.height<=250000&&finite(scale)&&finite(bias),
      'Field surface needs a scalar plane, finite height settings and at least a two-by-two grid');
    const result=K.surface(source.data,grid,{ox:source.origin[u],oy:source.origin[v],
      sx:source.spacing[u],sy:source.spacing[v],scale,bias});
    return {value:indexed(result)};
  }
  function validatePoints(v){
    const {positions:p,velocities:m,velocityValid:flags,ids,count:n}=v??{};
    check(v?.format===points&&v.version===1&&integer(n,0,250000)&&p?.length===n*3&&all(p,finite)&&label(v.frame)&&label(v.unit)&&
      (ids===undefined||Array.isArray(ids)&&ids.length===n&&all(ids,x=>label(x)||Number.isSafeInteger(x))&&new Set(ids).size===n)&&
      (m===undefined?flags===undefined:m?.length===n*3&&all(m,finite)&&(flags===undefined||flags?.length===n&&all(flags,x=>x===0||x===1))),
      'Invalid simulation pointBuffer output');
  }
  function outputPoints({source,options:o={}}){
    check(fields(o,['path','unit','frame']),'Invalid simulation point buffer options');
    const data=select(source,o.path),packed=list(data)&&(!Array.isArray(data)||typeof data[0]==='number');
    let {positions,velocities,velocityValid,ids}=data;
    if(packed)positions=data;
    if(Array.isArray(data)&&!packed){
      check(data.length<=250000,'Simulation point buffer exceeds its point budget');
      const xyz=v=>{
        check(list(v)&&[2,3].includes(v.length)&&all(v,finite),'A point needs finite XY or XYZ coordinates');
        return v;
      };
      const pos=[],motion=[];
      for(const row of data){
        pos.push(xyz(row?.point??row?.position??row));
        motion.push(row?.velocity===undefined?[]:xyz(row.velocity));
      }
      const out=K.pack(pos,motion);
      positions=out.positions;
      if(out.moving){velocities=out.velocities;velocityValid=out.flags;}
      if(data.some(row=>row?.id!==undefined))ids=data.map((row,i)=>row?.id??i);
    }
    const value={format:points,version:1,count:K.pointCount(Number(positions?.length)),positions,
      unit:o.unit??data.unit??'world',frame:o.frame??data.frame??'world',...(ids!==undefined&&{ids}),
      ...(velocities!==undefined&&{velocities}),...(velocityValid!==undefined&&{velocityValid})};
    validatePoints(value);
    return {value:{...value,positions:f64(positions),...(ids!==undefined&&{ids:ids.slice()}),
      ...(velocities!==undefined&&{velocities:f64(velocities)}),...(velocityValid!==undefined&&{velocityValid:Uint8Array.from(velocityValid)})}};
  }
  function pointRecords({source}){
    validatePoints(source);
    const {count,positions,velocities,velocityValid,ids}=source;
    const rows=K.unpack(count,positions,velocities??[],velocityValid??[]);
    return {value:rows.map(({point,velocity,moving},i)=>({id:ids?.[i]??i,point,...(moving&&{velocity})}))};
  }
  function outputRaster({source,options={}}){
    check(fields(options,['path']),'Invalid simulation raster output options');
    const {width,height,data,colorSpace,channels}=select(source,options.path);
    const error='Invalid simulation raster output';
    check(Number.isSafeInteger(width)&&width>0&&Number.isSafeInteger(height)&&height>0&&Number.isSafeInteger(width*height)&&list(data),error);
    const n=channels??K.channels(data.length,width,height);
    check(integer(n,1,4)&&data.length===width*height*n&&(bytes(data)||all(data,finite)),error);
    check(data.length<=16777216,'Simulation raster exceeds its sample budget');
    return {value:{width,height,channels:n,data:data.slice(),...(colorSpace!==undefined&&{colorSpace})}};
  }
  function color(rgb){
    if(typeof rgb==='string'&&/^#[0-9a-f]{6}$/i.test(rgb))return K.rgb(parseInt(rgb.slice(1),16));
    if(vec(rgb,3)&&rgb.every(n=>n>=0&&n<=1))return rgb.slice();
    throw new TypeError('Expected an RGB color in #rrggbb or normalized channels');
  }
  function indexed(raw){
    const indices=raw?.tri??raw?.indices??raw?.triangles,positions=raw?.pos??raw?.positions??(indices&&raw?.points);
    const nested=Array.isArray(raw?.points?.[0]);
    const faces=raw?.faces;
    const counts=K.meshCounts(Number(positions?.length),Number(indices?.length));
    const vertices=nested?raw.points.length:counts.vertices;
    const triangles=faces==null?counts.faces:faces.length;
    const face=row=>list(row)&&integer(row.length,3,64)&&new Set(row).size===row.length&&
      row.every(i=>integer(i,0,vertices-1));
    const bounded=()=>{throw new RangeError('Expected a bounded indexed mesh');};
    if(!integer(vertices,1,250000)||!integer(triangles,0,500000)||
      !(nested?raw.points.every(v=>vec(v,3)):all(positions,finite)))bounded();
    if(faces!=null){
      if(!Array.isArray(faces)||!faces.every(face))bounded();
    }else{
      if(!all(indices,i=>integer(i,0,vertices-1)))bounded();
      for(let i=0;i<indices.length;i+=3)if(indices[i]===indices[i+1]||indices[i+1]===indices[i+2]||indices[i]===indices[i+2])bounded();
    }
    if(!triangles||faces?.some(f=>f.length!==3)||!(nested?raw.points.every(row=>all(row,coordinate)):all(positions,coordinate)))
      throw new RangeError('Expected finite XYZ triangle geometry');
    const {vcol,tmat,mats,uvs,normals}=raw,materials=mats??defaults();
    const optional=(v,n,valid)=>v==null||v.length===n&&all(v,valid);
    if(!Array.isArray(materials)||!integer(materials.length,1,65535)||!all(materials,m=>typeof m?.name==='string')||
      !optional(tmat,triangles,n=>integer(n,0,materials.length-1))||!optional(vcol,vertices*3,n=>finite(n)&&n>=0&&n<=1)||
      !optional(uvs,vertices*2,coordinate)||!optional(normals,vertices*3,coordinate))
      throw new RangeError('Invalid mesh material, color, normal or UV buffer');
    return {pos:f32(nested?K.flatten(raw.points):positions),tri:u32(faces?K.flatten(faces):indices),
      vcol:vcol?f32(vcol):null,tmat:tmat?Uint16Array.from(tmat):new Uint16Array(triangles),
      mats:materials.map(({name,rgb})=>({name,rgb:color(rgb)})),...(uvs&&{uvs:f32(uvs)}),...(normals&&{normals:f32(normals)})};
  }
  function outputMesh({source,options={}}){
    check(fields(options,['path']),'Invalid simulation mesh output options');
    return {value:indexed(select(source,options.path))};
  }
  return {'sim.outputField':outputField,'sim.fieldRaster':fieldRaster,'sim.fieldMesh':fieldMesh,
    'sim.outputPoints':outputPoints,'sim.pointRecords':pointRecords,'sim.outputRaster':outputRaster,
    'sim.outputMesh':outputMesh};
}
