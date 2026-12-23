import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as portlens_frames} from '../build/portlens/frames.mjs';
import {functions as portlens_director} from '../build/portlens/director.mjs';
import {installDirector} from '../web/portlens.mjs';
const {near,report}=suite('Camera rig direction, transitions and obstacle clearance');
const ref=original.KIT.cameraRig.compile,load=p=>p.split('.').reduce((o,k)=>o[k],original);
let compile;
installDirector({load,ink:k=>({portlens_frames,portlens_director})[k],provide(path,fn,{partial}){
  assert.equal(path,'KIT.cameraRig.compile');assert(partial);compile=fn;
}});
const keys=(a,b)=>[{time:0,value:a},{time:1,value:b}];
const settings={targets:{hero:{entity:'actor',offset:[0,.1,.2],fallback:[1,2,3]}},
  rails:{path:{points:[[0,1,4],[1,2,4],[2,1,5]]}},
  shots:{
    portrait:{target:'hero',eye:[1,2,6],focalLength:40,sensorHeight:33,lensBreathing:{reference:3,amount:.15,focus:keys(2,6)}},
    travel:{target:[0,1,0],rail:'path',progress:keys(0,1),projection:'orthographic'},
    orbit:{motion:{type:'orbit',yaw:keys(-1,2),pitch:.5,distance:5},framing:{height:2}},
    dolly:{motion:{type:'dollyZoom',distance:keys(5,9)},framing:{height:3,mode:'lens'}},
    crane:{motion:{type:'crane',eye:keys([0,4,0],[3,2,5])}}
  },
  sequence:[{shot:'portrait',time:0},{shot:'travel',time:1,blend:.5,projectionAt:.25},
    {shot:'orbit',time:2,blend:.5},{shot:'dolly',time:3,blend:.8},{shot:'crane',time:4}],
  avoidance:{start:.3,minDistance:.8,radius:.1,yawOffsets:[0,.2,-.3,.2]}};
function run(make){
  const program=make(settings),rows=[program.duration,program.shots,program.avoidance];
  const resolveTarget=()=>({point:[.2,0,.3],rotation:[1,0,0,0,1,0,0,0,1]});
  for(const time of [0,.5,1,1.05,1.125,1.4,1.9,2.1,2.3,3,3.3,3.9,4,4.6,9]){
    rows.push(program.sample(time),program.sample(time,{resolveTarget}),program.sample(time,{shot:'portrait',channels:{dist:4}}));
    const calls=[];
    rows.push(program.sample(time,{occlusion:q=>{calls.push(q);return calls.length===1?.4:2;}}),calls);
    rows.push(program.sample(time,{clearance:p=>p[1]<.25?Infinity:.1}));
  }
  return rows;
}
near(run(ref),run(compile),'program',0);
for(const value of [{},{shots:{}},{shots:{x:{dist:-2}}},{...settings,duration:1}]){
  assert.throws(()=>ref(value),e=>{
    assert.throws(()=>compile(value),{name:e.name,message:e.message});return true;
  });
}
assert.throws(()=>compile(settings).sample(-1),RangeError);
assert.throws(()=>compile(settings).sample(0,{occlusion:()=>-1}),RangeError);
report();
