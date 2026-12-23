import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portlens/bounce.mjs';
import {installBounce} from '../web/portlens.mjs';

const {near,report,vec,number}=suite('Bounce probes and contribution rules');
const read=path=>path.split('.').reduce((v,k)=>v[k],original);
const api={},pending=new Set(),B='BounceProbes.',C='ContributionRules.';
installBounce({ink:key=>{assert.equal(key,'portlens_bounce');return I;},provide(path,fn){
  assert.equal(typeof read(path),'function');
  assert(!pending.has(path));api[path]=fn;pending.add(path);
}});
assert.equal(pending.size,11);
function compare(path,run){
  pending.delete(path);
  near(run(read(path)),run(api[path]),path,0);
}
const call=(path,...args)=>compare(path,fn=>fn(...args));
function invalid(path,...args){
  let error;
  try{read(path)(...args);}catch(e){error=e;}
  assert(error,path);
  assert.throws(()=>api[path](...args),{name:error.name,message:error.message});
}
for(const count of [0,1,24,96,257,5.5])call(B+'directions',count);
const probe={id:'sky',at:[0,1,0],radius:4,bounds:{min:[-1,-1,-1],max:[2,2,2],feather:.4}};
call(B+'prepare',false);
call(B+'prepare',{probes:[probe],geometry:{sdfs:[{object:'roof',color:'#CCFFAA'}],light:{direction:[0,1,0]}},
  dynamic:{reflect:[{tag:'road'}],emit:[{select:{object:'lamp'}}],lights:['sun']},cast:{include:[{entity:3}]}});
call(B+'prepare',{format:'ink-studio/bounce-probes',version:1,samples:24,
  probes:[{...probe,coefficients:vec(27),open:Array(24).fill(.5)}]});
invalid(B+'prepare',{probes:[probe,probe]});
invalid(B+'prepare',{probes:[probe],cast:{include:[{medium:'x'}]}});
for(let i=0;i<25;i++){
  const d=vec(),rgb=vec(),coeff=vec(27);
  const basis=original.BounceProbes.basis(d);
  call(B+'basis',d);
  compare(B+'basis',fn=>{
    const out=new Float32Array(10);
    assert.equal(fn(d,out),out);
    return out;
  });
  compare(B+'project',fn=>{
    const values=new Float32Array(coeff);
    assert.equal(fn(values,basis,rgb,.7),undefined);
    return values;
  });
  call(B+'influence',probe,d);
  call(B+'influence',probe,new Float32Array(d));
  call(B+'influence',{...probe,bounds:null},vec(10));
  call(C+'axis',{axis:d,origin:rgb});
  call(C+'plane',{along:d,across:rgb,origin:d});
  const layers=Array.from({length:8},(_,j)=>({id:j,alpha:Math.abs(number()),...(j===3&&{transmissionRGB:[.1,.5,.4]})}));
  call(C+'reduce',layers);
}
for(const power of [-8,-4.5,-2,-.7,0,.1])for(const edge of [0,.7,1,2]){
  call(C+'alpha',power,.6,true,edge);
  call(C+'alpha',power,1,false,edge,true);
  call(C+'alpha',power,2,false);
}
for(const mode of [undefined,'legacy','continuous','soft'])call(C+'coverageMode',mode);
invalid(C+'coverageMode','bad');
call(C+'axis',{axis:'x'});
invalid(C+'axis',{axis:[0,0,0]});
call(C+'plane');
invalid(C+'plane',{across:[1,0,0]});
for(const mask of [null,{}, {type:'axis'},...([undefined,null,false,{},'uv',{type:'plane'},{type:'screen'}].map(projection=>({type:'texture',projection})))])
  call(C+'supportsMask',mask);
call(C+'reduce',[]);
call(C+'reduce',[{alpha:.2},{alpha:.5,transmissionRGB:[.3,null,.2]},{alpha:1}],0);
assert.deepEqual([...pending],[]);
report();
