import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/interaction.mjs';
import {installInteraction} from '../web/portagents.mjs';

const {near,report}=suite('interaction state transitions');
const W=original.KIT.world,api={components:{}},aliases={};
installInteraction({ink(name){assert.equal(name,'portagents_interaction');return I;},
  original(path){assert.equal(path,'KIT');return original.KIT;},
  provide(path,fn,{partial=false}={}){
    const fields=path.split('.'),key=fields.at(-1);
    const group=fields[2]==='interactionComponents'?aliases:fields.length===5?api.components:api;
    assert.equal(partial,group!==api);
    assert(!Object.hasOwn(group,key));
    group[key]=fn;
  }});
assert.deepEqual(aliases,api.components);
assert.equal(Object.keys(aliases).length,7);
function attempt(fn){try{return {value:fn()};}catch(e){return {error:[e.name,e.message]};}}
function compare(name,run){
  const before=attempt(()=>run(W.interactions)),after=attempt(()=>run(api));
  assert.deepEqual(after,before,name);near(before,after,name,0);
  return after.value;
}
for(const integrity of [-1,0,NaN,Infinity,1,3,1e30]){
  compare('breakable',({breakable})=>{
    const part=breakable({integrity,breakCue:'snap',impactCue:'bang'});
    return [part.initial,[null,{},part.initial,{remaining:0},{remaining:4}].map(part.validate),
      [undefined,0,NaN,1,10,Number.MIN_VALUE].map(amount=>attempt(()=>part.actions.hit({state:part.initial,args:{amount}}))),
      part.actions.hit({state:{remaining:0}})];
  });
}
for(const ticks of [undefined,-1,'4',0,1,12,Number.MAX_SAFE_INTEGER,Infinity]){
  compare('latch',({latch})=>{
    const part=latch({ticks,onCue:'yes',offCue:'no'});
    return [part.initial,part.validate({active:1}),...[true,false].map(active=>{
      const state={active};
      return [part.actions.press({state}),part.actions.reset({state,timer:'reset'}),part.actions.reset({state,timer:'off'})];
    })];
  });
}
const at=[0,0,0],bounds={min:[-1,-1,-1],max:[1,1,1]};
const invalid={trigger:[{}, {bounds:{min:at,max:[-1,2,3]}}],handle:[{}, {at,value:2}],
  pickup:[{}, {at,range:129}],socket:[{}, {at,accepts:['x','x']}],checkpoint:[{at:{entity:'bad/id'}}],
  timedSwitch:[{ticks:0},{ticks:1.5}],compose:[{}, {id:'test',components:{x:{}}}]};
for(const [name,options] of Object.entries(invalid))
  for(const row of options)compare(name,({components})=>components[name](row));
function assembly(C,routes=[]){
  const components={zone:C.trigger({bounds}),lever:C.handle({at,value:.25}),item:C.pickup({at}),
    slot:C.socket({at,accepts:['item']}),save:C.checkpoint({at}),gate:C.timedSwitch({ticks:5})};
  const part=C.compose({id:'door',point:at,components,routes});
  assert(Object.isFrozen(part)&&Object.isFrozen(components.zone));
  return {components,part};
}
for(const routes of [[{from:'gate/reset',to:'lever/grab'}],[{from:'lever/grab',to:'missing'}],
  [{from:'lever/move',to:'zone/sample'},{from:'zone/sample',to:'lever/move'}]]){
  compare('route validation',({components})=>assembly(components,routes));
}
function play(C){
  const {components,part}=assembly(C,[{from:'lever/grab',to:'gate/press'},{from:'slot/insert',to:'save/activate'}]);
  let state=part.initial,tick=0;
  const events=[part.validate(state),Object.keys(part.actions)];
  const actor={id:'actor',position:[1,0,0],entityHandle:{generation:2}};
  function run(verb,args={},who=actor,timer=null){
    const next=attempt(()=>part.actions[verb]({state,actor:who,args,tick:tick++,timer}));
    events.push(next);
    if(next.value){
      state=next.value.state;
      assert(part.validate(state));
      events.push(part.frame('item',{states:{door:state}}));
    }
  }
  run('zone/sample');run('zone/sample');run('zone/sample',{present:false});
  run('lever/grab',{}, {...actor,position:[1.001,0,0]});run('lever/grab');run('lever/grab');
  run('gate/reset',{},actor,'gate/reset');
  run('lever/move',{value:2});run('lever/move',{value:.25});run('lever/move',{value:1});
  run('lever/release',{}, {...actor,id:'other'});run('lever/release');
  run('item/take');run('slot/insert',{item:'item'});run('slot/insert',{item:'item'});
  run('save/respawn');run('slot/remove');run('item/drop');run('save/activate');
  const saved=state.save.actors['actor@2'];
  events.push(components.save.validate({actors:{'actor@2':{...saved,rotation:[1,0,0,0,1,0,0,0,1]}}}),
    components.save.validate({actors:{'actor@2':{...saved,rotation:[1,0,0,0,1,0,0,0,-1]}}}),
    components.zone.validate({inside:[saved.actor,saved.actor]}),
    components.item.validate({mode:'held',owner:null}),components.slot.validate({item:'constructor'}));
  return events;
}
assert(compare('assembly',({components})=>play(components)).length>30);
assert.deepEqual(play(aliases),play(W.interactionComponents));
compare('anchor query',({components:C})=>{
  const gate=C.timedSwitch({ticks:3,at:{entity:'e'}});
  const part=C.compose({id:'g',components:{gate},query:revision=>revision});
  const states={g:part.initial};
  return [part.frame('gate',{states,revision:{frame:()=>({point:at})}}),
    attempt(()=>part.frame('gate',{states,revision:Promise.resolve({})}))];
});
report();
