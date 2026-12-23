import {point,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const coords=p=>xyz(p).map(numberValue);
const number=(v,lo,hi)=>Number.isFinite(v)&&v>=lo&&v<=hi;
const integer=(v,lo,hi)=>Number.isSafeInteger(v)&&v>=lo&&v<=hi;
const vector=p=>Array.isArray(p)&&p.length===3&&p.every(v=>number(v,-1e7,1e7));

export function flow(I,data,space){
  function streamline(field,start,{
    direction='forward',step=.08,minStep=step/32,tolerance=.001,time=0,normalize=true,maxLength=14,maxSteps=1800,
    maxChecks=120000,bounds,mask,obstacle,clearance=0,closeDistance=0
  }={}){
    if(typeof field!=='function'||!vector(start)||!['forward','backward','both'].includes(direction)||
      !number(step,1e-6,1e4)||!number(minStep,1e-7,step)||!number(tolerance,0,1e2)||!number(time,-1e8,1e8)||
      typeof normalize!=='boolean'||!number(maxLength,1e-6,1e7)||!integer(maxSteps,1,30000)||!integer(maxChecks,1,2000000)||
      mask!==undefined&&typeof mask!=='function'||obstacle!==undefined&&typeof obstacle!=='function'||
      !number(clearance,0,1e3)||!number(closeDistance,0,1e3))
      throw Error('Streamlines need a field, start and bounded integration controls');
    const box=bounds===undefined?null:space.bounds(bounds);
    const work={checks:0,retries:0,accepted:0};
    function valid(p,t){
      if(!vector(p)||box&&!space.contains(box,p)||mask&&!mask(...p,t))return false;
      if(!obstacle)return true;
      const d=obstacle(...p,t);
      if(!Number.isFinite(d))throw Error('Streamline obstacle distances must be finite');
      return d>=clearance;
    }
    if(!valid(start,time))throw Error('Streamline start lies outside the travel domain');
    const config={start:point(start),time,step,minimum:minStep,tolerance,maxLength,maxSteps,closeDistance};
    function trace(sign){
      let state=I.start(config,sign),stopped='';
      const points=[start.slice()],times=[time];
      function evaluate(pass,first=state.p){
        let stage=I.begin(state,pass,first);
        while(stage.index<4){
          if(work.checks>=maxChecks){stopped='budget';return null;}
          const p=coords(stage.p),t=numberValue(stage.t);
          if(!valid(p,t)){stopped='blocked';return null;}
          work.checks++;
          const v=field(...p,t);
          if(!vector(v))throw Error('Streamline velocities must be finite XYZ values');
          stage=I.advance(stage,point(v),normalize);
          if(stage.stalled){stopped='stalled';return null;}
        }
        return stage.p;
      }
      while(!state.status){
        stopped='';
        const full=evaluate(0);
        let q=full;
        if(full&&tolerance){
          const first=evaluate(1);
          q=first&&evaluate(2,first);
        }
        if(q&&(box||mask||obstacle)){
          const clear=I.checkpoints(state,q).every(({p,t})=>valid(coords(p),numberValue(t)));
          if(!clear)stopped='blocked';
        }
        const before=state.accepted;
        state=I.commit(config,state,q??state.p,full??state.p,stopped);
        if(state.retry)work.retries++;
        if(state.accepted>before){
          points.push(coords(state.p));
          times.push(numberValue(state.t));
          work.accepted++;
        }
      }
      return {state,points,times,length:numberValue(state.run),status:state.status};
    }
    if(direction==='both'){
      const a=trace(-1),b=trace(1);
      const whole=I.join(a.state,b.state);
      return data.freeze({points:[...a.points.reverse(),...b.points.slice(1)],times:[...a.times.reverse(),...b.times.slice(1)],
        length:numberValue(whole.distance),status:whole.status,ends:[a.status,b.status],work});
    }
    const {state,...result}=trace(direction==='backward'?-1:1);
    return data.freeze({...result,work});
  }
  function obstacleWake(obstacle,{
    origin=[0,0,0],flow=[1,0,0],up=[0,1,0],radius=.6,length=5,width=.82,height=1.25,
    circulation=1.1,eddies=6,period=3.4,shelter=.18
  }={}){
    const problem='Obstacle wakes need a signed obstacle and a nondegenerate flow frame';
    if(typeof obstacle!=='function'||![origin,flow,up].every(vector)||
      ![radius,length,width,height,period,shelter].every(v=>number(v,1e-5,1e4))||
      !number(circulation,-1e3,1e3)||!integer(eddies,1,30))throw Error(problem);
    const wake=I.wake({origin:point(origin),flow:point(flow),up:point(up),radius,length,width,height,circulation,eddies,period,shelter});
    if(!wake.valid)throw Error(problem);
    function distance(p,t){
      const d=obstacle(...p,t);
      if(!Number.isFinite(d))throw Error('Wake obstacle distances must be finite');
      return d;
    }
    function velocity(x,y,z,t=0){
      if(!vector([x,y,z])||!Number.isFinite(t))throw Error('Wake samples need finite coordinates and time');
      const p={x,y,z},d=distance([x,y,z],t),v=I.velocity(wake,p,t,d);
      if(d<=0||d>=shelter)return v;
      const pairs=I.probes(p,wake.step).map(({high,low})=>({
        high:distance(coords(high),t),low:distance(coords(low),t)
      }));
      return I.shelter(v,pairs,d,shelter);
    }
    function vorticity(x,y,z,t=0){
      const pairs=I.probes({x,y,z},wake.step).map(({high,low})=>({
        high:velocity(...coords(high),t),low:velocity(...coords(low),t)
      }));
      return coords(I.curl(pairs,wake.step));
    }
    return Object.freeze({velocity:(x,y,z,t=0)=>coords(velocity(x,y,z,t)),vorticity,period});
  }
  return {streamline,obstacleWake};
}
