import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as P} from '../build/animation/pose.mjs';
import {functions as S} from '../build/animation/presentation.mjs';
import {functions as T} from '../build/animation/timing.mjs';
import {functions as D} from '../build/animation/deform.mjs';
import {poses,clips} from '../web/animation-pose.mjs';
import {presentation} from '../web/animation-presentation.mjs';
import {timing} from '../web/animation-timing.mjs';

const {near,vec,number,random,report}=suite('Pose channels, layered clips, drivers, follow-through, cues and scrubbing');
const A=original.KIT.anim,B=timing(T,D);
const load=path=>path.split('.').reduce((x,key)=>x[key],original);
Object.assign(B,presentation(S,load),poses(P,T,B,load));
B.clip=clips(P,T,B,load);
for(let i=0;i<120;i++){
  const x={hip:{scale:vec(),rot:vec(),pos:vec(),turn:vec(9),show:1,stretch:random(),open:number()}};
  const y={hip:{scale:vec(),rot:vec(),pos:vec(),show:0,stretch:0},paw:{pos:vec(),scale:vec(),rot:vec()}};
  const t=number(1.8),w=i?number(1.2):undefined;
  const opts={part:'hip',from:i%3?'paw':undefined,ch:['pos','rot','scale'][i%3],
    axes:i%4?[1,0,1]:undefined,ownerOffset:i%2===1,multiplier:i%6?vec():undefined,
    min:[-.25,null,-1],max:[null,.25,.5],offset:vec()};
  for(const op of ['add','blend','copy','put']){
    const base=op==='copy'?y:x;
    const left=structuredClone(base),right=structuredClone(base);
    const args=op==='copy'?[opts,w]:op==='put'?['foot','rot',vec()]:[y,w===undefined?.45:w];
    const r=A[op](left,...args),s=B[op](right,...args);
    near(r,s,op);
    if(op!=='blend')assert.equal(right,s);
  }
  for(const channel of ['pos.x','rot.2','rot.y','turn.1','open','stretch','scale.x','missing','scale']){
    const spec={channel,joint:i%9?'hip':'none',absolute:i%2,from:i%4?-.25:1,to:1,ease:i%3?'linear':undefined};
    near(A.driver(spec,x),B.driver(spec,x),'driver '+channel);
  }
  const layer={start:.4,end:1.2,blend:i%5?.25:0,enabled:i%4!==1,weight:i%2?[[0,0],[1,.8]]:.7};
  near(A.influence(layer,t,1.5),B.influence(layer,t,1.5),'influence');
  const group={parts:['hip','paw','foot'],active:i%3?'paw':undefined},keys=[[.1,'foot'],{time:.8,value:'paw'},[1,'hip']];
  near(A.solo(group,keys,t),B.solo(group,keys,t),'group');
  near(A.soloPose(group,keys,t,{}),B.soloPose(group,keys,t,{}),'group pose');
}
for(let i=0;i<16;i++){
  const src={id:'walk',loop:true,dur:2,tracks:{'hip.rot':[[0,vec(3,360)],[1.1,vec(3,360)],[2,vec(3,360)]],
    'hip.stretch':[[0,.25],[.45,1.2],[1.99,.55]],'paw.rot':[[0,vec(3,360)],[1.5,vec(3,360)]]}};
  const delta={hip:{pos:vec(),rot:vec(3,80)},tail:{stretch:1.2}};
  function create(a){
    const clip=a.clip(src),source=a.clip({id:'lean',loop:true,duration:1.6,fps:24,
      tracks:[{node:'head',channel:'rot',program:{parameters:{speed:4},
        variables:[['stride',['mul',['var','time'],['var','parameters.speed']]]],
        values:[['sin',['var','stride']],['var','time'],0]}}]});
    const full=a.clip({id:'final',dur:2,loop:i%2===1,tracks:src.tracks,parents:{tail:'hip'},
      tools:{layers:[{source,parts:['head'],offset:.1,speed:i%5?2:-1,start:.2,loop:i%2===0,weight:.6,blend:.25},
        {phase:'base',values:delta,weight:.75,end:1.24,solo:i%5===1},
        {phase:'corrective',values:delta,weight:.25,mode:'override'},
        {driver:{part:'hip',ch:'rot.x',from:-180,to:180},values:delta,weight:.45}],
        follow:[{part:'tail',preset:['subtle','loose','natural'][i%3]},{part:'paw',source:'hip',lagFrames:3,strength:.3,limit:28}]},
      cues:[[0,'origin'],{time:.9,id:'crossing'},[1.4,'end'],a.cue('slow','slow',.4),a.cue('freeze','freeze',1.1)],
      events:[{time:.45,name:'footfall',data:{intensity:.5}}]});
    return {clip,source,full,stick:a.joystick({x:clip,y:source,invertX:i%2===1,invertY:i%3===2})};
  }
  const a=create(A),b=create(B);
  near(a.full.tracks,b.full.tracks,'tracks');
  for(const t of [-1,-.1,0,.1,.2,.249,.25,.4,.45,.98,1.1,1.15,1.65,1.99,2,4.1,22]){
    for(const o of [{},{plain:true},{sourceTime:true},{sourceTime:true,plain:true}])
      near(a.full.sample(t,{},o),b.full.sample(t,{},o),'clip '+t);
    near(a.full.time(t),b.full.time(t),'time');
    near(a.full.passed(.8,t),b.full.passed(.8,t),'passed');
    near(a.full.ghosts(t),b.full.ghosts(t),'key ghosts');
    near(a.full.ghosts(t,{mode:'spacing'}),b.full.ghosts(t,{mode:'spacing'}),'spaced ghosts');
    near(a.stick.pose([t,-t]),b.stick.pose([t,-t]),'joystick');
    if(t>=0)near(a.full.eventsBetween(0,t),b.full.eventsBetween(0,t),'events');
  }
}
report();
