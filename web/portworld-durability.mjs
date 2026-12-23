import {point,axes,xyz} from './geometry-values.mjs';
import {numberValue as num} from './numeric-values.mjs';

const unpack=v=>xyz(v).map(num);
const plain=row=>Object.fromEntries(Object.entries(row).map(([key,value])=>[key,num(value)]));
export function durability(I,{check,record,fields,bounded,finite,vector}){
  const zero=[0,0,0],tracker=()=>I.tracker();
  function structural(name,value){
    const fatigue=name==='fatigue',keys=fatigue?['endurance','life','exponent']:['yield','creep','limit'];
    check(fields(value,keys)&&keys.every(key=>typeof value[key]==='number')&&
      I.structural(fatigue,...keys.map(key=>value[key])),'Invalid structural material '+name);
  }
  function checkStructure(spec){
    check(fields(spec,['axis','sections','bearings','fatigue','plastic'])&&[0,1,2].includes(spec.axis??0)&&
      Number.isSafeInteger(spec.sections??8)&&bounded(spec.sections??8,2,12)&&
      ['ends','fixed-start'].includes(spec.bearings??'ends'),'Invalid beam structure');
    const {axis=0,sections=8,bearings='ends',fatigue,plastic}=spec;
    if(fatigue!==undefined)structural('fatigue',fatigue);
    if(plastic!==undefined)structural('plastic',plastic);
    return {axis,sections,bearings,fatigue,plastic};
  }
  function checkWear(spec){
    check(fields(spec,['fatigue','sectionModulus','maxPlay','travelRate','failure'])&&
      bounded(spec.sectionModulus??1,1e-6,1e6)&&bounded(spec.maxPlay??.15,0,1e3)&&bounded(spec.travelRate??0,0,1e6)&&
      ['report','detach'].includes(spec.failure??'report'),'Invalid joint wear settings');
    if(spec.fatigue!==undefined)structural('fatigue',spec.fatigue);
    return {sectionModulus:1,maxPlay:.15,travelRate:0,failure:'report',...spec};
  }
  function cycle(old,value,law){
    if(I.stable(old.last,value))return old;
    const {last,turn,direction,cycles,damage}=old;
    const next=I.cycle({last,turn,direction,cycles,damage},value,!!law,law?.endurance??1,law?.exponent??1,law?.life??1);
    return {...old,...plain(next)};
  }
  const valid=t=>record(t)&&finite(t.last)&&finite(t.turn)&&[-1,0,1].includes(t.direction)&&
    bounded(t.cycles,0,Number.MAX_SAFE_INTEGER)&&bounded(t.damage,0,1);
  const damage=cell=>num(I.damage(cell.channels.map(t=>t.damage)));
  function jointInitial(value){return {track:tracker(),wear:0,play:0,actual:value,stress:0,failed:false}}
  function jointValidate(row){
    check(record(row)&&valid(row.track)&&bounded(row.wear,0,1)&&bounded(row.play,0,1e3)&&
      finite(row.actual)&&finite(row.stress)&&typeof row.failed==='boolean','Invalid saved joint wear');
  }
  function joint(old,spec,material,{before,value,load}){
    const law=spec.fatigue??material?.fatigue,travel=num(I.difference(before,value));
    const stress=num(I.stress(travel,old.stress,load,spec.sectionModulus)),track=cycle(old.track,stress,law);
    const result=plain(I.joint(old.wear,old.actual,spec.travelRate,travel,stress,law?.endurance??1,spec.maxPlay,track.damage,value));
    return {track,wear:result.wear,play:result.play,actual:result.actual,stress,failed:old.failed||result.failed};
  }
  function beamInitial(spec){
    return {axis:spec.axis,failed:false,yielded:false,loads:0,cells:Array.from({length:spec.sections+1},
      ()=>({channels:[tracker(),tracker(),tracker()],curvature:zero,stress:zero,peakStress:0}))};
  }
  function beamValidate(row,spec){
    check(record(row)&&row.axis===spec.axis&&typeof row.failed==='boolean'&&typeof row.yielded==='boolean'&&
      Number.isSafeInteger(row.loads)&&row.loads>=0&&Array.isArray(row.cells)&&row.cells.length===spec.sections+1&&
      row.cells.every(c=>record(c)&&finite(c.peakStress)&&c.peakStress>=0&&vector(c.stress)&&vector(c.curvature)&&
        c.curvature[spec.axis]===0&&Array.isArray(c.channels)&&c.channels.length===3&&c.channels.every(valid)),
      'Invalid saved beam fatigue');
  }
  function validateBend(bend){
    check(record(bend)&&[0,1,2].includes(bend.axis)&&Array.isArray(bend.offsets)&&bounded(bend.offsets.length,3,13)&&
      bend.offsets.every(v=>vector(v)&&v[bend.axis]===0),'Invalid saved permanent bend');
  }
  function adjust(body,v,inverse){
    if(!body.bend)return v;
    const {axis,offsets}=body.bend;
    const shift=I.offset(offsets.map(point),body.half[axis],v[axis]);
    return unpack(I.bend(point(v),shift,inverse));
  }
  const bendPoint=(body,v)=>adjust(body,v,false),unbendPoint=(body,v)=>adjust(body,v,true);
  function physicalAt(body,axis,u){
    const local=zero.slice();
    local[axis]=num(I.along(body.half[axis],u));
    return unpack(I.physical(point(body.position),axes(body.rotation),point(bendPoint(body,local))));
  }
  function unbendNormal(body,p,n){
    if(!body.bend||!n)return n;
    const {axis,offsets}=body.bend,result=n.slice();
    result[axis]=num(I.normal(offsets.map(point),body.half[axis],p[axis],point(n),axis));
    return result;
  }
  function fragment(body,child,axis,local){
    if(!body.bend||body.bend.axis!==axis)return child;
    const points=body.bend.offsets.map(point),half=body.half[axis],x=local[axis],shift=I.offset(points,half,x);
    const offsets=points.map((_,i)=>unpack(I.child_offset(points,half,x,child.half[axis],i,shift)));
    const motion=I.fragment(axes(child.rotation),shift,point(child.position),point(child.velocity),point(child.angular));
    return {...child,position:unpack(motion.position),velocity:unpack(motion.velocity),bend:{axis,offsets}};
  }
  const magnitude=v=>num(I.magnitude(point(v)));
  function beam(row,body,spec,material,loads,dt){
    const {axis,sections,bearings}=spec,ends=bearings==='ends',half=body.half[axis];
    const fatigue=spec.fatigue??material?.fatigue,plastic=spec.plastic??material?.plastic;
    const rotation=axes(body.rotation),position=point(body.position);
    const local=loads.map(load=>I.local_load(rotation,position,point(load.point),point(load.force),axis,half));
    let yielded=false,changed=false,peak=0,peakStress=-1,hot=0;
    const cells=row.cells.map((old,i)=>{
      const stress=unpack(I.beam_stress(local,point(body.half),axis,i,sections,ends));
      const channels=old.channels.map((track,k)=>cycle(track,stress[k],fatigue));
      let curvature=old.curvature;
      const strength=magnitude(stress);
      if(plastic?.creep&&plastic.limit&&strength>plastic.yield){
        yielded=true;
        curvature=unpack(I.creep(point(curvature),point(stress),strength,plastic.yield,plastic.creep,plastic.limit,ends,dt));
        changed ||= curvature.some((n,k)=>n!==old.curvature[k]);
      }
      const cell={channels,curvature,stress,peakStress:Math.max(old.peakStress,strength)},current=damage(cell);
      if(current>peak||current===peak&&cell.peakStress>peakStress){hot=i;peak=current;peakStress=cell.peakStress}
      return cell;
    });
    const next={...row,cells,loads:local.length,yielded:row.yielded||yielded,failed:row.failed||peak>=1};
    const bend=changed||body.bend===undefined&&cells.some(cell=>magnitude(cell.curvature)>1e-8)?
      {axis,offsets:I.offsets(cells.map(cell=>point(cell.curvature)),half,ends).map(unpack)}:body.bend;
    return {next,bend,hot};
  }
  return {checkStructure,checkWear,beamInitial,beamValidate,beam,physicalAt,damage,jointInitial,jointValidate,
    joint,bendPoint,unbendPoint,unbendNormal,fragment,validateBend};
}
