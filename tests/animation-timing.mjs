import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as T} from '../build/animation/timing.mjs';
import {functions as D} from '../build/animation/deform.mjs';
import {functions as N} from '../build/animation/noodle.mjs';
import {functions as G} from '../build/geometry/math.mjs';
import {math} from '../web/geometry.mjs';
import {noodles} from '../web/animation-noodle.mjs';
import {timing} from '../web/animation-timing.mjs';
import {numberValue} from '../web/numeric-values.mjs';

const {near,vec,number,random,report}=suite('Animation curves, springs, paths, graph evaluation and transported frames');
const ref=original.KIT.anim,A=timing(T,D),before=original.KIT.deform,B=noodles(N,T,A,math(G).V);
for(const name of [...ref.EASES,'in','out','bounce','elastic','back','unknown']){
  for(let i=-2;i<105;i++){
    const t=i/100,b=i%2?vec(4):undefined;
    near(ref.ease(t,name,b),A.ease(t,name,b),name);
    const keys=[[0,[1,3],name,b],{time:.4,value:[-1,8],easing:'linear'},{t:1,v:[0,-4]}];
    near(ref.keys(keys,t),A.keys(keys,t),'tuple and record keys');
    near(ref.param(keys,t),A.param(keys,t),'keyed params');
  }
}
for(let trial=0;trial<48;trial++){
  const points=Array.from({length:2+trial%6},()=>vec(2+trial%2,4));
  const options={closed:trial%3===0,curve:trial%7?number():0,steps:trial%6+1};
  const a=ref.path(points,options),b=A.path(points,options);
  near(a.length,b.length,'length');
  near(a.points,b.points,'cardinal path');
  for(let k=0;k<12;k++){
    const d=number(2*a.length);
    near(a.at(d),b.at(d),'path sample');
    const args=[...vec(3,12),random()*.2,trial%4?random()*32:0,[.15,.8,1,1.3,4][k%5]];
    near(ref.spring(...args),A.spring(...args),'spring');
    const time=number(2),keys=[[0,7,8],[.4,9,-2],[1,8,0]];
    near(ref.poseAt(time,keys),A.poseAt(time,keys),'pose');
    near(ref.shortAngle(...args),A.shortAngle(...args),'shortAngle');
    const m={mode:k%3?'timed':'wave',duration:.85,easing:'out-back',pingpong:k%2,x:keys,scaleY:2,rotation:-3};
    near(ref.dynamic(m,time),A.dynamic(m,time),'dynamic');
  }
  const opts={from:vec(),to:vec(),right:trial%2?vec():undefined,samples:trial%2?32:18,
    points:Array.from({length:4},()=>vec(3,1.3)),volume:trial%3!==0,twists:vec(4,200),turn:number(45),widths:vec(4,2)};
  const old=before.noodle(opts),now=B.noodle(opts);
  near(old.span(),now.span(),'noodle span');
  const keys=[{t:.7,v:old.pose(),ease:'step'},{t:1.4,v:{...old.pose(),widths:vec(4),points:opts.points.map(()=>vec())}}];
  for(let k=0;k<12;k++){
    const p=vec(),t=number(2);
    near(before.spinePoint(opts.points,t),B.spinePoint(opts.points,t),'spine point');
    near(old(p),now(p),'transported frame');
    const settings={loop:k%2===0,lag:.2,spring:number()};
    const l=before.noodleAt(old,keys,t,settings),r=B.noodleAt(now,keys,t,settings);
    near(l,r,'lagged handles');
    if(k%3===0){old.set(l);now.set(r);}
  }
}
for(const op of ['add','sub','div','mul','mod','pow','sin','cos','sqrt','min','max','abs','exp','clamp','smooth','lt','gt','gte','eq','and','or','not']){
  const expr=['if',['var','show'],[op,['var','n.x'],.7,1.3],['var','missing']];
  const run=A.expr(expr);
  for(let i=0;i<32;i++){
    const vars={show:true,n:{x:number(2)}};
    near(ref.run(expr,vars),numberValue(A.run(expr,vars)),op);
    near(ref.run(expr,vars),numberValue(run(vars)),op);
  }
}
assert.throws(()=>A.run(['var','thing.constructor'],{}),/reserved/);
assert.throws(()=>A.run(['var','missing'],{}),/unknown variable/);
assert.throws(()=>A.expr(['unknown',1]),/unknown operator/);
report();
