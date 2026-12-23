import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/animation/acts.mjs';
import {functions as P} from '../build/animation/pose.mjs';
import {functions as S} from '../build/animation/presentation.mjs';
import {functions as T} from '../build/animation/timing.mjs';
import {functions as D} from '../build/animation/deform.mjs';
import {poses,clips} from '../web/animation-pose.mjs';
import {presentation} from '../web/animation-presentation.mjs';
import {timing} from '../web/animation-timing.mjs';
import {actions} from '../web/animation-acts.mjs';

const {near,vec,number,report}=suite('Action keyframes, held poses, authored tracks and spinning clips');
const anim=timing(T,D),load=path=>path.split('.').reduce((x,key)=>x[key],original);
Object.assign(anim,presentation(S,load),poses(P,T,anim,load));
anim.clip=clips(P,T,anim,load);
const A=original.KIT.acts,B=actions(I,anim,load);

for(const sequence of [...Object.values(A.SEQUENCES),[[.1,{}],[.25,{}],[.25,{}],[.9,{}]],[[.6,1],[.2,2]]]){
  for(const t of [-Infinity,-1,0,.15,.55,1,Infinity,NaN,...sequence.map(k=>k[0])])
    assert.equal(A.poseAt(sequence,t),B.poseAt(sequence,t));
}
for(const x of [A,B]){
  assert.throws(()=>x.poseAt([],0),TypeError);
  assert.throws(()=>x.frames('toString'),TypeError);
}
function compareClips(a,b){
  for(const key of ['id','dur','fps','loop','tracks','parents','tools','cues'])near(a[key],b[key],key);
  for(const t of [-3,-.01,0,.04,.2,.46,.7,1,1.2,4].map(x=>x*a.dur))
    near(a.sample(t),b.sample(t),'sample '+a.id);
}
for(const kind of [...A.KINDS,'unknown',undefined]){
  for(const d of [undefined,0,-0,1,-1,2.25,-3.6,NaN,Infinity]){
    const expected=A.frames(kind,d),actual=B.frames(kind,d);
    near(expected,actual,'frames '+kind,0);
    actual[0].x=98765;
    near(expected,B.frames(kind,d),'fresh frames',0);
  }
  for(const o of [undefined,null,{}, {d:-1,along:[0,1,0],keep:false}, {d:0,unit:0,gain:0,dur:.25},
    {d:-.5,part:'hand',gain:1.5,along:vec(),dur:2.125,unit:number(.1),more:{'head.stretch':[[0,1],[2,.8]]},
      parents:{head:'body'},tools:{},cues:[[0,'begin'],[1,'release']]},
    {d:.25,part:'waist',keep:false,along:vec(),unit:number(2),dur:.35}]){
    near(A.tracks(kind,o),B.tracks(kind,o),'tracks '+kind);
    const a=A.clip(kind,o),b=B.clip(kind,o);
    compareClips(a,b);
    if(o?.cues)for(const key of ['tools','parents','cues'])assert.equal(b[key],o[key]);
  }
}
for(const o of [undefined,null,{}, {bob:0,dur:0}, {bob:-.25,part:'prop',dur:2.32}])
  compareClips(A.spin(o),B.spin(o));
for(const direction of [undefined,1,-1,0,.25]){
  for(const seed of [undefined,0,-0,1,.1,-30,-155.3,12345,2**31,1e17,1e60,NaN,Infinity]){
    const origin=vec(),a=A.newLeaf(origin,direction,seed),b=B.newLeaf(origin,direction,seed);
    near(a,b,'seeded leaf '+seed);
    assert.notEqual(b.origin,origin);
  }
}
report();
