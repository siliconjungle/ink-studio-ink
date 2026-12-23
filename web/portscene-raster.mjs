import {poseTrack} from './portscene-track.mjs';
import {make} from './portscene-schema.mjs';
import {point as vec,xyz as unpack} from './geometry-values.mjs';

export function raster(I,{load},{A,color,integer,range,vector,record,list,types}) {
  const service=name=>load('KIT.procedural.'+name);
  const valid=types.raster;
  function pixels(width, height, max = 1048576) {
    if (!integer(width, 1, 4096) || !integer(height, 1, 4096) || I.countFor(width,height) > max)
      throw new RangeError('3D graph image exceeds its pixel budget');
    return I.countFor(width,height);
  }


  const orient = {x:true,y:true,z:true};

  function meshVolume(slices, { pixelSize = .05, spacing = typeof pixelSize === 'number' ? pixelSize : pixelSize?.[0], center = [0, 0, 0], axis = 'z', alphaThreshold = 128,
    channel = 'alpha', edgeColor, extrude = false } = {}) {
    const { width, height } = slices?.[0] ?? {}, count = slices?.length;
    const size = typeof pixelSize === 'number' ? [pixelSize, pixelSize] : pixelSize;
    if (!Array.isArray(slices) || !integer(count, 1, 256) || !integer(width, 1, 1024) || !integer(height, 1, 1024) ||
        I.countFor(I.countFor(width,height),count) > 131072 || !Array.from(slices).every(image => image?.width === width && image?.height === height && valid(image)) ||
        !vector(size, 2) || size.some(n => !range(n, 1e-5, 1e3)) || !range(spacing, 1e-5, 1e3) || !vector(center, 3) ||
        !Object.hasOwn(orient, axis) || !integer(alphaThreshold, 1, 255))
      throw new RangeError('Slice mesh needs aligned rasters within its voxel budget, positive spacing and a valid axis');
    const rgba=slices.map(service('raster.rgba')).map(row=>row.data);
    const mask=slices.map(slice=>service('raster.channel')(slice,{channel}).data);
    const edge=edgeColor===undefined?null:color(edgeColor);
    const output=I.volumeMesh({width,height,depth:count,threshold:alphaThreshold,mask,rgba,
      spacing:vec([...size,spacing]),center:vec(center),axis:String(axis),
      tinted:!!edge,edge:vec(edge??[0,0,0]),front:!!extrude});
    if(output.error)throw new RangeError(output.error);
    const materials=output.colors.map(rgb=>({name:'cell-'+unpack(I.volumeBytes(rgb)).join(','),rgb:unpack(rgb)}));
    function mesh({vertices,indices,materials:slots}){
      const pos=[],uv=[];
      for(const {p,u,v} of vertices){
        pos.push(p.x,p.y,p.z);
        uv.push(u,v);
      }
      return {...make(pos,indices,null,slots,materials),uvs:Float32Array.from(uv)};
    }
    const {solid,value,lo,hi}=output;
    const report={solid,slices:count,vertices:value.vertices.length,triangles:value.indices.length/3,axis};
    const result={value:mesh(value),bounds:{min:unpack(lo),max:unpack(hi)},report};
    if(extrude)result.front=mesh(output.front);
    return result;
  }

  function extrudeImage(source, { depth = .24, ...options } = {}) {
    return meshVolume([source], { ...options, spacing: depth, axis: 'z', extrude: true });
  }

  function sliceStack(slices, options) {
    return meshVolume(slices, options);
  }


  const name = value => typeof value === 'string' && /^[a-z][\w.-]{0,99}$/i.test(value) &&
    !['__proto__', 'constructor', 'prototype'].includes(value);
  const restVector = ([x, y]) => [x, y, 0];

  function topology(bones) {
    if (!Array.isArray(bones) || !integer(bones.length, 1, 96)) throw new RangeError('Sprite rigs need 1 to 96 bones');
    const byId = new Map();
    for (const bone of bones) {
      const { id, parent, pivot, tip = pivot } = bone ?? {};
      if (!name(id) || byId.has(id) || parent !== undefined && !name(parent) || !vector(pivot, 2) || !vector(tip, 2))
        throw new RangeError('Sprite bone needs a unique ID, a pivot and an optional parent and tip');
      byId.set(id, { id, ...(parent !== undefined && { parent }), pivot: pivot.slice(), tip: tip.slice() });
    }
    const records=Array.from(byId.values());
    const index=new Map(records.map(({id},i)=>[id,i]));
    const parents=records.map(({parent})=>parent===undefined?records.length:index.get(parent)??records.length+1);
    const order=I.boneOrder(parents,records.length);
    if(!order.length)throw new RangeError('Sprite bones need existing parents without cycles');
    return order.map(i=>records[i]);
  }

  function spriteGeometry(width, height, mesh, segments) {
    if (mesh === undefined) {
      if (!vector(segments, 2) || !segments.every(n => integer(n, 1, 64))) throw new RangeError('Sprite grid segments must be 1 to 64');
      return I.spriteGrid(segments[0],segments[1],width,height);
    }
    const { points, triangles } = mesh;
    if (!Array.isArray(points) || !integer(points.length, 3, 16384) || !Array.from(points).every(p => vector(p, 2)) ||
        !list(triangles) || !validFaces(triangles, points.length))
      throw new RangeError('Sprite topology needs pixel-space vertices and valid triangle indices');
    return { points: points.map(p => p.slice()), triangles: Array.from(triangles) };
  }

  function validFaces(triangles, count) {
    if (!integer(triangles.length, 3, 98304) || triangles.length % 3) return false;
    for (let i = 0; i < triangles.length; i += 3) {
      const a = triangles[i], b = triangles[i + 1], c = triangles[i + 2];
      if (![a, b, c].every(n => integer(n, 0, count - 1)) || a === b || b === c || a === c) return false;
    }
    return true;
  }

  function normalized(row, ids) {
    if (!record(row) || !Object.keys(row).length || Object.keys(row).length > ids.size ||
        Object.entries(row).some(([id, n]) => !ids.has(id) || !range(n, 0, 1e6)))
      throw new RangeError('Sprite weights need named bones and nonnegative finite values');
    const pairs=Object.entries(row);
    const weights=I.weights(pairs.map(([,value],index)=>({value,index})));
    if(!weights.length)throw new RangeError('Every sprite vertex needs a positive weight');
    return Object.fromEntries(weights.map(({index,value})=>[pairs[index][0],value]));
  }

  function bindSprite(source, bones, { mesh, segments = [12, 12], weights, influences = 2, smoothness = 1.5 } = {}) {
    if (!valid(source)) throw new TypeError('Sprite binding needs a source raster');
    const { width, height } = source;
    pixels(width, height);
    const order = topology(bones), { points, triangles } = spriteGeometry(width, height, mesh, segments),
      ids = new Set(order.map(bone => bone.id));
    if (!integer(influences, 1, 4) || !range(smoothness, .01, 1e4) ||
        weights !== undefined && (!Array.isArray(weights) || weights.length !== points.length))
      throw new RangeError('Sprite bind needs aligned vertex weights or a valid automatic bind');
    let bind;
    if(weights===undefined){
      const segments=order.map(({pivot:[u,v],tip:[a,b]},index)=>({index,u,v,a,b}));
      bind=[];
      for(let start=0;start<points.length;start+=512){
        const rows=I.bindPoints(points.slice(start,start+512),segments,influences,smoothness);
        for(const row of rows)bind.push(Object.fromEntries(row.map(({index,value})=>[order[index].id,value])));
      }
    }else bind=Array.from(weights,row=>normalized(row,ids));
    return { width, height, bones: order, points, triangles, weights: bind };
  }

  function poseRow(value = {}) {
    if (!record(value) || Object.keys(value).some(key => !['angle', 'translate', 'scale'].includes(key)))
      throw new TypeError('Sprite pose needs angle, translate and scale channels');
    const { angle = 0, translate = [0, 0], scale = 1 } = value;
    if (!Number.isFinite(angle) || !Array.isArray(translate) || translate.length!==2 ||
        !Array.from(translate).every(Number.isFinite) || !Number.isFinite(scale) ||
        !I.poseValid(angle,translate[0],translate[1],scale))
      throw new RangeError('Invalid sprite bone pose');
    return { angle, translate, scale };
  }

  function compileSpritePose(tracks) {
    if (!record(tracks) || Object.keys(tracks).length > 96)
      throw new RangeError('Sprite pose needs bounded tracks and finite time');
    const compiled = Object.entries(tracks).map(([id, rows]) => {
      if (!name(id) || !Array.isArray(rows) || !integer(rows.length, 1, 4096))
        throw new RangeError('Sprite bone track needs an ID and 1 to 4096 keys');
      const keys = Array.from(rows, ({ time, ease, ...value }) => ({ time, ease, value: poseRow(value) }));
      return [id, poseTrack(I,keys)];
    });
    return (time = 0) => {
      if (!Number.isFinite(time)) throw new RangeError('Sprite pose needs bounded tracks and finite time');
      return Object.fromEntries(compiled.map(([id, track]) => [id, track(time)]));
    };
  }

  function spritePose(tracks, time = 0) {
    return compileSpritePose(tracks)(time);
  }

  function skinSprite(source, bind, pose = {}, options = {}) {
    if (!valid(source) || source.width !== bind?.width || source.height !== bind?.height || !record(pose))
      throw new TypeError('Sprite skin needs the original raster dimensions, a bind and a pose');
    const { width = source.width, height = source.height, filter = 'nearest', motion, ...settings } = options;
    pixels(width, height);
    const geometry = bindSprite(source, bind.bones, { mesh: { points: bind.points, triangles: bind.triangles }, weights: bind.weights });
    const deform = motion === undefined ? point => point : service('motionDeformation.map2D')(motion);
    if (motion !== undefined) service('motionDeformation.visitBudget')(geometry.points.length + 2 * geometry.bones.length, deform);
    const ids=new Map(geometry.bones.map(({id},i)=>[id,i]));
    if (Object.keys(pose).some(id => !ids.has(id))) throw new RangeError('Sprite pose references an unknown bone');
    const placed=I.placeJoints(geometry.bones.map(({id,pivot,parent,tip},index)=>{
      const {angle,translate,scale}=poseRow(Object.hasOwn(pose,id)?pose[id]:undefined);
      return {index,parent:ids.get(parent)??96,pivot:vec(restVector(pivot)),tip:vec(restVector(tip)),
        angle,translation:vec(restVector(translate)),scale};
    }));
    const frames=placed.map(row=>row.frame),points=[];
    for(let start=0;start<geometry.points.length;start+=256){
      const sites=geometry.points.slice(start,start+256).map((p,i)=>({
        point:vec(restVector(p)),
        weights:Object.entries(geometry.weights[start+i]).map(([id,value])=>({index:ids.get(id),value}))
      }));
      for(const point of I.skinSites(sites,frames)){
        const moved=deform(point);
        if(!vector(moved,2))throw new RangeError('Sprite deformation exceeds coordinate limits');
        points.push(moved);
      }
    }
    const from=I.spriteUV(geometry.points,source.width,source.height);
    const to=I.spriteUV(points,width,height);
    const result = service('rasterWarp.mesh')(source, { from, to, triangles: geometry.triangles },
      { ...settings, width, height, filter, edge: settings.edge ?? 'transparent' });
    const joints=Object.fromEntries(placed.map(({pivot,tip},i)=>[geometry.bones[i].id,{
      pivot:deform(unpack(pivot).slice(0,2)),tip:deform(unpack(tip).slice(0,2))
    }]));
    return { ...result, points, joints };
  }


  Object.assign(A,{extrudeImage,sliceStack,bindSprite,spritePose,compileSpritePose,skinSprite});
  return pixels;
}
