import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as G} from '../build/geometry/math.mjs';
import {functions as D} from '../build/animation/deform.mjs';
import {functions as T} from '../build/animation/timing.mjs';
import {timing} from '../web/animation-timing.mjs';
import {math} from '../web/geometry.mjs';
import {deformation} from '../web/animation-deform.mjs';
import ts from 'typescript';
import {generateAnimation,emitNumberTable,signatures as generatedSignatures} from '../scripts/raising/animation.mjs';
import {functions as raised} from '../build/animation/raised.mjs';
import {bindParameters,bindKernel} from '../web/animation-parameters.mjs';
import {signatures} from '../web/animation-signatures.mjs';
import {numberValue} from '../web/numeric-values.mjs';
import {specializeCallArgument,specializeDestination} from '../scripts/raising/parameters.mjs';

const src=new URL('../src/animation_raised.ink',import.meta.url);
const layouts={};
assert.equal(readFileSync(src,'utf8'),generateAnimation(original,layouts),'Regenerate via node scripts/raising/animation.mjs');
assert.equal(readFileSync(new URL('../web/animation-signatures.mjs',import.meta.url),'utf8'),generatedSignatures(layouts));
const {near,vec,number,random,report}=suite('Raised reaction fields, secondary foliage motion and angle wrapping');
function projection(code){
  const file=ts.createSourceFile('project.js','const source='+code,ts.ScriptTarget.Latest,true,ts.ScriptKind.JS);
  assert.equal(file.parseDiagnostics.length,0);
  const fn=file.statements[0].declarationList.declarations[0].initializer;
  return specializeCallArgument(fn,{types:['number'],argument:{callee:'M.add'}}).node.getText();
}
assert.equal(projection('x=>M.add(x*4)'),'(x)=>(x*4)');
assert.equal(projection('xs=>xs.forEach((v,i)=>M.add(v+2,i))'),'(v)=>(v+2)');
function destination(source){
  const file=ts.createSourceFile('stores.js',source,ts.ScriptTarget.Latest,true,ts.ScriptKind.JS);
  assert.equal(file.parseDiagnostics.length,0);
  return specializeDestination(file.statements[0],{types:['number'],width:2});
}
const store=destination('function f(x,out){const a=x+1;out[0]=Math.cos(a);out[1]=x;return out;}');
assert.deepEqual(store.destination,{index:1,width:2});
for(const body of ['out[0]=x;out[1]=out[0];','out[1]=x;out[0]=x;','out[0]=x;out[2]=x;',
  'out[0]=f(x);out[1]=x;','out[0]=Math.random();out[1]=x;','out[0]=x++;out[1]=x;',
  'out[0]=x;out[1]+=x;','const a=out;out[0]=x;out[1]=x;','out[x]=x;out[1]=x;'])
  assert.throws(()=>destination('function f(x,out){'+body+'return out;}'),SyntaxError);
for(const code of ['x=>M.add(other+x)','x=>M.add(h(x))','x=>M.add(x+=1)','x=>M.add?.(x)',
  'x=>M.add(...x)','x=>{M.add(x);M.add(x);}','x=>{x+=1;M.add(x);}','x=>x&&M.add(x)'])
  assert.throws(()=>projection(code),SyntaxError);
const A=original.KIT.deform,B=deformation(D,math(G)),a=original.KIT.anim,b=timing(T,D);
const acts=original.KIT.acts,bindings={P:acts.PERFORMANCE,get F(){return acts.FEEL;}},port={};
for(const kind of [...acts.KINDS,'unknown','']){
  const expected=acts.frames(kind).map(({x,y,sx,sy,r,at})=>[x,y,sx,sy,r,at]);
  near(expected,raised.act_rows(kind),'keyframes '+kind,0);
}
function sampleTable(rows,extra=''){
  const code='const FR={idle:'+rows+'};'+extra+'function sample(id){const rows=FR[id]||FR.idle;return rows;}';
  const file=ts.createSourceFile('sample.js',code,ts.ScriptTarget.Latest,true,ts.ScriptKind.JS);
  assert.equal(file.parseDiagnostics.length,0);
  return emitNumberTable(file.statements.at(-1),{name:'FR',id:'sample',width:2});
}
assert.match(sampleTable('[[1,2]]','FR.stop=FR.idle;Object.keys(FR);'),/pub fn sample\(key:String\)/);
for(const text of ['[]','[[1]]','[[1,2,3]]','[[x,2]]','[[1,f()]]','[[1,,2]]'])
  assert.throws(()=>sampleTable(text),SyntaxError);
for(const extra of ['FR.extra=FR.noSuchKey;','FR.idle=FR.idle;','FR.idle[0][0]=5;',
  'let x=FR.idle;','returnIt(FR);','public.rows=FR;'])
  assert.throws(()=>sampleTable('[[1,2]]',extra),SyntaxError);
for(const [path,signature] of Object.entries(signatures)){
  const [,name]=path.split('.');
  port[name]=bindKernel(raised,signature,bindings);
}
for(const output of [[],new Float32Array(6),new Float64Array(4),new Float64Array(2)]){
  for(let i=0;i<96;i++){
    const args=[i*637,number(2),number(),number()],expected=output.slice(),actual=output.slice();
    original.KIT.dissolve.at(...args,expected);
    assert.equal(port.at(...args,actual),actual);
    near(expected,actual,'dissolve destination',0);
  }
}
const writes=[],proxy=new Proxy([],{set(target,key,value){writes.push(key);target[key]=value;return true;}});
assert.equal(port.at(7,.3,1,0,proxy),proxy);
assert.deepEqual(writes,['0','1','2','3']);
for(const x of [undefined,0,-0,1,.25,-1,NaN,Infinity,-Infinity]){
  for(const t of [0,.001,.05,.14,.18,.25,.85,1.4,30,1e10]){
    near(acts.hitFlash(t,x),port.hitFlash(t,x),'hit flash');
    near(acts.treeFollow(t,x),port.treeFollow(t,x),'tree follow');
    for(const cloud of acts.CLOUDS)near(acts.cloud(cloud,t,x),port.cloud(cloud,t,x),'cloud');
  }
}
const isolated=structuredClone(acts.PERFORMANCE);
const tree=signatures['acts.treeFollow'],follow=bindParameters(raised[tree.id],tree.layout,{P:isolated});
near(acts.treeFollow(.2),follow(.2),'captured tree motion');
isolated.tree.amplitude=0;
assert.equal(Math.abs(follow(.2)),0);
for(const key of ['stretch','stretchX','Scale','scale','scale3','rot','show','scale🌳',''])near(a.multiplies(key),b.multiplies(key),key);
for(const a0 of [0,-0,180,-180,Infinity,-Infinity,NaN,-721,1e86,-1e121,-1e-20,.125,1e-9,Number.MAX_VALUE]){
  near(0x9e3779b9^a0,raised.stage_seed({count:a0}),'stage seed',0);
  near(((a0>>16)&255)+(a0&0xff00)+((a0&255)<<16),raised.palette_color(a0),'palette packing',0);
  near(a0+3*256+197*65536,numberValue(raised.frame_color([a0,3,197])),'frame RGB',0);
  near(Number.isFinite(a0)&&a0>=-.9&&a0<=4,raised.fx_range(a0,-.9,4),'motion FX bounds');
  near(Number.isFinite(a0)&&Math.abs(a0)<=1e4,raised.cage_coordinate(a0),'cage coordinates');
  const phase=a0%3.25;
  near(phase<0?phase+3.25:phase,numberValue(raised.timeline_mod(a0,3.25)),'timeline wrap',0);
  near(Number.isFinite(a0)&&a0>0,raised.route_positive(a0),'route bound');
  near(((a0%2.5)+2.5)%2.5,numberValue(raised.route_mod(a0,2.5)),'route distance wrap',0);
  near(Number.isFinite(a0)&&a0>=0&&a0<=1e12,raised.domain_time(a0),'domain time budget');
  near(Number.isFinite(a0)&&a0>=0&&a0<=1,raised.blocking_weight(a0),'breakdown bias');
  near(a0*a0*(3-2*a0),numberValue(raised.review_smooth(a0)),'review easing',0);
  near(Math.hypot(a0-1,3-a0),numberValue(raised.review_horizontal([a0,2,3],[1,0,a0])),'horizontal drift',0);
  near(Math.hypot(a0-1,3-a0),numberValue(raised.sequence_distance([a0,2,3],[1,0,a0])),'clip root distance',0);
  near([a0-1,0,3-a0],raised.sequence_xz([a0,2,3],[1,0,a0]).map(numberValue),'clip root offset',0);
  near(Math.floor(a0+Number.EPSILON*Math.max(1,Math.abs(a0))*8),numberValue(raised.domain_floor(a0)),'tick floor',0);
  near(a0*Math.PI/180,numberValue(raised.corrective_scale(a0)),'corrective radius',0);
  near(((a0+180)%360+360)%360-180,numberValue(raised.view_angle(a0)),'camera-relative yaw',0);
  for(const a1 of [0,-0,180,-180,Infinity,-Infinity,NaN,-1,1.5,540,123.5,1e140,-1e220]){
    near(Math.abs(a0-a1)<=1e-9+8*Number.EPSILON*Math.max(1,Math.abs(a0),Math.abs(a1)),
      raised.domain_near(a0,a1),'relative clock tolerance');
    near(a.shortAngle(a0,a1),b.shortAngle(a0,a1),'short angle',0);
    near(a.wave(a0,a1,5,2),b.wave(a0,a1,5,2),'wave');
  }
}
for(const motion of [...A.EMOTES,'unknown','',null]){
  for(let i=0;i<128;i++){
    const x=number(),y=number(),time=number(3),k=number(1.5);
    near(A.emoteField(motion,x,y,time,k),B.emoteField(motion,x,y,time,k),motion||'none');
    const o=i%3?{motion,right:vec(),up:vec(),center:vec(),width:.1+random(),height:.1+random(),k,speed:number(2)}:{motion};
    const left=A.emote(o),right=B.emote(o);
    left.t=right.t=time;
    const p=vec();
    near(left(p),right(p),'reaction '+motion);
    if(i%4===0){
      left.k=right.k=0;
      assert.notEqual(right(p),p);
      near(left(p),right(p),'disabled',0);
    }
  }
}
for(const kind of ['grass','bush','tree','unknown']){
  for(let i=0;i<48;i++){
    const o=i%5?{kind,side:vec(),up:vec(),width:.4+random(),height:.3+random(),phase:number(4),wind:number(2)}:{kind};
    const left=A.foliage(o),right=B.foliage(o);
    for(let j=0;j<24;j++){
      left.t=right.t=number(12);
      left.bend=right.bend=vec(2,.25);
      left.impact=right.impact=number(.3);
      const p=vec();
      near(left(p),right(p),kind);
      if(j===2)near(A.jac(left,p),B.jac(right,p),kind+' Jacobian');
    }
  }
}
report();
