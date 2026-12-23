import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/animation/reactions.mjs';
import {functions as raised} from '../build/animation/raised.mjs';
import {bindParameters} from '../web/animation-parameters.mjs';
import {signatures} from '../web/animation-signatures.mjs';
import {reactionPlayers} from '../web/animation-reactions.mjs';

const {near,random,number,report}=suite('Reaction queues, gesture priority, action clocks and contact holds');
const A=original.KIT.acts;
const envelope=signatures['acts.envelope'];
const load=path=>path==='KIT.acts.envelope'&&envelope?
  bindParameters(raised[envelope.id],envelope.layout,{get F(){return A.FEEL;}}):
  path.split('.').reduce((x,key)=>x[key],original);
const B=reactionPlayers(I,load);

for(const row of A.REACTIONS){
  assert.equal(row,B.reaction(row.id));
  for(const k of [undefined,.2,1,1.5,-2,0,NaN]){
    for(const age of [-1,0,.02,.3,.42,.62,.8,1.1,1.55,2.5,number(4)]){
      const ev={id:row.id,age,intensity:k};
      near(A.accent(ev),B.accent(ev),'gesture '+row.id);
    }
  }
}
for(const ev of [null,undefined,{},false,{id:'confused'},{id:'absent',age:1}])
  near(A.accent(ev),B.accent(ev),'missing gesture');
for(const x of [A,B]){
  assert.equal(x.reaction('unknown'),undefined);
  assert.throws(()=>x.emotes().trigger('unknown'),/unknown reaction: unknown/);
  assert.throws(()=>x.reactions().trigger('left','unknown',0),/unknown combat reaction unknown/);
  assert.throws(()=>x.clock('unknown'),/unknown action unknown/);
}
const queueView=({active,queue,sequence})=>({active,queue,sequence});
const a=A.emotes(),b=B.emotes(),queue=b.queue;
for(let i=0;i<160;i++){
  const row=A.REACTIONS[i%A.REACTIONS.length],enqueue=i%19!==0;
  const intensity=[undefined,-1,0,.72,1,2,NaN,-Infinity,'1.2',null][i%10];
  const o={enqueue,intensity,expression:i%3?'':'laugh'};
  assert.equal(a,a.trigger(row.id,o));
  assert.equal(b,b.trigger(row.id,o));
  near(queueView(a),queueView(b),'queued '+i);
  const dt=i%43===0?24:i%7===0?3.4:i%23===0?-1:random()*.5;
  const active=b.active,out=b.update(dt);
  near(a.update(dt),out,'after advance '+i);
  if(active&&out?.sequence===active.sequence)assert.equal(active,out);
  near(queueView(a),queueView(b),'queue state '+i);
  assert.equal(queue,b.queue);
  if(i%61===60){a.clear();b.clear();near(queueView(a),queueView(b),'cleared');}
}
near(a.update(Infinity),b.update(Infinity),'drain');
const left=A.reactions(),right=B.reactions();
for(const side of ['left','right']){
  for(const [kind,now] of [['hurt',0],['ready',.1],['dodge',.4],['death',.4],['hit',.55],['victory',1]]){
    near(left.trigger(side,kind,now),right.trigger(side,kind,now),'combat trigger');
    near(left.events,right.events,'priority');
    for(const time of [now-.2,now,now+.1]){
      const frame=right.at(side,time);
      near(left.at(side,time),frame,'combat frame');
      if(frame)assert.equal(frame.event,right.events[side]);
    }
  }
  near(left.at(side,5),right.at(side,5),'expired');
  near(left.events,right.events,'retired');
}
left.clear();right.clear();
near(left.events,right.events,'cleared combat');
const clockView=({kind,time,hold,hit,effort,finished})=>({kind,time,hold,hit,effort,finished});
for(const kind of [undefined,...Object.keys(A.ACTION.duration)]){
  for(const phase of [undefined,0,-.3,.39,.515,.55,.98,1.1,NaN]){
    const x=A.clock(kind,phase),y=B.clock(kind,phase);
    near(clockView(x),clockView(y),'clock start');
    const dur=A.ACTION.duration[x.kind];
    for(const dt of [-1,0,dur*.39,dur*(A.ACTION.contact[x.kind]-.39),.001,.044,.05,.25,1,10,10]){
      near(x.advance(dt),y.advance(dt),'clock events '+kind);
      near(x.phase(),y.phase(),'phase '+kind);
      near(clockView(x),clockView(y),'clock '+kind);
    }
  }
}
report();
