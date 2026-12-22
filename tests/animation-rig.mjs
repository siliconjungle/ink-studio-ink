import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/animation/rig.mjs';
import {skeleton} from '../web/animation-rig.mjs';

const {near,vec,report}=suite('Hierarchical rig, splat covariance and brush frames');
const ref=original.KIT.rig,foot=original.SplatFootprints,port=skeleton(I,foot.setFrames);
function state(r){
  return {names:r.names,bid:r.bid,M:r.M,list:r.list,dirty:r.dirty,free:r.free,D:r.st.D,rows:r.st.rows,frames:r.st.W.splatFootprints?.frames};
}
for(const count of [0,9,900]){
  const n=1025,base=Float32Array.from(vec(n*16,40)),frames=Float32Array.from(vec(count*6,2));
  const stage=()=>({N:n,base,D:base.slice(),rows:new Uint8Array(3),physicsOwned:new Uint8Array(n),
    W:{count:n,splatFootprints:count?foot.layout(count,[],undefined,frames):undefined}});
  function build(factory){
    let end=0,called=0;
    const surface={emit(){called++;}},r=factory({count:()=>end},surface);
    r.resolve=pr=>pr.foo?0:undefined;
    surface.emit({tag:'head'},0,end=300);
    surface.emit({tag:'tail'},end,end=520);
    surface.emit({tag:'skip',foo:1},end,end=523);
    r.own('leg',()=>{end=750;});
    assert.equal(called,3);
    assert.ok(r.has('head')&&!r.has('skip'));
    assert.throws(()=>r.assign('fail',[750]),RangeError);
    assert.equal(r.assign(2,[40,42]),r);
    assert.throws(()=>r.assign(10,[1]),TypeError);
    return r.bind(stage());
  }
  const a=build(ref),b=build(port);
  near(state(a),state(b),'bind');
  for(const r of [a,b]){
    assert.equal(r.assign('horn',new Uint16Array([10,257,750,1024])),r);
    r.assign(0,[58,90]);
    r.free[74]=1;
    r.st.physicsOwned[75]=1;
    assert.throws(()=>r.assign(2,null),TypeError);
    assert.throws(()=>r.assign(2,[-1]),RangeError);
    assert.throws(()=>r.assign(8,[1]),TypeError);
  }
  for(let i=0;i<8;i++){
    const A=vec(9,1.2),B=vec(9,.4),C=vec(9,.7),o=vec(),p=vec(),v=vec();
    for(const r of [a,b]){
      r.st.rows.fill(0);
      r.set('head',A,o,p);
      r.set('absent',B,p,o);
      r.child(2,'head',B,p);
      if(i%2)r.child('leg',2,C,p,v);
      r.child('horn',3,C,v,o);
      r.assign('tail',[1000+i]);
    }
    for(const part of ['head',2,'leg','horn',0]){
      near(a.at(part,v),b.at(part,v),'joint');
      near(a.box(part,j=>j%3),b.box(part,j=>j%3),'extent');
      near(a.box(part,()=>false),b.box(part,()=>false),'empty extent');
    }
    for(const r of [a,b]){r.apply();r.apply();}
    near(state(a),state(b),'apply',0);
  }
  const groups={a:[3,4],b:Int32Array.of(5,6)};
  near(state(ref.fromGroups(stage(),groups)),state(port.fromGroups(stage(),groups)),'groups');
  assert.throws(()=>port.fromGroups(b.st,groups),/already has a rig/);
  assert.throws(()=>port.fromGroups(stage(),{a:[1025]}),RangeError);
}
report();
