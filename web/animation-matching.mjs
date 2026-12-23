import {point,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';
const vec=([x,z])=>({x,z});
const pair=({x,z})=>[x,z];
const vector=(v,n)=>Array.isArray(v)&&v.length===n&&Array.from(v).every(Number.isFinite);
const positive=(v,limit)=>Number.isFinite(v)&&v>0&&v<=limit;
function check(ok,message){
  if(!ok)throw new RangeError('Motion matching: '+message);
}
export function motionMatching(I){
  function bake({feet,time=.24,reach=.34,lift=.26,lead=.58,speeds=[0,.9,1.8,2.7],
    headings=[0,30,60,90,120,150,180,-150,-120,-90,-60,-30],phaseSamples=9}={}){
    check(Array.isArray(feet)&&feet.length>=2&&feet.length<=8&&Array.from(feet).every(f=>vector(f?.home,2)),
      'provide 2–8 feet with finite XZ homes');
    check(positive(time,2)&&positive(reach,10)&&positive(lift,5)&&Number.isFinite(lead)&&lead>=0&&lead<=2,
      'invalid step duration, reach, lift, or lead');
    check(Array.isArray(speeds)&&speeds.length>=2&&speeds.length<=8&&speeds[0]===0&&
      Array.from(speeds).every((s,i)=>Number.isFinite(s)&&s>=0&&s<=20&&(!i||s>speeds[i-1])),
      'provide 2–8 increasing speed bands starting at zero');
    check(Array.isArray(headings)&&headings.length>=3&&headings.length<=24&&headings.includes(0)&&
      Array.from(headings).every(a=>Number.isFinite(a)&&Math.abs(a)<=180)&&
      new Set(headings.map(a=>(((a*Math.PI/180)%(2*Math.PI)+2*Math.PI)%(2*Math.PI)).toFixed(10))).size===headings.length&&
      Number.isInteger(phaseSamples)&&phaseSamples>=3&&phaseSamples<=16,'invalid heading or phase samples');
    const count=feet.length;
    const rig=I.rig(feet.map(f=>vec(f.home)),time,reach,lift,lead,speeds.at(-1));
    const bands=speeds.slice(),angles=headings.map(x=>x*Math.PI/180);
    const swings=I.bake(bands,angles,phaseSamples);
    const starts=I.bake(bands,angles,1);
    function search({phase=0,feet,eligible,velocity,goal,heading}){
      check(Number.isFinite(phase)&&phase>=0&&phase<1&&Array.isArray(feet)&&feet.length===count&&
        Array.from(feet).every(p=>vector(p,3))&&vector(velocity,2)&&vector(goal,2)&&Number.isFinite(heading)&&
        Array.isArray(eligible)&&eligible.length&&Array.from(eligible).every(i=>Number.isInteger(i)&&i>=0&&i<count),
        'invalid entry-pose query');
      const answer=I.search(rig,phase===0?starts:swings,{
        phase,feet:feet.map(point),eligible,velocity:vec(velocity),goal:vec(goal),heading
      });
      return {...answer,score:numberValue(answer.score),landing:pair(answer.landing)};
    }
    return Object.freeze({size:swings.size*count,search});
  }
  function bind({feet,time=.24,reach=.34,lift=.26,lead=.58,ground=()=>0,lifted,planted,motionMatching}={}){
    const options=motionMatching===true?{}:motionMatching;
    check(options&&Object.getPrototypeOf(options)===Object.prototype&&typeof ground==='function','invalid gait settings');
    const {speeds,headings,phaseSamples,intentAngle=24,intentSpeed=.45}=options;
    check(positive(intentAngle,180)&&positive(intentSpeed,20),'invalid steering thresholds');
    const index=bake({feet,time,reach,lift,lead,speeds,headings,phaseSamples});
    const legs=feet.map(({home,group},index)=>({home:home.slice(),group:group||0,index,p:null,from:null,to:null,u:1,lift:0}));
    const gait={feet:legs,steps:0,height:0,match:null,index};
    let swing,intent,previous=-1;
    function floor(x,z){
      const y=ground(x,z);
      check(Number.isFinite(y),'ground must return a finite height');
      return y;
    }
    function start(body,goal,heading,eligible,phase,reason){
      const [x,,z]=body.p,yaw=body.yaw;
      const pose=legs.map(({p})=>{
        const offset=I.rotate({x:p[0]-x,z:p[2]-z},-yaw);
        return [offset.x,p[1]-ground(p[0],p[2]),offset.z];
      });
      const found=index.search({phase,feet:pose,eligible,velocity:pair(I.rotate(vec(body.v??[0,0]),-yaw)),
        goal:pair(I.rotate(vec(goal),-yaw)),heading:I.signed(heading-yaw)});
      const at=I.landing({x,z},vec(found.landing),vec(goal),yaw,time,found.phase,phase);
      const foot=legs[found.foot],velocity=swing?.velocity??[0,0,0];
      swing={foot,velocity,elapsed:0,curve:I.flight(point(velocity),time,phase,lift)};
      foot.from=foot.p.slice();foot.to=[at.x,floor(at.x,at.z),at.z];foot.u=phase;
      gait.match={...found,reason,inputHeading:heading,entry:foot.from.slice(),landing:foot.to.slice(),velocity:velocity.slice()};
      if(reason==='step'){
        previous=foot.index;gait.steps++;
        lifted?.(foot);
      }
    }
    function advance(dt){
      const {foot,curve,elapsed}=swing;
      const next=I.advance(curve,point(foot.from),point(foot.to),elapsed,dt);
      foot.u=next.u;
      if(next.done){
        foot.p=foot.to.slice();foot.lift=0;swing=undefined;planted?.(foot);
        return;
      }
      const p=xyz(next.p),y=floor(p[0],p[2]);
      swing.elapsed=next.elapsed;swing.velocity=xyz(next.velocity);
      if(p[1]<y&&swing.velocity[1]<0)swing.velocity[1]=0;
      p[1]=Math.max(p[1],y);foot.p=p;foot.lift=(p[1]-y)/lift;
    }
    gait.update=(dt,body)=>{
      check(Number.isFinite(dt)&&dt>=0&&dt<=1&&vector(body?.p,3)&&Number.isFinite(body.yaw)&&
        (body.v===undefined||vector(body.v,2)),'invalid body pose, velocity, or elapsed time');
      const goal=body.intent?.v??body.v??[0,0];
      check(vector(goal,2),'invalid steering velocity');
      const heading=body.intent?.yaw??(Math.hypot(...goal)>.03?Math.atan2(...goal):body.yaw);
      check(Number.isFinite(heading),'invalid steering heading');
      const targets=legs.map(foot=>{
        const offset=I.rotate(vec(foot.home),body.yaw);
        const x=body.p[0]+offset.x,z=body.p[2]+offset.z;
        return [x,floor(x,z),z];
      });
      legs.forEach((foot,i)=>{foot.p??=targets[i].slice();});
      const changed=!!intent&&I.changed(heading,intent.heading,vec(goal),vec(intent.goal),intentAngle*Math.PI/180,intentSpeed);
      if(!intent||changed)intent={heading,goal:goal.slice()};
      if(swing){
        if(changed&&swing.foot.u<.76)start(body,goal,heading,[swing.foot.index],swing.foot.u,'steer');
      }else{
        const gaps=legs.map(({p},i)=>Math.hypot(p[0]-targets[i][0],p[2]-targets[i][2]));
        const eligible=I.eligible(gaps,reach,changed,previous);
        if(eligible.length)start(body,goal,heading,eligible,0,'step');
      }
      if(swing&&dt)advance(dt);
      gait.height=legs.reduce((sum,f)=>sum+(f.p[1]-lift*f.lift),0)/legs.length;
      return legs;
    };
    return gait;
  }
  return Object.freeze({bake,bind});
}
