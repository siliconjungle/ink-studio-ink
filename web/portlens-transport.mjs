import {point,xyz} from './geometry-values.mjs';
import {numberValue as num} from './numeric-values.mjs';

const unpack=v=>xyz(v).map(num);
const zero={x:0,y:0,z:0};
const vector=v=>Array.isArray(v)&&v.length===3&&Array.from(v).every(Number.isFinite);
const format='ink-studio/bounce-probes';
export function transport(I,load){
  const bakes=new WeakMap();
  function sources(world,settings,data){
    const {count,anim}=world,back=new Set(world.back??[]);
    const moving=new Set([...(world.moving??[]),...(anim?.boned??[])]);
    const casts=load('KIT.shadowArt.bind')(settings,world,'cast');
    const selectors=load('TargetSelectors'),reflect=settings.dynamic?.reflect??[];
    const index=reflect.length?selectors.index(world):null;
    const rules=load('ContributionRules'),coverage=rules.coverageMode(world.look?.splatCoverage);
    const rows=Array.from({length:count},(_,i)=>({
      alpha:data[16*i+3],flags:data[16*i+11],background:back.has(i),moving:moving.has(i),bone:!!anim?.rig?.bid?.[i],
      optical:!!world.opticalSplats?.[12*i+3],casts:!casts||!!casts(i),
      soft:rules.materialCoverage(world.materialPixelStyles?.[i*4]??0,coverage)===rules.softCoverage,
      reflect:reflect.some(select=>selectors.matches(select,index.row(i)))
    }));
    const eligible=Uint8Array.from(I.mask(rows));
    return {eligible,opaque:eligible.slice(),emission:new Float32Array(count)};
  }
  function bakeBounceProbes(world,value=world.bounceProbes){
    const probes=load('BounceProbes'),settings=probes.prepare(value);
    if(!settings||settings.format)return settings??false;
    if(!settings.probes.length)return {...settings,format,version:1};
    const data=world.rest??world.data,selection=sources(world,settings,data),colors=new Map();
    function color(i){
      const packed=data[i*16+7];
      if(!colors.has(packed))colors.set(packed,unpack(I.radiance(packed)));
      return colors.get(packed);
    }
    const extraHits=load('KIT.bounceProxyGeometry')(world,settings,data,selection,color);
    const picker=load('KIT.procedural.contributions.create')({...world,anim:undefined,lookSnapshot:undefined,data},
      {time:0,splatCoverage:'continuous',rowMask:selection.eligible});
    const {samples,reach,geometry}=settings,directions=probes.directions(samples);
    const light=geometry?.light,toward=light&&load('KIT.V.norm')(light.direction);
    const tint=light&&I.linear(I.divide(point([1,3,5].map(i=>parseInt(light.color.slice(i,i+2),16))),255));
    const ray={maxDistance:reach,water:false,meshes:false,brickMeshes:false,...(extraHits&&{cutaway:false,extraHits})};
    function contribution(hit){
      let rgb=point(hit.bounceRGB??color(hit.index));
      if(light&&hit.bounceRGB?.some(Boolean)){
        const normal=hit.normal&&point(hit.normal);
        const facing=normal?I.facing(point(toward),normal):0;
        const visibility=facing&&light.intensity?picker.ray({...ray,direction:toward,limit:1,
          origin:unpack(I.offset(point(hit.point),normal,geometry.epsilon??.003))}).transmission:0;
        rgb=I.illuminate(rgb,tint,light.ambient,light.intensity,facing,visibility);
      }
      return {rgb,distance:hit.distance,weight:hit.weight};
    }
    const baked=settings.probes.map(site=>{
      const open=[];
      const rays=directions.map(({direction,basis})=>{
        const result=picker.ray({...ray,origin:site.at,direction});
        const hits=result.contributions.map(contribution);
        open.push(result.transmission);
        return {hits,basis:Array.from(basis)};
      });
      return {...site,coefficients:I.bake(rays,reach,samples).map(num),open};
    });
    return {...settings,format,version:1,probes:baked};
  }
  function createBounceProbeSampler(world,{bounceProbes,sky,sun,shotLighting,time=0}={}){
    const rig=load('KIT.shotLighting.frame')(world.shotLighting,shotLighting,time),curves=rig?.art?.curves;
    const split=!!(curves?.sky||curves?.bounce);
    const probes=load('BounceProbes'),value=bounceProbes===true?world.bounceProbes:bounceProbes??world.bounceProbes;
    let settings=probes.prepare(value);
    let index;
    if(settings?.probes.length&&settings.strength){
      if(!settings.format){
        const key=JSON.stringify(settings),cached=bakes.get(world);
        settings=cached?.key===key?cached.bake:bakeBounceProbes(world,value);
        bakes.set(world,{key,bake:settings});
      }
      const {samples,bounceStrength,skyStrength}=settings;
      const directions=probes.directions(samples).map(({direction,basis})=>{
        const upper=direction[1]>=0;
        const c=sky?(upper?load('SkyEnvironment.scattering')(sky,direction):sky.ground):upper?sun?.sky:sun?.ground;
        return {basis:Array.from(basis),upper,color:!c?zero:sky?I.linear(point(c)):point(c)};
      });
      const sites=settings.probes.map(probe=>{
        const at=point(probe.at),radius=probe.radius,{lo,hi}=I.bounds(at,radius);
        const light=I.irradiance(probe.coefficients,probe.open,directions,bounceStrength,rig?.bounceScale??1,skyStrength,split);
        return {bounds:{min:unpack(lo),max:unpack(hi)},probe,at,radius,light};
      });
      index=load('KIT.procedural.spatial.pointIndex')(sites);
    }
    return (p,normal)=>{
      const length=vector(normal)?num(I.magnitude(point(normal))):0;
      if(!vector(p)||!length)throw new TypeError('Probe sampling needs an XYZ point and a nonzero XYZ normal');
      if(!index)return null;
      const rows=[];
      index(p,site=>{
        const amount=probes.influence(site.probe,p);
        if(amount)rows.push({at:site.at,radius:site.radius,light:site.light,amount});
      });
      if(!rows.length)return null;
      const sample=I.sample(point(p),I.divide(point(normal),length),settings.strength,rows);
      const {mix}=sample;
      if(!split)return {mix,rgb:unpack(sample.rgb),bounce:unpack(sample.bounce),sky:unpack(sample.sky),bounceLevel:sample.bounceLevel};
      const grade=(curve,v)=>curve?I.divide(point(curve(unpack(I.scale(v,mix)))),mix):v;
      const upper=grade(curves.sky,sample.sky),bounce=grade(curves.bounce,I.add(sample.bounce,sample.ground));
      return {mix,sky:unpack(upper),bounce:unpack(bounce),rgb:unpack(I.add(upper,bounce)),bounceLevel:num(I.level(bounce,mix))};
    };
  }
  return {bakeBounceProbes,createBounceProbeSampler};
}
