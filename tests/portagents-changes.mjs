import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/changes.mjs';
import {installChanges} from '../web/portagents.mjs';

const {near,report}=suite('model change playback'),W=original.KIT.world;
let create;
installChanges({ink(name){assert.equal(name,'portagents_changes');return I;},
  load(path){assert.equal(path,'KIT.world.kernels');return W.kernels;},
  original(path){assert.equal(path,'KIT');return original.KIT;},
  provide(path,fn,{partial}){assert.equal(path,'KIT.world.modelChanges.create');assert(partial);create=fn;}});

// Process-local fixture exercises real typed preparation, remaps and paired processing.
const kind='portagents-test-accumulator';
W.kernels.register(kind,{
  processing:{maxSamples:8,maxWork:100,maxBytes:512},
  inputs:{level:'number',bias:'number'},outputs:{result:'number'},
  prepare({gain},{allocate}){
    const level=allocate('input','Float64Array',8,'input');
    const out=allocate('signal','Float64Array',8,'output');
    const acc=allocate('acc','Float64Array',1,'state');
    return {workPerBlock:1,workPerSample:3,process({start,end,input,output}){
      for(let i=0;i<end-start;i++)out[i]=acc[0]+=gain*level[i]+input.bias;
      output.result=acc[0];
    }};
  }
});
const model=gain=>({format:W.models.format,version:1,id:'fixture',revision:1,seed:7,numerics:{dt:.01,blockSize:6},
  domain:{},parameters:{},initial:{},boundaries:{},operators:{node:{kind,revision:1,config:{gain}}},
  inputs:{level:'node/level',bias:'node/bias'},outputs:{result:'node/result'},probes:{},
  commands:[{tick:4,input:'bias',value:.125}]});
const parameter=(sample,value,duration=0,curve='linear')=>({type:'parameter',sample,parameter:'level',value,duration,curve});
const plan={format:W.modelChanges.format,version:1,id:'edits',initial:'a',variants:{a:model(1),b:model(-2)},
  parameters:{level:{buffer:'input',min:-4,max:4}},outputs:{out:'signal'},changes:[
    parameter(10,2,5),parameter(0,1,7,'smoothstep'),parameter(5,-1,8),
    {type:'swap',variant:'b',policy:'crossfade',sample:8,duration:6},
    {type:'swap',variant:'a',policy:'remap',sample:17,mapping:[{from:'acc',to:'acc',count:1}]},
    {type:'swap',variant:'b',policy:'reset',sample:23}
  ]};
function attempt(call){try{return {value:call()};}catch(e){return {error:[e.name,e.message]};}}
function play(make){
  const log=[],blocks=[];
  const onBlock=(start,end,data,status)=>blocks.push([start,end,Array.from(data.out.slice(0,end-start)),status]);
  let player=make(plan,{onBlock});
  assert(Object.isFrozen(player));
  for(const count of [0,2,4,5,3,5,9]){
    if(player.cursor()===6)player.schedule(parameter(7,3,2));
    player.process(count);
    const saved=player.checkpoint();
    log.push([player.inspect(),saved,player.cursor(),player.capacity]);
    if(player.cursor()===11)player=make(plan,{onBlock,checkpoint:saved});
  }
  log.push(attempt(()=>player.schedule(parameter(1,2))),attempt(()=>player.process(-1)));
  return {blocks,log};
}
const expected=play(W.modelChanges.create),actual=play(create);
assert.deepEqual(actual,expected);
near(expected,actual,'playback',0);
for(const patch of [{initial:'none'},{outputs:{a:'missing'}},{changes:[parameter(0,5)]},
  {changes:[parameter(1,1),parameter(1,2)]},{changes:[...plan.changes,{type:'swap',sample:22,policy:'reset',variant:'b'}]}]){
  const input={...plan,...patch};
  const before=attempt(()=>W.modelChanges.create(input)),after=attempt(()=>create(input));
  assert(before.error);assert.deepEqual(after,before);
}
report();
