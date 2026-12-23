import {point,xyz,box,vector} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

export function movement(I,K){
  const record=value=>value!==null&&typeof value==='object'&&!Array.isArray(value);
  const check=(ok,message)=>{if(!ok)throw Error(message);};
  function compile(definitions,tuning){
    const defaults={};
    for(const name of ['walkSpeed','groundAcceleration','airAcceleration','jumpSpeed','swimSpeed',
      'swimVerticalSpeed','swimAcceleration','currentScale','buoyancy'])defaults[name]=tuning[name];
    check(record(definitions)&&Object.keys(definitions).length<=64,'Invalid character controller profiles');
    return new Map(Object.entries(definitions).map(([name,spec])=>{
      const fields=record(spec)&&I.profile(name,typeof spec.kind==='string'?spec.kind:'');
      check(fields?.length,'Invalid character controller '+name);
      const {kind,...settings}=spec;
      const fallback=Object.fromEntries(fields.map(({key,source,value})=>[key,source?defaults[source]:value]));
      check(Object.entries(settings).every(([key,value])=>Object.hasOwn(fallback,key)&&Number.isFinite(value)&&I.valid(key,value)),
        'Invalid movement profile settings for '+name);
      return [name,K.procedural.data.freeze({kind,...fallback,...settings})];
    }));
  }
  function climbSite(world,p){
    const value=world.climbAt?.(p);
    if(value==null||value===false)return null;
    if(value===true)return {};
    check(record(value)&&vector(value.normal)&&I.nonzero(point(value.normal)),'A climb surface needs a finite, nonzero normal');
    return {normal:xyz(I.normal(point(value.normal)))};
  }
  function freeVelocity(profile,site,input){
    return xyz(I.free(point(input.move),point(site?.normal||[0,0,0]),profile.speed,profile.verticalSpeed,
      !!input.jump,Number(input.vertical)));
  }
  function drive(actor,input,driver,traction,dt){
    const {speed,reverseSpeed,braking,acceleration,turnRate}=driver;
    const result=I.drive(point(actor.forward),point(actor.velocity),input.throttle??-input.move[2],input.steer??input.move[0],
      {speed,reverseSpeed,braking,acceleration,turnRate},traction,dt);
    return {forward:xyz(result.forward).map(numberValue),velocity:xyz(result.velocity).map(numberValue)};
  }
  const read=(ctx,name,p,args)=>name?ctx.query.probe(name,p,args):null;
  const zone=(p,region)=>!region||I.zone(point(p),box(region));
  function clearance(ctx,config,p,exclude){
    const hit=read(ctx,config.clearance,p,{exclude});
    return typeof hit?.value==='number'?hit.value:Infinity;
  }
  function wet(ctx,config,p){
    const hit=read(ctx,config.water,p);
    return hit?.status==='ok'&&hit.value.depth>0?hit.value:null;
  }
  function groundPlan(ctx,config,from,to,{radius=.13,maxWade=.16,maxSlope=.9,exclude}={}){
    const region=config.bounds;
    function bed(x,z){
      const hit=read(ctx,config.bed,[x,0,z]);
      return hit?.status==='ok'&&Number.isFinite(hit.value)?hit.value:config.ground??0;
    }
    function height(x,z){
      if(!config.support)return bed(x,z);
      const low=region.min[1],high=region.max[1];
      const output=read(ctx,config.support,[x,I.level(low,high),z],{low,high});
      if(output?.status==='ok'&&Array.isArray(output.value))return output.value[0]?.y??bed(x,z);
      const y=bed(x,z);
      if(y<low||y>high)return bed(x,z);
      if(config.surface)ctx.query?.probe(config.surface,[x,y,z]);
      return y;
    }
    function cost(x,y,z){
      const water=wet(ctx,config,[x,y,z]);
      if(water&&I.deep(water.surface,y,maxWade))return Infinity;
      const path=read(ctx,config.wear,[x,y,z]);
      return path?.status==='ok'?I.cost(config.wearWeight??.8,Number(path.value)):0;
    }
    if(!zone(from,region)||!zone(to,region))return {status:'outside',points:[]};
    const start=[from[0],height(from[0],from[2]),from[2]],end=[to[0],height(to[0],to[2]),to[2]];
    if(I.same(point(start),point(end)))return {status:'ok',points:[start],length:0,cost:0};
    const {route,...info}=K.procedural.routes.terrain(start,end,{bounds:region,height,
      clearance:(x,y,z)=>clearance(ctx,config,[x,I.elevated(y,radius),z],exclude),
      minClearance:radius,cost,cell:config.cell??.25,maxSlope});
    if(route)return {...info,points:route.points};
    let blocked=null;
    for(const sample of I.samples(point(start),point(end),radius,true)){
      const p=[sample.x,height(sample.x,sample.z),sample.z];
      const solid=read(ctx,config.clearance,xyz(I.clearance(point(p),radius)),{exclude});
      if(solid?.status==='ok'&&solid.value<radius){
        blocked={kind:'clearance',point:p,body:solid.body??null};break;
      }
      if(cost(...p)===Infinity){blocked={kind:'water',point:p};break;}
    }
    return {...info,points:[],blocked};
  }
  function spatialPlan(ctx,config,from,to,body){
    const {radius}=body,region=config.bounds;
    function place(p){
      if(!zone(p,region))return null;
      let candidate=p;
      if(body.mode==='swim'){
        const medium=wet(ctx,config,p);
        if(!medium||!I.swimming(medium.depth,radius))return null;
        candidate=[p[0],I.surface(medium.surface,radius),p[2]];
      }
      return clearance(ctx,config,candidate,body.entity)>=radius?candidate:null;
    }
    function link(a,b){
      const samples=I.samples(point(a),point(b),radius,false);
      return samples.length>0&&samples.every(p=>place(xyz(p)));
    }
    const first=place(from),last=place(to);
    if(!first||!last)return {status:'blocked-pin',points:[]};
    if(link(first,last))return {status:'ok',points:[first,last]};
    const extras=I.extras(point(from),point(to),radius,box(region)).map(xyz);
    const points=[first,last,...[...(config.waypoints??[]),...extras].map(place).filter(Boolean)];
    const vertices=points.map(point);
    let steps=I.begin(points.length);
    for(;;){
      const result=I.frontier(vertices,steps);
      if(result.done)return result.route.length?{status:'ok',points:result.route.map(i=>points[i]),length:result.distance}:
        {status:'unreachable',points:[]};
      const accepted=result.arcs.filter(arc=>link(points[result.node],points[arc.index]));
      steps=I.advance(steps,result.node,accepted);
    }
  }
  return {movementControllers:{compile,climbSite,freeVelocity,drive},movement:{groundPlan,spatialPlan}};
}
