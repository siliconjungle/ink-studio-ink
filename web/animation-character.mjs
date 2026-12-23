import {point,rows} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const pair=a=>({x:a[0],y:a[1]});
const setPair=(a,p)=>{a[0]=p.x;a[1]=p.y;};
const choose=(x,fallback)=>x===undefined?fallback:x;
const override=(x,base)=>({change:x!==undefined,value:x==='clip'?base:choose(x,0)});
const fieldVector=a=>Array.from(a||[],x=>x||0);
const fields=items=>(items||[]).filter(f=>f.enabled!==false).map(f=>({
  start:f.start||0,duration:choose(f.duration,1e9),pulse:f.kind==='pulse',
  center:fieldVector(f.center),direction:fieldVector(f.direction),velocity:fieldVector(f.velocity),
  radius:f.radius,strength:f.strength,radial:!!f.radial,frequency:choose(f.frequency,.8),
  speed:f.speed||200,decay:choose(f.decay,4)
}));
const vectorResult=(p,out)=>Array.isArray(p)?out.map(numberValue):p.map((_,i)=>numberValue(out[i]));
const options=(o,defaults)=>Object.fromEntries(Object.entries(defaults).map(([k,v])=>[k,choose(o[k],v)]));
const drive={turnResponse:8,turnTolerance:.1,turnSpeed:2,moveResponse:6,moveAngle:Math.PI/2,
  moveSpeed:1,minDistance:2,maxDistance:3};

export function character(I){
  const faceDefaults=()=>I.defaults();
  const blinkPulse=(time,d)=>numberValue(I.pulse(time,d));
  const blink=(time,forced,d)=>numberValue(I.blink(time,forced,d));
  const face=def=>{
    const d=Object.assign(faceDefaults(),def||{}),initial=d.expressions[d.expression];
    const f={def:d,time:0,forcedAt:-Infinity,gaze:[0,0],open:initial.open,tilt:initial.tilt,
      set(name){
        if(!d.expressions[name])throw Error('face: no expression '+name);
        d.expression=name;
        return f;
      },
      blink(){f.forcedAt=f.time;return f;},
      step(dt,pointer){
        f.time+=dt;
        const input={gaze:f.gaze,open:f.open,tilt:f.tilt};
        const gaze={mode:'',amplitude:[],frequency:[],...d.gaze};
        const result=I.face(input,d.expressions[d.expression],f.time,dt,f.forcedAt,d.response,gaze,
          Array.from(pointer||[]),d.automatic?d.blink:{...d.blink,at:[]});
        f.open=result.expressionOpen;
        f.tilt=result.tilt;
        // Preserve the mutable gaze array. Each sample owns its returned copy.
        f.gaze[0]=result.gaze[0];
        f.gaze[1]=result.gaze[1];
        return result;
      }
    };
    return f;
  };
  const faceControl=(eye,sample,events,part,time)=>{
    const affected=(events||[]).filter(e=>e.part===part&&(e.faceControl||e.lockFace)&&
      time>=e.time&&time<e.time+e.duration);
    affected.sort((a,b)=>(a.faceControl?.priority||0)-(b.faceControl?.priority||0)||
      a.time-b.time||String(a.id).localeCompare(String(b.id)));
    const controls=affected.map(e=>{
      const c=e.faceControl||{open:'clip',tilt:'clip',gaze:[0,0],blink:false};
      return {start:e.time,end:e.time+e.duration,release:c.release||0,
        open:override(c.open,eye.open),tilt:override(c.tilt,eye.tilt),
        gaze:c.gaze==='clip'?eye.gaze:c.gaze||[],
        blink:{change:c.blink!==undefined,value:c.blink?sample.blink:0}};
    });
    return I.hold(eye,{...sample,expressionOpen:choose(sample.expressionOpen,sample.open)},controls,time);
  };
  const talk=(time,spans,o)=>numberValue(I.talk(time,spans.map(pair),o?.rate||5.5));
  const force=(items,p,time)=>vectorResult(p,I.force(fields(items),Array.from(p),time));
  const response=(items,p,time,receiver)=>vectorResult(p,I.response(fields(items),Array.from(p),time,
    choose(receiver?.lag,.2),choose(receiver?.strength,1)));
  const steer=(motor,state,at,forward,target,dt)=>{
    if(state.offset===undefined)Object.assign(state,{offset:[0,0],angle:0,velocity:[0,0],angularVelocity:0});
    const input={offset:pair(state.offset),velocity:pair(state.velocity),angle:state.angle,angularVelocity:state.angularVelocity};
    const {body,report}=I.steer(options(motor,drive),input,pair(at),pair(forward),pair(target),dt);
    setPair(state.offset,body.offset);
    setPair(state.velocity,body.velocity);
    state.angle=body.angle;
    state.angularVelocity=body.angularVelocity;
    return report;
  };
  const track=(o,state,direction,dt)=>{
    const input=state.yaw===undefined?{yaw:0,pitch:0}:{yaw:state.yaw,pitch:state.pitch};
    const yaw=pair(o.yaw||[-Math.PI/2,Math.PI/2]),pitch=pair(o.pitch||[-Math.PI/4,Math.PI/4]);
    const result=I.track(input,yaw,pitch,point(direction),dt,choose(o.response,8),choose(o.cone,Math.PI));
    Object.assign(state,result.head);
    return rows(result.turn);
  };
  const support=(contacts,o,state,dt)=>{
    if(!contacts.length)return state;
    const ground={at:o.at||0,height:o.height||0,y:o.y||0,
      ...options(o,{maxOffset:100,maxTilt:.6,tilt:1,response:10})};
    const first=state.offset===undefined,prior=first?{offset:0,angle:0}:{offset:state.offset,angle:state.angle};
    return Object.assign(state,I.support(contacts.map(pair),ground,prior,first,dt));
  };
  return {faceDefaults,blinkPulse,blink,face,faceControl,talk,force,response,steer,track,support};
}
