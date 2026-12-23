import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/animation/machine.mjs';
import {functions as E} from '../build/animation/events.mjs';
import {functions as P} from '../build/animation/pose.mjs';
import {functions as S} from '../build/animation/presentation.mjs';
import {functions as T} from '../build/animation/timing.mjs';
import {functions as D} from '../build/animation/deform.mjs';
import {animationMachine} from '../web/animation-machine.mjs';
import {animationEvents} from '../web/animation-events.mjs';
import {poses,clips} from '../web/animation-pose.mjs';
import {presentation} from '../web/animation-presentation.mjs';
import {timing} from '../web/animation-timing.mjs';

const {near,random,report}=suite('Layer state machines, timed transitions, event responses, rollback and cross-fades');
const A=original.KIT.anim,B=timing(T,D);
function load(path){
  if(path.startsWith('KIT.anim.animationEvents.'))return events[path.split('.').at(-1)];
  if(path==='KIT.anim.show')return B.show;
  const value=path.split('.').reduce((x,key)=>x[key],original);
  assert.notEqual(typeof value,'function','Unexpected JS dependency '+path);
  return value;
}
Object.assign(B,presentation(S,load),poses(P,T,B,load));
B.clip=clips(P,T,B,load);
const events=animationEvents(E,load),graph=animationMachine(I,E,B,events,load);
B.machine=graph.machine;
B.animationGraph={create:graph.create};
function frame({layers,...output}){
  return {...output,layers:layers.map(({samples,...layer})=>({...layer,
    samples:samples.map(({clip,...rest})=>({...rest,id:clip.id,dur:clip.dur}))}))};
}
function paired(a,b){
  function check(x=a.frame(),y=b.frame()){
    near(frame(x),frame(y),'frame');
    for(const layer of a.definition.layers)near(a.state(layer.id),b.state(layer.id),'state');
    const out={stale:{rot:[180,20,0]}};
    assert.equal(out,b.pose(out));
    near(a.pose(),out,'sampled pose');
    for(const layer of y.layers)for(const sample of layer.samples){
      const def=b.definition.layers.find(x=>x.id===layer.id);
      assert.equal(sample.clip,def.states.find(x=>x.id===sample.state).clip);
    }
  }
  check();
  return {a,b,check,
    advance(dt){check(a.advance(dt),b.advance(dt));},
    fire(id){assert.equal(a.fire(id),a);assert.equal(b.fire(id),b);},
    set(id,x){assert.equal(a.set(id,x),a);assert.equal(b.set(id,x),b);near(a.get(id),b.get(id),'input');},
    enable(index,enabled){a.definition.layers[index].enabled=enabled;b.definition.layers[index].enabled=enabled;},
    reset(){check(a.reset(),b.reset());}
  };
}
const inputs=[{id:'go',type:'trigger'},{id:'speed',type:'number',value:.35},{id:'moving',type:'boolean',value:true}];
const triggers=[{op:'fired',input:'go'}];
function legacy(speed){
  const make=(id,dur,loop,sample)=>({id,dur,loop,sample});
  return {inputs:structuredClone(inputs),layers:[{id:'base',entry:'rest',states:[
    {id:'rest',clip:make('idle',1.5,true,time=>({head:{pos:[time,1,2],rot:[0,0,179]},arm:{stretch:1.25}})),speed},
    {id:'active',clip:make('swing',.75,false,time=>({head:{rot:[time*20,0,-179]},hand:{scale:[.9,1,1.1]}})),speed:-1.3},
    {id:'blank'}],transitions:[
    {from:'rest',to:'active',exitTime:.3,conditions:[{input:'speed',op:'ge',value:.25}]},
    {from:'active',to:'blank',duration:.12,easing:'linear',exitTime:.6},
    {from:'blank',to:'exit',duration:.1,exitTime:.35},
    {from:'any',to:'active',conditions:triggers,duration:0}
  ]},{id:'top',entry:'look',states:[{id:'look',clip:make('look',.7,true,t=>({head:{rot:[10,t,-179]},body:{tag:'listen'}}))},
    {id:'away'}],transitions:[{from:'look',to:'away',duration:.5,conditions:triggers}]}]};
}
for(const speed of [0,1,-2,.75]){
  const p=paired(A.machine(legacy(speed)),B.machine(legacy(speed)));
  for(const dt of [0,.1,.21,.14,.07,.2,.12,.09,.12,.35,.1,.9])p.advance(dt);
  p.reset();
  p.fire('go');
  p.advance(0);
  p.advance(.25);
  p.enable(1,false);
  p.advance(.5);
  p.enable(1,true);
  p.advance(-.1);
  p.advance(.4);
  for(const m of [p.a,p.b]){
    assert.throws(()=>m.bind({}),TypeError);
    assert.throws(()=>m.set('go',true),/not a settable/);
    assert.throws(()=>m.fire('speed'),/not a trigger/);
  }
}
const definition={
  inputs,clips:{
    idle:{dur:1,loop:true,tracks:{'body.pos':[[0,[0,0,0]],[1,[.3,.1,0]]],'head.rot':[[0,[179,-179,20]]]},
      events:[{time:0,name:'begin'},{time:.1,name:'plant',data:{foot:'left'}},{time:.25,name:'release'},
        {time:.4,name:'move'},{time:1,name:'end'}]},
    walk:{dur:.6,loop:true,cues:[[.25,'beat']],events:[{time:.04,name:'turn'},{time:.15,name:'plant'},
      {time:.45,name:'release'}],tracks:{'head.rot':[[0,[-179,179,-10]],[.6,[-176,177,-20]]],'leg.stretch':[[0,.6]]}},
    roll:{dur:.4,events:[{time:.1,name:'plant'},{time:.35,name:'release'}],tracks:{'body.pos':[[0,[.3,1,-1]]]}},
    upper:{dur:.2,loop:true,events:[{time:.1,name:'tap'},{time:.2,name:'beat'}],tracks:{'head.rot':[[0,[10,5,-180]]]}}
  },
  eventBindings:{
    plant:[{type:'contact',action:'plant',contact:'toe'},{type:'sound',cue:'step',gain:.8,contact:'toe'},
      {type:'effect',effect:'shake',settings:{duration:.22,amount:2}}],
    release:[{type:'contact',action:'release',contact:'toe'}],
    tap:[{type:'effect',effect:'flash',settings:{duration:.08,color:[22,128,63]}}]
  },
  layers:[{id:'ground',entry:'still',
    states:[{id:'still',clip:'idle'},{id:'walking',clip:'walk'},{id:'dodge',clip:'roll',speed:-1},{id:'empty'}],
    transitions:[
      {from:'still',to:'walking',duration:.2,on:'move',conditions:[{input:'moving',op:'eq',value:true}]},
      {from:'walking',to:'dodge',duration:.15,on:'turn',easing:'linear'},
      {from:'dodge',to:'still',exitTime:.95,duration:0},
      {from:'any',to:'empty',conditions:triggers,duration:0},
      {from:'empty',to:'still',conditions:triggers,duration:0}
    ]},
    {id:'upper',entry:'head',states:[{id:'head',clip:'upper',speed:-1},{id:'off'}],
      transitions:[{from:'head',to:'off',duration:.15,conditions:[{input:'speed',op:'lt',value:0}]},
        {from:'off',to:'head',duration:.15,conditions:[{input:'speed',op:'ge',value:0}]}]}]
};
function pair(spec=definition){return paired(A.animationGraph.create(spec),B.animationGraph.create(spec));}
const pair1=pair();
for(const dt of [0,.1,.15,.15,.04,.01,.03,.05,.07,.03,.12,.2,.01,.5,1,0,3.25])pair1.advance(dt);
pair1.reset();
pair1.advance(.43);
pair1.enable(0,false);
pair1.advance(.8);
pair1.enable(0,true);
pair1.advance(.05);
pair1.advance(.4);
pair1.set('moving',false);
pair1.set('speed',-.2);
pair1.advance(.25);
pair1.fire('go');
pair1.advance(.1);
pair1.fire('go');
pair1.advance(0);
pair1.set('speed',.5);
pair1.set('moving',true);
for(let i=0;i<30;i++)pair1.advance(random()*.29);
for(const bad of [-1,NaN,Infinity,null,'1']){
  for(const m of [pair1.a,pair1.b])assert.throws(()=>m.advance(bad),RangeError);
  pair1.check();
}
for(const m of [pair1.a,pair1.b]){
  assert.throws(()=>m.set('speed',NaN),TypeError);
  assert.throws(()=>m.set('moving',0),TypeError);
  assert.throws(()=>m.fire('bad'),/not a trigger/);
}
for(const speed of [0,-.5,1.2]){
  const spec=structuredClone(definition);
  spec.layers[0].states[0].speed=speed;
  spec.layers[0].transitions=[{from:'still',to:'exit',exitTime:1.1,duration:.32}];
  const p=pair(spec);
  for(const dt of [0,.2,.4,.8,.05,.2,.4,.5,.8,1.5])p.advance(dt);
}
for(const op of ['eq','ne','gt','ge','lt','le']){
  for(const speed of [-1,0,1]){
    const p=pair({clips:{},inputs,layers:[{id:'gate',entry:'idle',states:[{id:'idle'},{id:'done'}],
      transitions:[{from:'idle',to:'done',duration:0,conditions:[{op,input:'speed',value:0}]}]}]});
    p.set('speed',speed);
    p.advance(.1);
  }
}
// The first layer can have already taken a transition when the second
// layer or a routed response fails. Neither that move nor a trigger
// consumption may survive the failed transaction.
for(const cycle of [false,true]){
  const spec=structuredClone(definition);
  if(cycle)spec.layers[1].transitions=[
    {from:'head',to:'off',duration:0,conditions:[{op:'lt',input:'speed',value:0}]},
    {from:'off',to:'head',duration:0}];
  else spec.eventBindings.tap=Array.from({length:32},()=>({type:'sound',cue:'tone'}));
  const p=pair(spec);
  p.advance(.05);
  p.fire('go');
  if(cycle)p.set('speed',-.1);
  for(const m of [p.a,p.b]){
    const before=frame(m.frame());
    assert.throws(()=>m.advance(cycle?.05:65),cycle?/transition budget/:/active response budget/);
    near(before,frame(m.frame()),'transaction rollback',0);
    assert.equal(m.get('go'),true);
  }
  p.set('speed',.2);
  p.advance(.04);
}
for(const mutate of [
  s=>s.layers[0].states[0].clip='missing',s=>s.layers[0].entry='missing',s=>s.layers[0].states[0].speed=NaN,
  s=>s.layers[0].transitions[0].duration=-1,s=>s.layers[0].transitions[0].on='',
  s=>s.layers[0].transitions[0].conditions[0].op='fired',s=>s.layers[1].id='ground',
  s=>s.inputs[1].value=false,s=>s.inputs.push({...s.inputs[1]}),s=>s.eventBindings.plant[0].action='bad'
]){
  const spec=structuredClone(definition);mutate(spec);
  let error;
  try{A.animationGraph.create(spec);}catch(e){error=e;}
  assert.ok(error);
  assert.throws(()=>B.animationGraph.create(spec),{name:error.name,message:error.message});
}
report();
