import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/animation/deform.mjs';
import {functions as geom} from '../build/geometry/math.mjs';
import {math} from '../web/geometry.mjs';
import {deformation} from '../web/animation-deform.mjs';
const {near,vec,number,random,report}=suite('Deformation fields, bursts, smears, angle recovery and Jacobians');
const A=original.KIT.deform,B=deformation(I,math(geom));
for(let k=0;k<90;k++){
  const settings=k%5?{base:vec(),height:random()*2+.1,waist:number(),stretch:number(),bend:vec(2),up:vec(),side:k%2?vec():undefined,
    twist:number(4),inflate:number(),arc:number(3),taper:number(),x:vec(),y:vec(),angle:number(2),width:k%2?.8:0,origin:vec(),axis:number(),offset:number()}: {};
  const pcs=Array.from({length:k%9+1},()=>vec());
  const defs=[['body',settings],['squash',vec(),vec(),random()+.1,k%2===0],['fold',settings],['morph',settings],
    ['smear',{dir:vec(),len:1.6,extent:.7,front:vec(),power:k%3?1.6:.3}],
    ['burst',{pieces:pcs,life:1.3,shrink:number(),drag:k%2?0:.8}],['boil',{}]];
  for(const [name,...args] of defs){
    const a=A[name](...args),b=B[name](...args);
    if(a.from){
      const vel=k%5?vec(3,10):[0,0,0],front=vec();
      a.from(vel,front);b.from(vel,front);
      near(a.dir,b.dir,name+'.direction');near(a.len,b.len,name+'.length');
    }
    if(a.piece)for(const t of [-1,0,.2,1,2])near(a.piece(0,t),b.piece(0,t),'burst piece');
    if(a.piece)assert.throws(()=>b.piece(-1),RangeError);
    for(let i=0;i<6;i++){
      const p=vec(3,3);
      if('t' in a)a.t=b.t=number(2);
      near(a(p),b(p),name);
      near(A.jac(a,p),B.jac(b,p),name+'.jac',1e-9);
    }
  }
  const angle=k%10?vec(3,360):[number(90),k%20?90:-90,number(90)],ref=vec(3,400);
  const rotation=A.euler(angle);
  near(rotation,B.euler(angle),'euler');
  near(A.angles(rotation),B.angles(rotation),'angles');
  near(A.angles(rotation,ref),B.angles(rotation,ref),'unwrapped angles');
  const sequence=kit=>kit.chain(null,kit.field(p=>[p[1],1,p[0]]),kit.body(settings));
  const p=vec();
  near(sequence(A)(p),sequence(B)(p),'field chain');
}
assert.throws(()=>B.jac({jacobian:()=>[1,2]},[0,0,0]),TypeError);
report();
