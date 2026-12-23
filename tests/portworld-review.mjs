import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portworld/review.mjs';
import {installReview} from '../web/portworld-review.mjs';

const {near:compare,report}=suite('portworld-review');
const near=(a,b,key)=>compare(a,b,key,0);
const lookup=key=>key.split('.').reduce((v,k)=>v[k],original);
const methods=new Map(),partial=new Set(),tested=new Set();
installReview({ink:name=>{assert.equal(name,'portworld_review');return I},original:lookup,load:lookup,
  provide(path,fn,{partial:incomplete=false}={}){
    assert(!methods.has(path));
    assert.equal(typeof lookup(path),'function');
    methods.set(path,fn);
    if(incomplete)partial.add(path);
  }});
function pair(name){
  const key='KIT.world.'+name;
  assert(methods.has(key));
  tested.add(key);
  return [lookup(key),methods.get(key)];
}
function test(name,...args){
  const [before,after]=pair(name);
  let expected;
  try{expected=before(...args)}catch(error){
    assert.throws(()=>after(...args),{name:error.name,message:error.message});
    return;
  }
  const actual=after(...args);
  near(expected,actual,name);
  return actual;
}
function outcome(fn){
  try{return fn()}catch(error){return {name:error.name,message:error.message}}
}

const W=original.KIT.world,kind='portworld-test-review';
W.kernels.register(kind,{
  processing:{maxSamples:8,maxWork:100,maxBytes:512},
  inputs:{gain:'number'},outputs:{result:'number'},
  prepare(config,{allocate}){
    const out=allocate('signal','Float64Array',8,'output');
    const acc=allocate('acc','Float64Array',1,'state');
    return {workPerBlock:1,workPerSample:3,process({start,end,input,output}){
      for(let i=0;i<end-start;i++)out[i]=acc[0]+=input.gain;
      output.result=acc[0];
    }};
  }
});
const model={format:W.models.format,version:1,id:'test',revision:1,seed:5,numerics:{dt:.01,blockSize:6},
  domain:{},parameters:{},initial:{},boundaries:{},operators:{node:{kind,revision:1,config:{}}},
  inputs:{gain:'node/gain'},outputs:{result:'node/result'},probes:{},
  commands:[{tick:1,input:'gain',value:.5},{tick:4,input:'gain',value:-1},{tick:9,input:'gain',value:2}]};
const block='blockReview.',options={samples:24,blocks:[3,6,11],buffers:['signal']};
const ref=test(block+'capture',model,options);
assert.equal(ref.tracks.signal.values[0],.5);
for(const path of ['live','offline']){
  const run=fn=>{
    const blocks=[],play=fn(model,{path,onBlock:(a,b)=>blocks.push([a,b])});
    const out=[play.cursor(),play.capacity,play.process(0),play.process(3)];
    const checkpoint=play.checkpoint();
    out.push(checkpoint,play.process(15),play.snapshot(),play.seek(4),play.snapshot(),play.seek(10,{checkpoint}));
    play.restore(checkpoint);
    out.push(play.process(2),play.checkpoint(),play.drainEvents(),play.queues(),outcome(()=>play.seek(2,{checkpoint})),
      outcome(()=>play.process(-1)),outcome(()=>play.restore({...checkpoint,version:2})));
    play.reset();
    return [out,blocks,play.cursor()];
  };
  near(...pair(block+'playback').map(run),path);
  near(...pair(block+'prepareCapture').map(fn=>{
    const job=fn(model,{...options,path});
    const out=[outcome(()=>job.trace())];
    while(job.step())out.push(job.cursor());
    const trace=job.trace();
    assert.equal(trace,job.trace());
    return [...out,trace];
  }),path+' capture');
}
const plan={format:W.blockReview.format,version:1,samples:24,buffers:['signal'],
  cases:[{id:'left',blocks:[2]},{id:'right',path:'live',blocks:[5,8]}]};
assert.equal(test(block+'review',model,plan).report.status,'exact');
test(block+'review',model,{...plan,cases:[]});
test(block+'capture',model,{...options,blocks:[]});
test(block+'prepareCapture',model,{...options,buffers:['bad']});
test(block+'playback',model,{eventCapacity:0});
for(const value of [1e-9,Number.MAX_VALUE,Infinity,NaN,'bad',0,-0]){
  const candidate=structuredClone(ref);
  candidate.tracks.signal.values[2]=value;
  test(block+'compare',ref,candidate,{tolerance:{absolute:2}});
  test(block+'review',model,plan,candidate);
}
for(const signed of [true,false]){
  const before=structuredClone(ref),after=structuredClone(ref);
  before.tracks.signal.values[0]=Number.MAX_VALUE;
  after.tracks.signal.values[0]=-Number.MAX_VALUE;
  if(signed)after.checkpoint.outputs.result=-0;
  test(block+'compare',before,after,{tolerance:{absolute:1e308,relative:1}});
}
test(block+'compare',ref,ref,{tolerance:{relative:2}});
const aligned='alignedReview.compare',settings={id:'audio',to:2,traces:{main:{source:'track'}}};
const track=(samples,startSample=0)=>({sampleRate:48000,startSample,channels:{value:samples}});
const samples=Array.from({length:4000},(_,i)=>i*.025);
for(const [offset,index,delta] of [[0,0,0],[0,2100,.5],[0,3999,.001],[3,4,.1],[5000,2,2]]){
  const other=samples.slice();
  other[index]+=delta;
  const sources={reference:{track:track(samples)},candidate:{track:track(other,offset)}};
  const review=test(aligned,settings,sources);
  assert(review);
  test(aligned,{...settings,traces:{main:{source:'track',tolerance:{absolute:.003}}}},sources);
}
test(aligned,{},null);
{
  const actor='actorPerformance.',clip={duration:1,tracks:{root:[{time:0},{time:1,angle:.5,translate:[.25,.5]}]}};
  const plan={format:W.actorPerformance.planFormat,version:1,id:'story',cast:{
    left:{actor:{id:'driver'},label:'Jo',sockets:{grip:'hand'},gestures:{wave:clip}},
    right:{actor:'Kim',expressions:{smile:clip}}},props:{tool:{transform:{position:[1,2,3]}}}};
  const cues=[
    ['cast','right',{visible:false}],['prop','tool',{actor:'left',socket:'grip'}],
    ['dialogue','left',{text:'Ready?',duration:1}],['dialogue','right',{text:'Ready.',duration:.75}],
    ['gesture','left',{clip:'wave',duration:.5}],['expression','right',{clip:'smile'}],
    ['prop','tool',{actor:null,visible:false}],['other','unused',{}]
  ].map(([kind,target,detail],index)=>({kind,target,detail,time:index===6?1:0,id:'cue'+index}));
  const track={format:W.presentationCues.format,version:1,id:'story',cues};
  const sheet=test(actor+'project',track,plan);
  assert.equal(sheet?.presentationCues.cues.length,7);
  test(actor+'project',{presentationCues:track},plan);
  test(actor+'project',track,{...plan,props:{tool:{node:'right'}}});
  test(actor+'project',track,{...plan,cast:{...plan.cast,left:{actor:'Jo'}}});
  test(actor+'open',{...sheet,format:'bad'});
  const run=fn=>{
    const api=fn(sheet);
    const samples=[0,.25,.5,.75,.999,1,2].map(t=>api.sample(t));
    assert.equal(samples[0].caption,'Jo: Ready?\nright: Ready.');
    assert(Object.isFrozen(samples[0].cast.left.pose));
    return [api.duration,api.dialogue,api.timeline(),samples,outcome(()=>api.sample(-1))];
  };
  near(...pair(actor+'open').map(run),'performance');
  const api=pair(actor+'open')[0](sheet);
  const definition={nodes:{left:{sockets:{hand:{}}},right:{},tool:{}}};
  for(const time of [0,1]){
    near(...pair(actor+'scene').map(fn=>fn(definition,api.sample(time)).snapshot()),'scene');
  }
  test(actor+'scene',{nodes:{}},api.sample(0));
  const recording=W.runtime.create({id:'town'}).recording();
  const [before,after]=pair(actor+'replay');
  near(await before(recording,plan),await after(recording,plan),'replay');
  for(const fn of [before,after])await assert.rejects(fn(recording,{}),/Expected a version 1 actor performance plan/);
}
{
  const compile='domains.compile',trace='domains.trace';
  const node=x=>({kind:'junction',at:[x,0,0]});
  const tube=(from,to,path='straight')=>({from,to,path,geometry:'pipe',sampling:{samples:4,contours:true}});
  const raw={format:W.domains.format,version:1,id:'canal',revision:2,
    nodes:{a:node(0),b:node(2),c:node(7),extra:node(-10),left:node(-5),right:node(-3)},
    paths:{straight:{guides:[]},first:{points:[[0,0,0],[2,0,0]]}},
    geometries:{pipe:{source:{kind:'contours',banks:{left:[[0,-1],[1,-2]],right:[[0,1],[1,2]],depth:1}}}},
    tubes:{main:tube('a/center','b/center','first'),branch:tube('b/center','c/center'),side:tube('left/center','right/center')},
    ports:{entry:{kind:'inlet',socket:'a/center'}},
    observations:{first:{tube:'main',section:0},end:{tube:'main',t:1},middle:{tube:'main',distance:1},port:{socket:'c/center'}}};
  const domain=test(compile,raw,{snapshot:{world:'town',tick:1}});
  assert.equal(domain.components.length,3);
  const section=test(trace,domain,'main/0');
  assert.notEqual(section.section,domain.tubes.main.sections[0]);
  assert(Object.isFrozen(section.section));
  for(const key of ['main/01','main/2','main/-1','main/1e2','missing/4','main/4','main/1.2','main'])
    test(trace,domain,key);
  for(const patch of [{maxWork:1},{nodes:{}},{observations:{bad:{tube:'main',t:1.01}}},
    {observations:{bad:{tube:'main',distance:'0'}}},{paths:{...raw.paths,first:{points:[[0,0,0],[3,0,0]]}}}])
    test(compile,{...raw,...patch});
  const mapped={...raw,nodes:{...raw.nodes,b:{kind:'junction',at:{entity:'gate'},sockets:{aux:{offset:[0,2,0]}}}}};
  assert(test(compile,mapped,{query:{frame:()=>({point:[2,0,0],rotation:[0,-1,0,1,0,0,0,0,1]})}}));
  test(compile,mapped);
}
{
  const name='aggregatePopulation.cohorts',settings={model:'cohorts',cell:5,goalCell:10};
  const profiles={walkers:{speed:2,mode:'walk'},fixed:{speed:0,mode:'walk'}};
  for(const cell of [-1,0,Infinity,'3'])test(name,{...settings,cell},{profiles});
  const run=fn=>{
    const out=[],calls=[];
    let blocked=false;
    const api=fn(settings,{profiles,contacts:true,bounds:{min:[-2,-2,-2],max:[6,6,6]},
      fit:({dt},profile,p)=>{calls.push([dt,profile,p]);return p},validateState:()=>{},
      blockedCoarse:(from,to,r)=>{calls.push([from,to,r]);return blocked},
      occupants:(roster,position)=>W.agentStorage.order(roster).map(slot=>position(slot.id,W.agentStorage.read(roster,slot).position))});
    const agents={};
    for(let i=0;i<8;i++)agents['unit'+i]={entity:'actor'+i,position:[i*.4-1,0,0],direction:[1,0,0],goal:[5,1,0],
      mode:'walk',species:i===7?'fixed':'walkers',radius:.25,...(i===5?{orders:{priorTask:null}}:{})};
    const state={agents,decisions:{ready:true}},base=api.reduce(state);
    api.validate(base);
    assert(Object.isFrozen(base.groups));
    blocked=true;
    assert.equal(api.step(base,{dt:.1}),base);
    blocked=false;
    const next=api.step(base,{dt:.75}),done=api.step(next,{dt:12});
    for(const snapshot of [base,next,done]){
      api.validate(snapshot);
      out.push(snapshot.groups,snapshot.memberGroup,api.output(),api.describe(snapshot),api.measure(snapshot,true),
        api.fields.population({state:snapshot}),api.fields.decisions({state:snapshot}),api.fields.contacts(),
        api.occupancyRows(snapshot),[...api.poseEntities(snapshot)],api.pose(snapshot,'actor1'),api.pose(snapshot,'unknown'));
      const expanded=api.expand(snapshot);
      assert.deepEqual(Object.keys(W.agentStorage.rows(expanded.roster)),Object.keys(agents));
      out.push(expanded,api.measure(expanded,false));
    }
    out.push(outcome(()=>api.validate({...next,memberGroup:{}})),
      outcome(()=>api.validate({...next,groups:[...next.groups,next.groups[0]]})),api.reduce({agents:{}}));
    return [out,calls];
  };
  near(...pair(name).map(run),'cohorts');
}
{
  const clock='clockMapping.',source={clock:{},words:[
    {id:'start',text:'one',from:0,to:.5},{id:'edge',text:'two',from:.5,to:2},{id:'after',text:'three',from:2,to:3}]};
  const raw={format:W.clockMapping.format,version:1,id:'cuts',clock:{},sources:{sound:source},
    clips:[{id:'clip',source:'sound',in:.25,out:2,at:1,duration:3},{id:'repeat',source:'sound',in:.5,out:1,at:5}],
    cues:{global:{at:.1,preset:'fade'},begin:{at:{word:'edge'},preset:'talk',source:'sound'},
      outside:{at:{word:'edge',edge:'end'},preset:'stop',source:'sound'},
      unknown:{at:{event:'missing'},preset:'stop',source:'sound'},absent:{at:{word:'bad'},preset:'stop',source:'sound'}}};
  const mapped=test(clock+'map',raw);
  assert.equal(mapped.cues.length,3);
  assert.equal(mapped.issues.length,3);
  assert.equal(mapped.words.length,3);
  const timeline=test(clock+'timeline',mapped);
  assert(Object.isFrozen(timeline.presentationCues.cues));
  near(...pair(clock+'read').map(fn=>{
    const value=fn(mapped);
    assert.equal(value.cues[0],mapped.cues[0]);
    const T=original.KIT.procedural.takeTime;
    return [value.cues,T.describe(value.clock,T.position(value.clock,{tick:1}))];
  }),'clock');
  for(const row of [{beatId:'invalid'},{at:{...mapped.cues[0].at,seconds:4}}]){
    const invalid={...mapped,cues:[{...mapped.cues[0],...row}]};
    test(clock+'read',invalid);
    test(clock+'timeline',invalid);
  }
  test(clock+'map',{...raw,clips:[{...raw.clips[0],duration:0}]});
  test(clock+'map',{...raw,cues:{invalid:{at:1e10,preset:'bad'}}});
}
{
  const play=pair(block+'playback');
  near(...play.map(fn=>{
    const events=[];
    let session;
    session=fn(model,{retainEvents:true,onBlock:()=>events.push(outcome(()=>session.process(0)))});
    session.process(10);
    const before=session.checkpoint();
    const failure=outcome(()=>session.seek(15,{checkpoint:{...before,version:5}}));
    assert.deepEqual(session.checkpoint(),before);
    return [events,failure,session.drainEvents()];
  }),'reentrancy and rollback');
  const huge=Number.MAX_VALUE;
  const sources={reference:{track:track([huge,0])},candidate:{track:track([-huge,0])}};
  for(const relative of [1,2]){
    const reviewed=test(aligned,{...settings,traces:{main:{source:'track',tolerance:{relative}}}},sources);
    assert.equal(reviewed.report.status,relative===1?'diverged':'incomplete');
  }
}
assert.equal(tested.size,methods.size);
console.log('Compared review paths',tested.size,'partial',partial.size);
report();
