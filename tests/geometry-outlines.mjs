import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {outlines} from '../web/geometry-outlines.mjs';
import {functions as monotone} from '../build/geometry/monotone.mjs';
import {functions as exterior} from '../build/geometry/exterior.mjs';

const {near,random,number,report}=suite('Monotone envelopes and fitted exterior outlines');
const P=original.KIT.procedural,A=P.geometry,B=outlines(monotone,exterior,P.data);
const box=(x,y,w,h)=>[[x,y],[x+w,y],[x+w,y+h],[x,y+h]];
const circle=(x,y,r,n)=>Array.from({length:n},(_,i)=>[x+r*Math.cos(2*Math.PI*i/n),y+r*Math.sin(2*Math.PI*i/n)]);
const square=box(-1,-1,2,2),diamond=[[-2,0],[0,-1],[2,0],[0,1]];
const ledge=[[-1,-1],[1,-1],[1,0],[2,0],[2,1],[-.75,1],[-.75,.2],[-1,.2]];
const cut=[[-1,-1],[1,-1],[1,1],[.5,1],[.5,-.5],[-.5,-.5],[-.5,1],[-1,1]];

function compare(name,outline,required){
  function run(api){
    try{return {value:api[name]({outline,required})};}
    catch(error){return {type:error.name,message:error.message,code:error.code};}
  }
  const a=run(A),b=run(B);
  near(a,b,name,0);
  if(a.value)assert.ok(Object.isFrozen(b.value)&&b.value.every(Object.isFrozen));
  return b;
}
const mono=(outline,required)=>compare('fitMonotoneOutline',outline,required);
const ext=(outline,required)=>compare('fitExteriorOutline',outline,required);
for(const outline of [square,diamond,ledge,ledge.slice().reverse(),cut,cut.slice().reverse(),circle(0,0,1,19)]){
  for(const required of [null,outline,square,diamond,ledge,cut,box(1,-.3,1,.7),box(.1,.1,.3,.4),box(2,2,1,1)]){
    mono(outline,required);
    ext(outline,required);
  }
}
assert.equal(ext(square,box(2,0,1,1)).code,'DISCONNECTED_PROFILE');
assert.match(ext(square,box(1,1,1,1)).message,/pinch/);
assert.equal(ext(square,box(1,-.5,1,1)).value.length,8);
assert.match(mono(cut).message,/horizontally monotone/);
assert.match(mono(square,box(0,0,1,2)).message,/within/);
for(const bad of [null,false,[],[[0,0],[1,0],[1,NaN]],[[0,0],[1,0],[1,0],[0,1]],
  [[0,0],[1,0],[2,0]],[[0,0],[2,2],[2,0],[0,2]],circle(0,0,1,129)]){
  mono(bad);
  ext(bad);
  mono(square,bad);
  ext(square,bad);
}
for(let i=0;i<100;i++){
  const a=box(number(),number(),.2+random(),.2+random()),b=box(number(),number(),.4+random(),.4+random());
  ext(a,b);
  ext(circle(0,0,1,5+i%8),circle(number(),number(),.3+random(),5+i%11));
  const curve=n=>{
    const left=[],right=[];
    for(let j=0;j<=n;j++){
      left.push([-.2-random(),j/n]);
      right.push([.2+random(),j/n]);
    }
    return left.concat(right.reverse());
  };
  const m=curve(2+i%6),n=curve(4+i%7);
  assert.ok(mono(m,n).value);
  ext(m,n);
}
report();
