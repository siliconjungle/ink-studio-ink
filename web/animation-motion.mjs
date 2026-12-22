import {point,xyz,axes} from './geometry-values.mjs';

const identity=axes([1,0,0,0,1,0,0,0,1]);

export function motion(I,{kf,matching,xpbd}){
  function ik2(origin,target,upper,lower,pole){
    const pose=I.ik2(point(origin),point(target),upper,lower,point(pole));
    return {mid:xyz(pose.mid),tip:pose.clamped?xyz(pose.tip):target};
  }
  function rope(points,options={}){
    options??={};
    const {gravity=9,damp=.92}=options;
    const sim=xpbd.sim({
      gravity:[0,-gravity,0],damp:-60*Math.log(damp),substeps:2,thick:0,
      sdf:options.floor?(x,y,z)=>y-options.floor(x,z)-(options.thick||0):null
    });
    const P=points.map(p=>p.slice()),rest=P.map(point);
    const ids=P.map((p,i)=>sim.point(p,i?1:0,.001));
    let anchor=P[0].slice(),frame=identity,time=0;
    sim.pin(ids[0],()=>anchor);
    for(let i=1;i<ids.length;i++)sim.link(ids[i-1],ids[i],0);
    if(options.stiff){
      const compliance=I.compliance(options.stiff);
      for(let i=1;i<ids.length;i++)sim.tie(ids[i],()=>
        xyz(I.rest_goal(point(anchor),frame,rest[i],rest[0])),compliance);
    }
    function step(dt,p,orientation){
      dt=Math.min(.033,dt);time+=dt;
      anchor=p.slice();
      frame=orientation?{x:point(orientation[0]),y:point(orientation[1]),z:point(orientation[2])}:identity;
      sim.step(dt,time);
      const X=sim.X;
      for(let i=0;i<P.length;i++)for(let j=0;j<3;j++)P[i][j]=X[ids[i]*3+j];
      return P;
    }
    return {P,sim,step};
  }
  function clip(def){
    const names=Object.keys(def.tracks||{});
    const clip={names,dur:def.dur,loop:!!def.loop,cues:def.cues||[],at(t,out){
      out||={};
      const u=I.clip_time(t,clip.dur,clip.loop);
      for(const key of names)out[key]=kf(u,def.tracks[key]);
      return out;
    }};
    return clip;
  }
  function machine(def){
    const {blend=.15}=def;
    const node={state:def.start,time:0,values:{},from:null,fade:0,def};
    node.go=state=>{
      if(!def.states[state])return;
      node.from={...node.values};node.fade=blend;node.state=state;node.time=0;
      def.enter?.(state,node);
    };
    node.fire=event=>{
      const next=def.states[node.state].on?.[event]||def.on?.[event];
      if(next)node.go(next);
      return !!next;
    };
    node.update=dt=>{
      const state=def.states[node.state],clip=state.clip,start=node.time;
      node.time+=dt*(state.rate||1);
      if(clip){
        for(const [time,name] of clip.cues)if(I.crosses(start,node.time,dt,!!clip.loop,clip.dur,time)){
          def.cue?.(name,node.state,node);
        }
        clip.at(node.time,node.values);
      }
      if(node.fade>0&&node.from){
        for(const key in node.values)if(node.from[key]!==undefined){
          node.values[key]=I.crossfade(node.values[key],node.from[key],node.fade,blend);
        }
        node.fade-=dt;
      }
      if(clip&&!clip.loop&&node.time>=clip.dur&&state.then)node.go(state.then);
      return node.values;
    };
    node.update(0);
    return node;
  }
  function gait(def){
    if(def.motionMatching)return matching.bind(def);
    const feet=def.feet.map(({home,group})=>({home,group:group||0,p:null,from:null,to:null,u:1,lift:0}));
    const reach=def.reach||.5,time=def.time||.22,ground=def.ground||(()=>0);
    const walker={feet,steps:0};
    walker.update=(dt,body)=>{
      const busy=new Set(feet.filter(f=>f.u<1).map(f=>String(f.group)));
      const any=busy.size>0;
      for(const f of feet){
        const home=I.home(f.home[0],f.home[1],point(body.p),body.yaw);
        const y=ground(home.x,home.z);
        f.p??=[home.x,y,home.z];
        if(f.u>=1){
          const move=I.stride(point(f.p),home,point(body.v?[body.v[0],0,body.v[1]]:[0,0,0]),reach,time,
            def.lead===undefined?.6:def.lead,any||busy.has(String(f.group)));
          if(move.step){
            const {x,z}=move.goal;
            f.from=f.p.slice();f.to=[x,ground(x,z),z];f.u=0;
            busy.add(String(f.group));walker.steps++;
            def.lifted?.(f);
          }
        }
        if(f.u<1){
          const next=I.swing(point(f.from),point(f.to),f.u,dt,time,def.lift||.3);
          f.u=next.u;f.lift=next.lift;f.p=xyz(next.p);
          if(next.land)def.planted?.(f);
        }
      }
      walker.height=feet.reduce((sum,f)=>sum+(f.p[1]-(def.lift||.3)*f.lift),0)/feet.length;
      return feet;
    };
    return walker;
  }
  return {ik2,rope,clip,machine,gait};
}
