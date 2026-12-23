import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portlens/paint.mjs';
import {installPigments} from '../web/portlens.mjs';
const ref=original.KIT.paint,api={},load=p=>p.split('.').reduce((o,k)=>o[k],original);
const {near,report}=suite('Spectral paint mixing, books and gradients');
installPigments({load,ink:k=>{assert.equal(k,'portlens_paint');return I;},provide(path,fn,{partial}){
  assert(partial);api[path.split('.').at(-1)]=fn;
}});
const view=({snapshot,...paint})=>[paint,snapshot()];
function compare(key,...args){
  near(view(ref[key](...args)),view(api[key](...args)),key,0);
}
for(const id of ref.presets)compare('preset',id);
const spectrum={reflectance:[.1,.9,.33],scattering:[1,.5,2],wavelengths:[360,530,780],strength:4};
for(const def of ['#113355',spectrum,{absorption:.1,scattering:0},[.8,.2,.9],new Float32Array([.1,.5,.3])])
  compare('swatch',def);
const blue=api.preset('blue');
assert.equal(api.swatch(blue),blue);
assert(Object.isFrozen(blue.reflectance));
compare('mix',[{paint:{preset:'red'},weight:3},spectrum,{paint:'#113355',weight:1e38}],{name:'test'});
for(const t of [0,.17,1]){
  compare('shade',spectrum,t);
  compare('tint',{preset:'green'},t,{preset:'yellow'});
}
function recipe(p){
  const book=p.book({teal:{mix:[{paint:'a',weight:3},{paint:'b'}]},a:{preset:'blue'},b:spectrum});
  const gradient=p.gradient({steps:8,stops:[{at:0,paint:book.get('teal')},{at:.4,paint:book.get('a')},{at:1,paint:book.get('b')}]});
  assert.equal(p.gradient(gradient),gradient);
  return [book.names,book.snapshot(),view(book.mix(['a','b'])),gradient.rgb,gradient.hex,gradient.snapshot(),
    [-1,.1,.4,.6,1].map(t=>view(gradient.sample(t)))];
}
near(recipe(ref),recipe(api),'book/gradient',0);
for(const [key,args] of [['swatch',[{scattering:1}]],['preset',['missing']],['mix',[[{paint:spectrum,weight:0}]]],
  ['tint',[spectrum,-1]],['shade',[spectrum,1.01]],['book',[{a:'b',b:'a'}]],['gradient',[{stops:[]}]]]){
  assert.throws(()=>ref[key](...args),error=>{
    assert.throws(()=>api[key](...args),{name:error.name,message:error.message});return true;
  });
}
report();
