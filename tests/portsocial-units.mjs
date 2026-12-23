import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsocial/units.mjs';
import {quantities} from '../web/portsocial-units.mjs';
const ref=original.KIT.quantities,port=quantities(I,original.KIT),s=suite('physical quantities');
assert.equal(ref,original.KIT.procedural.quantities);
function attempt(fn){try{return {value:fn()};}catch(e){return {error:[e.name,e.message]};}}
function compare(name,fn){
  const a=attempt(()=>fn(ref)),b=attempt(()=>fn(port));
  assert.deepStrictEqual(b,a,name);s.near(a,b,name,0);return b.value;
}
for(const unit of ['1','%','Ω','µm','μs','°','°C','Pa','kg*m/s²','mm³','m·s^-1','kg','world','L','dam','degC/m',
  'min','h','N','V','J','cd','mol','°C^0','m^13','m^0','s//kg','',null,42,'Gm^12*Gm^12*Gm^12']){
  const result=compare('unit '+unit,q=>q.unit(unit));
  if(result){assert.equal(result,port.unit(unit));assert.ok(Object.isFrozen(result.dimension));}
  compare('normalize',q=>q.normalize({unit,positive:'up',frame:'local'}));
}
for(const prefix of ['m','u','k','G','da','c'])for(let n=-12;n<=12;n++)
  compare('power',q=>q.unit(prefix+'m^'+n+'/s^2'));
for(const sampleRate of [null,undefined,0,-1,3,29.97,{numerator:60000,denominator:2002},'bad']){
  compare('normalize',q=>q.normalize({unit:'m',sampleRate}));
  compare('equal',q=>q.equalRate(sampleRate,{numerator:30000,denominator:1001}));
  compare('text',q=>q.rateText(sampleRate));
}
for(const ratio of [[1n,2n],[10n,1n],[0n,1n],[1n<<60n,2n],[1n,1n<<1200n]])compare('rate',q=>q.rateValue(ratio));
for(const [a,b] of [['m','cm'],['kg','g'],['rad','deg'],['K','°C'],['V','A'],['m/s','km/h'],['N','kg*m/s^2']]){
  for(const patch of [{},{positive:'up'},{frame:'x'},{kind:'temp'},{sampleRate:60}]){
    const source={unit:a},target={unit:b,...patch};
    for(const options of [{},{sampled:true,convert:true}])compare('link',q=>q.assertLink(source,target,'a','b',options));
    for(const value of [4,-0,NaN,Infinity,'3',[0,2,-1]])compare('conversion',q=>q.converter(source,target)(value));
  }
}
assert.equal(port.converter({unit:'m'},{unit:'cm'})(1),100);
s.report();
