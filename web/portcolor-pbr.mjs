import {numberValue} from './numeric-values.mjs';
const numbers=row=>row.map(numberValue);

export function tables(I){
  function rampTable(plan){
    const rows=[],indices=[],bands=[];
    for(const material of plan.materials){
      const pair=[];
      for(const pass of I.ramp_passes()){
        const ramp=pass?material.highlightRamp:material.diffuseRamp;
        if(!ramp){pair.push(0);continue;}
        const [index,...header]=numbers(I.header(rows.length,ramp.positions.length,ramp.interpolation??'',
          +material.rampStrength,+material.wrap,pass));
        pair.push(index);
        rows.push(...header);
        for(const at of ramp.positions){
          const tint=Array.from(ramp.tint(at));
          rows.push(...numbers(I.stop(tint,at,ramp.amount?.(at)??-1)));
        }
      }
      indices.push(pair);
      bands.push(material.readBand?.pack(rows)??0);
    }
    return {rows:Float32Array.from(rows),indices,bands};
  }
  function uniforms(plan,ramps=rampTable(plan)){
    const {materials,lights,projections,environment,exposure}=plan;
    function table(rows,max,stride,encode){
      const data=new Float32Array(max*stride);
      rows.forEach((row,i)=>data.set(numbers(encode(row,i)),i*stride));
      return data;
    }
    return {
      u_pbrLights:lights.length,u_pbrProjections:projections.length,
      u_pbrBands:Int32Array.from({length:16},(_,i)=>ramps.bands?.[i]??0),
      u_pbrMaterial:table(materials,16,20,(m,i)=>I.material({...m,base:m.base??[]},ramps.indices[i])),
      u_pbrLight:table(lights,4,8,l=>I.light(l.direction,l.rampIntensity,l.color)),
      u_pbrProjection:table(projections,8,28,p=>I.projection({...p,base:p.base??[],emission:p.emission??[]})),
      u_pbrSky:numbers(I.sky(environment.sky,environment.intensity)),
      u_pbrHorizon:numbers(I.sky(environment.horizon,exposure)),
      u_pbrGround:environment.ground
    };
  }
  function pack(shadows,offset){
    const u_pbrShadow=new Float32Array(64),u_pbrShadowRamp=new Float32Array(16);
    if(!shadows)return {rows:new Float32Array(0),uniforms:{u_pbrShadow}};
    const {depths,ramp,strength}=shadows;
    const layout=I.layout(Array.from(depths,d=>d?.map.length??0),Array.from(depths,d=>d?.curveDepth?.size??0),+offset);
    const rows=new Float32Array(layout.size);
    for(const [i,d] of depths.entries()){
      if(!d)continue;
      const {start,pointer,data,table}=layout.blocks[i];
      rows.set(d.map,start);
      if(table){
        let index=0;
        for(const [entry,layers] of d.curveDepth){
          const [at,address]=I.layer(data,index++,+offset);
          rows[pointer+entry]=address;
          for(const [k,{range,opacity}] of layers.entries()){
            rows[at+k*2]=range[1];
            rows[at+k*2+1]=opacity;
          }
        }
      }
      u_pbrShadow.set(numbers(I.shadow(d,+offset,start,table)),i*16);
    }
    if(ramp)u_pbrShadowRamp.set(ramp);
    return {rows,uniforms:{u_pbrShadow,u_pbrShadowRamp,u_pbrShadowRampCount:ramp?.length??0,u_pbrShadowStrength:strength}};
  }
  return {rampTable,uniforms,'shadows.pack':pack};
}

export function splats(I,spanShape){
  function splatNormal(world,i,frame,M){
    if(frame.normal)return frame.normal;
    const captured=world.gaussianHarmonics?.normals?.subarray(i*3,i*3+3);
    if(captured?.some(Boolean))return numbers(I.unit(Array.from(frame.worldNormal(Array.from(captured)))));
    const q=i*16;
    let matrix=numbers(I.matrix(...[4,5,6,8,9,10].map(k=>+world.data[q+k])));
    const basis=frame.basis().covariance;
    if(basis)matrix=M.mul(M.mul(basis,matrix),M.tr(basis));
    const a=numbers(I.regularize(Array.from(matrix)));
    if(!a.length||!I.invertible(M.det(a)))return [0,0,0];
    const inverse=M.inv(a);
    let normal=numbers(I.longest(Array.from(inverse)));
    for(const step of I.iterations())normal=numbers(I.unit(Array.from(M.app(inverse,normal))));
    return normal;
  }
  function restTransform(world,i,frame){
    const q=i*16,at=frame.position();
    const stored=world.curveRest?.[q+3]&&world.curveRest.subarray(q,q+16);
    const shape=stored&&spanShape(world.data,q,1);
    const rest=shape?stored.subarray(0,3):frame.rest;
    if(rest.length!==3)return;
    let columns;
    if(shape){
      const authored=world.curveStations?.subarray(i*7+4,i*7+7);
      const mapped=I.curve_offsets(Array.from(stored),shape.axis,Array.from(authored??[]),shape.half,shape.radius,Array.from(at));
      // Studio's typed-array map rounds every result to the curve storage precision.
      columns=mapped.map(row=>Array.from(stored.constructor.from(numbers(row))));
    }else{
      const map=frame.localOffset;
      columns=[...I.axes(),at].map(axis=>Array.from(map(...axis)));
    }
    const result=I.affine(Array.from(rest),columns);
    if(result.length)return result.map(numbers);
  }
  function restTable(world,plan,frameAt,materialAt){
    const transforms=[];
    let offsets;
    if(plan.hasBands)for(let i=0;i<world.count;i++){
      if(!plan.materials[numberValue(I.material_index(+materialAt(i)))]?.readBand)continue;
      const affine=restTransform(world,i,frameAt(i));
      if(!affine)continue;
      offsets??=new Float32Array(world.count*4);
      const [slot,address]=I.slot(world.count,i,transforms.length);
      offsets[slot]=address;
      for(const row of affine)transforms.push(...row);
    }
    return {offsets,transforms};
  }
  return {splatNormal,restTransform,restTable};
}

export function installPbr({ink,provide,load}){
  const spanShape=(...args)=>load('KIT.curveSplats.renderKernel.spanShape')(...args);
  const api={...tables(ink('portcolor_pbr')),...splats(ink('portcolor_rest'),spanShape)};
  for(const [name,fn] of Object.entries(api))provide('KIT.pbr.'+name,fn);
}
