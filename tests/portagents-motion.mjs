import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/motion.mjs';
import {installMotion} from '../web/portagents.mjs';

const {near,report}=suite('motion sound controls'),ref=original.KIT.world.motionSound,api={};
installMotion({ink(key){assert.equal(key,'portagents_motion');return I;},original(key){assert.equal(key,'KIT');return original.KIT;},
  provide(path,fn,{partial}){
    const key=path.split('.').at(-1);
    assert.equal(path,'KIT.world.motionSound.'+key);assert.equal(partial,key!=='mapRange');api[key]=fn;
  }});
function check(key,...args){
  const expected=ref[key](...args),actual=api[key](...args);
  assert.deepEqual(actual,expected,key);near(expected,actual,key,0);return actual;
}
function rejects(key,...args){
  function capture(fn){try{fn(...args);}catch(e){return [e.name,e.message];}assert.fail('expected rejection '+key);}
  const expected=capture(ref[key]),actual=capture(api[key]);
  assert.deepEqual(actual,expected);near(expected,actual,key,0);
}
for(const shape of [undefined,'linear','hold','smoothstep','power'])
  for(const x of [-1,0,.25,.9,1,2]){
    check('mapRange',x,new Float64Array([0,1]),[1,-1],shape,1.7);
    check('mapRange',x,[1,-1],[0,1],shape);
  }
assert(Number.isNaN(api.mapRange(0,[0,0],[1,2])));
const lane={source:'meter',input:[0,10],output:[1,0],attack:.01,release:.03,unit:'volume',fallback:.25};
const plan={format:ref.format,version:1,id:'motion',sampleRate:8000,
  lanes:{linear:lane,smooth:{...lane,shape:'smoothstep',missing:'hold',curve:'hold'},
    pow:{...lane,shape:'power',exponent:1.5,attack:0,release:0}}};
const time=n=>({numerator:n,denominator:8000});
const track=points=>({meter:{format:'ink-studio/sound-measurements',version:1,unit:'m/s',points}});
const points=[{at:time(3),value:2},{at:time(5),value:9,detail:{n:1}},{at:time(9),value:null},
  {at:time(19),value:5,cut:true},{at:time(20),value:null,cut:true},{at:time(35),value:9}];
const measurements=track(points);
const result=check('compile',plan,measurements);
check('compile',plan,track([{at:0,value:null},{at:time(1),value:3,cut:true}]));
for(const sample of [0,1,2,3,4,5,6,9,12,18,19,20,24,34,35,100,8000*3600]){
  const inspect=check('sample',result,{sample});
  check('sample',result,{at:time(sample)});
  for(const [name,row] of Object.entries(inspect.lanes)){
    const observations=result.report[name].observations;
    assert.equal(row.previous,observations.findLast(obs=>obs.sample<=sample)??null);
    assert.equal(row.next,observations.find(obs=>obs.sample>sample)??null);
  }
}
for(const settings of [{},{at:0,sample:1},{sample:-1},{sample:.2},{sample:8000*3600+1},{time:1}])
  rejects('sample',result,settings);
for(const error of [{input:[0,0]},{source:'bad'},{shape:'square'},{exponent:1.1},{output:[1e308,-1e308]},
  {attack:61},{curve:'other'},{release:-1},{missing:'skip'},{unit:''},{fallback:NaN},{bad:true}])
  rejects('compile',{...plan,lanes:{test:{...lane,...error}}},measurements);
rejects('compile',plan,track([{at:0,value:0},{at:{numerator:1,denominator:16000},value:1}]));
rejects('compile',{...plan,sampleRate:7999},measurements);
rejects('compile',plan,track(Array.from({length:2049},(_,i)=>({at:time(i),value:2}))));
rejects('compile',{...plan,lanes:{a:{...lane,fallback:-1e308,output:[1e308,1e308]}}},
  track([{at:0,value:null},{at:time(1),value:1}]));
report();
