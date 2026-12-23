import {point,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

export function schedule(I){
  function gain(daylight=1){
    if(!Number.isFinite(daylight)||daylight<0||daylight>1)throw new RangeError('Daylight must be in [0, 1]');
    return I.gain(daylight);
  }
  function select(lights,eye,{daylight,duskOnly=false,limit=8}={}){
    if(!Array.isArray(lights)||!Number.isSafeInteger(limit)||limit<0||limit>64)
      throw Error('Light selection needs a source list and a limit from zero to 64');
    const dusk=gain(daylight),ranked=[];
    for(const light of lights){
      const auto=light.schedule==='dusk';
      if(duskOnly&&!auto)continue;
      const intensity=numberValue(I.intensity(+light.intensity,auto,dusk));
      if(!(intensity>0))continue;
      const distance=Math.hypot(...light.p.map((v,i)=>v-eye[i]));
      ranked.push({light,intensity,weight:numberValue(I.weight(intensity,+light.radius,distance))});
    }
    ranked.sort((a,b)=>b.weight-a.weight);
    return ranked.slice(0,limit).map(({light,intensity})=>({...light,intensity}));
  }
  function contribution(light,x,y,z){
    const delta=[x-light.p[0],y-light.p[1],z-light.p[2]];
    return numberValue(I.contribution(point(delta),Math.hypot(...delta),+light.radius,+light.intensity,
      !!light.normal,point(light.normal||[0,0,0])));
  }
  function transfer(lights,x,y,z){
    let power=0,color=point([0,0,0]);
    for(const light of lights){
      const amount=contribution(light,x,y,z);
      if(!amount)continue;
      power+=amount;
      color=I.accumulate(color,point(light.color),amount);
    }
    const result=I.transfer(power,color);
    return {gain:numberValue(result.gain),color:xyz(result.color).map(numberValue)};
  }
  return {gain,select,contribution,transfer};
}

export function relight(I,Target){
  return function rows(world,rig,sample,pose,output){
    if(!rig||!world.count)return null;
    const {count,data}=world,{lamps,sun,reference}=rig;
    const table=output?.length===count*4?output:new Float32Array(count*4);
    table.fill(0);
    const index=rig.select||lamps.some(light=>light.select)?Target.index(world):null;
    let active=false;
    for(let i=0;i<count;i++){
      const q=i*16,target=index?.row(i);
      if((pose?.alpha[i]??data[q+3])<=0||(Math.round(data[q+11])&(32|64|256))||
        rig.select&&!Target.matches(rig.select,target))continue;
      const {normal,position}=sample(i);
      if(!normal)continue;
      const p=point(pose?[pose.x[i],pose.y[i],pose.z[i]]:position());
      if(p.y< -30)continue;
      const n=point(normal);
      const direct=sun?I.direct(n,point(sun.direction),sun.intensity):0;
      const baked=reference?I.direct(n,point(reference.direction),reference.intensity):0;
      let local=point([0,0,0]);
      for(const light of lamps){
        if(light.select&&!Target.matches(light.select,target))continue;
        const amount=I.lamp(n,p,point(light.at),light.reach,light.reach2,light.intensity);
        if(amount)local=I.accumulate(local,point(light.color),amount);
      }
      const rgb=xyz(local);
      for(let k=0;k<3;k++){
        const factor=I.factor(rig.referenceAmbient,baked,reference?.color[k]??1,
          rig.ambient,direct,sun?.color[k]??1,rgb[k],rig.strength);
        table[i*4+k]=factor;
        if(Math.abs(factor-1)>1e-6){
          table[i*4+3]=1;
          active=true;
        }
      }
    }
    return active?table:null;
  };
}
