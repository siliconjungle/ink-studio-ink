import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/cels.mjs';
import {installCels} from '../web/portagents.mjs';

const {near,report}=suite('mouth exposure sheets'),A=original.KIT.world.mouthCels,B={};
let installed=false;
installCels({ink(name){assert.equal(name,'portagents_cels');return I;},
  load(name){assert(installed);return name.split('.').reduce((value,key)=>value[key],original);},
  provide(name,fn,{partial}){
    const key=name.split('.').pop();assert.equal(name,'KIT.world.mouthCels.'+key);assert(partial&&!B[key]);B[key]=fn;
  }});
installed=true;
function compare(x,y,name){near(x,y,name,0);assert.deepEqual(y,x);}
function failure(fn){try{fn();}catch(e){return [e.name,e.message];}assert.fail('expected rejection');}
const rig={grid:[6,4],origin:[2,1],size:[2,2],rest:'idle',poses:['idle','wide','seal','tongue','round','narrow','smile'],
  bindings:{open:'wide',spread:'smile'},accents:{wide:'smile',round:'wide'},phones:{'ʃ':'seal'}};
const plan={format:A.planFormat,version:1,id:'speaker',rig,utterances:[
  {id:'first',speech:{kind:'ipa',text:'ˈpæ, ʃuː mɪ'},fromSample:50,toSample:3912},
  {id:'second',speech:{kind:'text',text:'the blue sky',fallback:'english'},fromSample:4000,toSample:7921}]};
const samples=new Float32Array(16000),audio={channels:2,sampleRate:8000,samples};
for(let i=0;i<8000;i++)if(i%4000>160&&i%4000<3750)samples[i*2+1]=.42*Math.sin(i*.15)*Math.cos(i*.02);
const raster=(width,height,v)=>({width,height,data:new Uint8ClampedArray(width*height*4).fill(v)});
for(const change of [{},{channel:1},{channel:1,fps:{numerator:24000,denominator:1001}},
  {channel:1,fps:6},{channel:1,fps:120,accentDb:-12},{channel:1,utterances:[{...plan.utterances[0],toSample:212}]}]){
  const input={...plan,...change},sheet=A.build(input,audio),result=B.build(input,audio);
  compare(sheet,result,'build');
  const x=A.open(sheet),y=B.open(result);
  assert(Object.isFrozen(y)&&Object.isFrozen(y.frame(0))&&Object.isFrozen(y.frame(0).phones));
  for(let i=-2;i<=sheet.frames+1;i++)compare(x.frame(i),y.frame(i),'frame');
  for(const t of [-.1,0,.04,.75,1,{numerator:1,denominator:12}])compare(x.sample(t),y.sample(t),'sample');
  const face=raster(6,4,75),cel=raster(2,2,250);
  compare(x.draw(face,cel),y.draw(face,cel),'raster');
  for(const bad of [w=>w.frame(1.5),w=>w.sample(null),w=>w.draw(face,face)])
    compare(failure(()=>bad(x)),failure(()=>bad(y)),'invalid playback');
  compare(failure(()=>A.open(sheet,{approvedOnly:true})),failure(()=>B.open(result,{approvedOnly:true})),'approval');
  for(const hold of result.holds)hold.approval='approved';
  const opened=B.open(result,{approvedOnly:true}),prior=opened.frame(0);
  result.holds[0].pose='edited';result.holds[0].phones.push('extra');
  assert.equal(prior,opened.frame(0));assert.notEqual(prior.pose,'edited');assert(!prior.phones.includes('extra'));
  result.holds[0].from=1;
  compare(failure(()=>A.open(result)),failure(()=>B.open(result)),'discontinuous');
}
for(const patch of [{fps:0},{channel:3},{rig:{...rig,origin:[5,3]}},{utterances:[]},{utterances:plan.utterances.slice().reverse()}])
  compare(failure(()=>A.build({...plan,...patch},audio)),failure(()=>B.build({...plan,...patch},audio)),'bad plan');
report();
