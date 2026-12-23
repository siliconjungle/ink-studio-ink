import {point,rows,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const vector=(p,n)=>(Array.isArray(p)||ArrayBuffer.isView(p))&&p.length===n&&
  Array.from(p).every(value=>typeof value==='number');
const xy=([x,y])=>({x,y});
const read=(data,i)=>({x:data[i],y:data[i+1],z:data[i+2]});
const fields=['offset','boundsAnchor','silhouetteDirection','smoothing','lag','hold','minConfidence'];
const prefix='KIT.procedural.motionDeformation.';
export function landmarkMotion(I,deform,load){
  const validPoint=p=>vector(p,2)&&I.valid_xy(xy(p));
  function controls({from,to}={}){
    if(!Array.isArray(from)||!Array.isArray(to)||from.length!==to.length||!I.valid_count(from.length))
      throw RangeError('Motion deformation needs aligned from and to landmarks');
    const pair=p=>{
      if(!vector(p,2))throw RangeError('Motion landmarks need finite XY coordinates and distinct rest positions');
      return xy(p);
    };
    const compiled=I.controls(Array.from(from,pair),Array.from(to,pair));
    if(!compiled.valid)throw RangeError('Motion landmarks need finite XY coordinates and distinct rest positions');
    return compiled.rows;
  }
  function prepare(control,{chart:{origin=[0,0,0],u=[1,0,0],v=[0,1,0]}={}}={}){
    if(![origin,u,v].every(p=>vector(p,3)&&I.valid_xyz(point(p))))
      throw RangeError('Motion chart needs finite XYZ axes and origin');
    const plane=I.plane(point(origin),point(u),point(v));
    if(!plane.valid)throw RangeError('Motion chart axes need to be independent');
    const handles=controls(control);
    return {plane,handles,count:handles.length};
  }
  function map2D(control){
    const handles=controls(control);
    const map=p=>I.map2d(handles,xy(p)).map(numberValue);
    map.jacobian=p=>I.jacobian2d(handles,xy(p)).map(numberValue);
    map.count=handles.length;
    return map;
  }
  function map3D(control,options){
    const {plane,handles,count}=prepare(control,options);
    const map=p=>xyz(I.map3d(handles,plane,point(p))).map(numberValue);
    map.jacobian=p=>rows(I.jacobian3d(handles,plane,point(p))).map(numberValue);
    map.count=count;
    return map;
  }
  function track(observations,bindings){
    if(!Array.isArray(bindings)||!I.valid_count(bindings.length))
      throw RangeError('Motion deformation accepts up to 128 landmark bindings');
    const ids=new Set(),active=[];
    const authored=Array.from(load('KIT.procedural.data').clone(bindings),({id,rest,track,...options})=>{
      if(!(typeof id==='string'&&id.length>0&&id.length<=128||Number.isSafeInteger(id)&&id>0)||
         ids.has(id)||!validPoint(rest))throw RangeError('Motion landmarks need unique IDs and a rest XY point');
      ids.add(id);
      if(track!==undefined)active.push({id,track,...Object.fromEntries(
        fields.filter(key=>options[key]!==undefined).map(key=>[key,options[key]]))});
      return {id,rest};
    });
    const from=authored.map(item=>item.rest);
    controls({from,to:from});
    const clip=load('KIT.procedural.drawing2d.trackedAnchors')(observations,active);
    const sample=time=>{
      const samples=new Map(clip.sample(time).anchors.map(row=>[row.id,row]));
      const landmarks=authored.map(({id,rest})=>{
        const observed=samples.get(id),position=observed?.position??rest.slice();
        if(!validPoint(position))throw RangeError('Observed motion landmark exceeds its coordinate budget');
        return {id,rest:rest.slice(),position,status:observed?.status??'pinned'};
      });
      return {value:{from:landmarks.map(row=>row.rest),to:landmarks.map(row=>row.position)},landmarks};
    };
    return Object.freeze({sample});
  }
  function visitBudget(count,map){
    if(I.over_budget(+count,+map.count))throw RangeError('Motion deformation exceeds its landmark visit budget');
  }
  function mesh(source,control,options){
    const output=load('KIT.procedural.sceneGraph.mesh')(source),plan=prepare(control,options);
    const {pos,normals}=output;
    visitBudget(pos.length/3,plan);
    if(!plan.count)return output;
    // Keep transfer rows bounded even when the authored mesh is very large.
    for(let start=0;start<pos.length;start+=3*256){
      const points=[],axes=[];
      for(let i=start;i<Math.min(start+3*256,pos.length);i+=3){
        points.push(read(pos,i));
        if(normals)axes.push(read(normals,i));
      }
      const vertices=I.mesh(plan.handles,plan.plane,points,axes);
      for(const [j,vertex] of vertices.entries()){
        if(!vertex.valid)throw RangeError('Motion-deformed mesh exceeds its coordinate budget');
        pos.set(xyz(vertex.position),start+3*j);
        if(normals)normals.set(xyz(vertex.normal),start+3*j);
      }
    }
    return output;
  }
  function splats(source,ids,control,options){
    const validWorld=load('KIT.procedural.graphTypes').validator('world');
    if(!validWorld(source)||source.anim||source.rest&&source.rest!==source.data)
      throw TypeError('Motion splats need a baked world with static rows');
    if(!Array.isArray(ids)||ids.length>source.count||new Set(ids).size!==ids.length||
       !Array.from(ids).every(id=>Number.isSafeInteger(id)&&id>=0&&id<source.count))
      throw RangeError('Motion splats need distinct row indices from the baked world');
    const map=map3D(control,options);
    visitBudget(ids.length,map);
    const data=Float32Array.from(source.data),world={...source,data,...(source.rest&&{rest:data})};
    deform.apply(world,ids,deform.rest(world,ids),map);
    for(const id of ids)if(!data.subarray(id*16,id*16+11).every(Number.isFinite))
      throw RangeError('Motion-deformed splats exceed their numeric range');
    return world;
  }
  function instantiate(){
    let clip,observed,bound;
    const run=({observations,bindings,options},{time})=>{
      if(observed!==observations||bound!==bindings){
        clip=track(observations,bindings);
        observed=observations;
        bound=bindings;
      }
      return clip.sample(options.time??time);
    };
    run.clear=()=>{clip=observed=bound=undefined;};
    return run;
  }
  return {track,map2D,map3D,visitBudget,mesh,splats,instantiate};
}

export function installLandmarks({ink,provide,load},deform){
  const {instantiate,...methods}=landmarkMotion(ink('animation_landmarks'),deform,load);
  for(const [name,fn] of Object.entries(methods))
    provide(prefix+name,fn,{partial:name==='track'||name==='mesh'});
  provide('KIT.deform.motion',methods.map3D);
  provide(prefix+'operations.motion%2Elandmarks.instantiate',instantiate,{partial:true});
  provide(prefix+'operations.geo%2EmotionMesh.run',({source,control,options})=>
    ({value:methods.mesh(source,control,options)}),{partial:true});
  provide(prefix+'operations.scene%2EmotionSplats.run',({source,ids,control,options})=>
    ({value:methods.splats(source,ids,control,options)}));
}
