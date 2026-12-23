import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions} from '../build/animation/character.mjs';
import {character} from '../web/animation-character.mjs';

const {near,vec,random,number,report}=suite('Blinks, gaze, overlapping holds, speech, fields and character motion');
const A=original.KIT.anim,B=character(functions);
const defaults=B.faceDefaults();
near(A.faceDefaults(),defaults,'definition');
defaults.blink.at.length=0;
defaults.expressions.neutral.open=2;
near(A.faceDefaults(),B.faceDefaults(),'definitions do not share editor state');
const blink=A.faceDefaults().blink;
for(const t of [-14,-.001,0,.001,.07,.089,.12,.215,.25,.26,2.8,2.94,6.91,10.78,11,14.1]){
  near(A.blinkPulse(t,blink),B.blinkPulse(t,blink),'pulse');
  for(const forced of [-Infinity,0,2.83,t-.07])
    near(A.blink(t,forced,blink),B.blink(t,forced,blink),'blink');
}
for(const cfg of [{},{automatic:false,response:0},{expression:'surprised',gaze:{mode:'pointer',response:7}},
  {expression:'happy',gaze:{mode:'static',response:5}}]){
  const a=A.face(structuredClone(cfg)),b=B.face(structuredClone(cfg)),gaze=b.gaze;
  assert.throws(()=>b.set('unknown mood'),/unknown mood/);
  const eye={open:.8,tilt:.1,gaze:[.4,-.5]};
  const events=[
    {id:'z',time:0,duration:1,part:'eye',faceControl:{open:.2,gaze:[1,2],tilt:-.7,blink:true,release:.4}},
    {id:'a',time:0,duration:1,part:'eye',faceControl:{open:.4,gaze:'clip',tilt:'clip'}},
    {id:'clip',time:.6,duration:.3,part:'eye',lockFace:true},
    {id:'higher',time:.1,duration:.75,part:'eye',faceControl:{priority:1,open:'clip',release:.2}},
    {id:'ignored',time:0,duration:4,part:'other',faceControl:{priority:5,open:100}}
  ];
  const spans=[[-.1,.3],[.5,1],[.9,1.7]];
  for(let i=0;i<=360;i++){
    const dt=i%60?1/30:0,pointer=i%5?vec(2):undefined;
    if(i%17===0){
      const name=['happy','worried','surprised','neutral','focused','sleepy'][i%6];
      a.set(name);assert.equal(b.set(name),b);
    }
    if(i%85===0){a.blink();assert.equal(b.blink(),b);}
    const x=a.step(dt,pointer),y=b.step(dt,pointer),t=i/60;
    near(x,y,'eye state');
    assert.equal(b.gaze,gaze);
    assert.notEqual(y.gaze,gaze);
    if(i%2===0){delete x.expressionOpen;delete y.expressionOpen;}
    near(A.faceControl(eye,x,events,'eye',t),B.faceControl(eye,y,events,'eye',t),'face controls');
    const o=i%4?undefined:{rate:3.4};
    near(A.talk(t,spans,o),B.talk(t,spans,o),'syllables');
  }
}
for(let n=1;n<=4;n++){
  const fields=[
    {kind:'gust',center:vec(n),velocity:vec(n),direction:vec(n),strength:2,radius:5,start:.05},
    {kind:'pulse',radial:true,center:vec(n),speed:4,strength:.8,radius:1.5,decay:0,duration:3},
    {kind:'gust',radial:true,center:vec(n),radius:3,strength:-1,frequency:0},
    {enabled:false}
  ];
  for(let i=0;i<54;i++){
    const p=i?vec(n):fields[1].center,time=i/15;
    const receiver=i%2?{strength:number(3),lag:random()*.4}:undefined;
    near(A.force(fields,p,time),B.force(fields,p,time),'force');
    near(A.response(fields,p,time,receiver),B.response(fields,p,time,receiver),'response');
  }
}
for(let k=0;k<4;k++){
  const p={},q={},s={},t={},u={},v={};
  const drive=[{}, {turnSpeed:10,turnResponse:20,moveSpeed:4}, {turnTolerance:0,moveResponse:0},
    {minDistance:0,maxDistance:1,moveAngle:Math.PI}][k];
  const look=k?{yaw:[-.65,.7],pitch:[-.12,.28],response:5,cone:.35}:{};
  const ground=k?{tilt:.9,at:1.1,height:1.2,y:.4,maxOffset:.65,response:6,maxTilt:.3}:{};
  for(let i=0;i<150;i++){
    const at=i?vec(2):[0,0],target=i?vec(2,5):at,forward=[0,1],dt=i%33?1/60:.4;
    const offset=q.offset,velocity=q.velocity;
    near(A.steer(drive,p,at,forward,target,dt),B.steer(drive,q,at,forward,target,dt),'steering',2e-9);
    if(offset){assert.equal(q.offset,offset);assert.equal(q.velocity,velocity);}
    near(p,q,'body state',2e-9);
    const dir=i%4?vec():[0,0,0];
    near(A.track(look,s,dir,dt),B.track(look,t,dir,dt),'tracking',2e-9);
    near(s,t,'tracking state');
    const contacts=Array.from({length:i%5},()=>vec(2));
    assert.equal(B.support(contacts,ground,v,dt),v);
    near(A.support(contacts,ground,u,dt),v,'planted feet');
  }
}
report();
