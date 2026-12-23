import {axes,rows,point,xyz} from './geometry-values.mjs';

const vector=v=>Array.isArray(v)&&v.length===3&&Array.from(v).every(Number.isFinite);
export function contactSurfaces(I,deform,load){
  const direction=v=>vector(v)&&I.direction(point(v));
  function project(index,{origin,direction:ray=[0,-1,0],distance,label}={}){
    if(typeof index?.raycast!=='function'||!vector(origin)||!direction(ray)||!Number.isFinite(distance)||
       distance<=0||label!==undefined&&typeof label!=='string')
      throw TypeError('A surface capture needs a mesh index, world ray, and positive distance');
    const axis=xyz(I.normalize(point(ray))),hit=index.raycast(origin.slice(),axis.slice(),distance);
    const surface={kind:'surface',origin:origin.slice(),direction:axis,distance,...(label&&{label})};
    const data=load('KIT.procedural.data');
    if(!hit)return data.freeze({...surface,hit:false});
    if(!vector(hit.p)||!direction(hit.n)||typeof hit.distance!=='number'||!I.hit_valid(hit.distance,distance))
      throw TypeError('Invalid scene surface intersection');
    return data.freeze({...surface,hit:true,point:hit.p.slice(),normal:xyz(I.outward(point(hit.n),point(axis))),
      hitDistance:hit.distance,...(typeof hit.surface==='string'&&{surface:hit.surface}),
      ...(typeof hit.owner==='string'&&{owner:hit.owner})});
  }
  function normalAt(puppet,id,p,local){
    const owner=puppet.parts[id];
    const linear=owner.D?I.product(axes(owner.A),axes(deform.jac(owner.D,p))):axes(owner.A);
    return xyz(I.normal(linear,point(local)));
  }
  function assist(puppet,{upper,lower,part,point:p,assist:supports},target,weight,budget,locked){
    if(!supports.length)return [];
    const joint=id=>point(puppet.point(id,puppet.parts[id].pivot));
    const force=I.pressure(joint(upper),joint(lower),point(puppet.point(part,p)),point(target),weight);
    if(!force)return [];
    const turns=[];
    for(const support of supports){
      const id=support.part;
      if(locked(id))continue;
      const turn=I.support(joint(id),joint(upper),point(target),support.limit,support.weight,force,budget.get(id)??0);
      if(!turn.active)continue;
      puppet.rotate(id,rows(turn.rotation));
      budget.set(id,turn.spent);
      turns.push({part:id,degrees:turn.degrees});
    }
    return turns;
  }
  function seat(puppet,{part,upper,lower,point:p,pole,align},goal,normal,strength,basis){
    const owner=puppet.parts[part],pivot=owner.pivot;
    const now=()=>point(normalAt(puppet,part,p,align.normal));
    const tilt=I.tilt(now(),point(normal),strength,align.weight);
    if(upper===undefined){
      puppet.rotate(part,rows(tilt));
      puppet.pin(part,p,goal);
    }else if(part!==lower){
      const desired=basis(rows(I.product(tilt,axes(owner.A))));
      const wrist=I.wrist(point(goal),tilt,point(puppet.point(part,p)),point(puppet.point(part,pivot)));
      puppet.reach(upper,lower,pivot,xyz(wrist),{pole,effector:part});
      puppet.rotate(part,rows(I.relative(axes(desired),axes(basis(owner.A)))));
    }else{
      puppet.reach(upper,lower,p,goal,{pole,effector:part});
      const twist=I.twist(point(puppet.point(part,p)),point(puppet.point(part,pivot)),now(),point(normal),strength,align.weight);
      if(twist.active)puppet.rotate(part,rows(twist.rotation));
    }
  }
  return {project,direction,normalAt,seat,assist};
}
