import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsocial/sensors.mjs';
import {sensorSources} from '../web/portsocial-sensors.mjs';
const K=original.KIT,R=K.world.sensorSources,P=sensorSources(I,K),s=suite('sensor sources');
function compare(label,fn){
  const run=api=>{try{return {value:fn(api)};}catch(e){return {error:[e.name,e.message]};}};
  const a=run(R),b=run(P);
  assert.deepStrictEqual(b,a,label);
  s.near(a,b,label,0);
  return b;
}
for(const status of [undefined,null,'',false,'broken',1,{}]){
  compare('missing',api=>api.missing(status));
  for(const raw of [null,NaN,Infinity,undefined,{},-0,1,1e100,'0']){
    const detail={x:1};
    compare('reading',api=>api.value(raw,detail,status));
    if(Number.isFinite(raw))assert.equal(P.value(raw,detail,status).detail,detail);
  }
}
const query={
  target:()=>({point:[1.5,2,-4]}),
  probe:field=>({
    gate:{status:'ok',value:true},
    audio:{status:'ok',value:{gain:0.5,levelDb:10}},
    nodes:{status:'ok',value:new Float64Array([0,0,0,-5,3,2])},
    height:{status:'ok',value:5}
  })[field]??{status:'gone'}
};
const context={query,events:[1],inputs:{'in.a':5,'events.a':[2]},wave:{flow:{b:8},pressure:{b:3}}};
function check(kind,source,valid=true){
  const out=compare(JSON.stringify(source),api=>{
    const {read,...data}=api.prepare('a',kind,source);
    return {data,empty:read({}),sample:read(context)};
  });
  assert.equal(!out.error,valid,JSON.stringify(out));
  return out.value;
}
for(const kind of ['event-counter','microphone']){
  check(kind,{kind:'input'});
  check(kind,{kind:'world-events'},kind==='event-counter');
  check(kind,{kind:'input',port:''},false);
}
for(const kind of ['microphone','pressure-tap','flow-meter','unknown'])check(kind,{kind:'wave',probe:'b'},kind!=='unknown');
for(const field of ['height','bad','nodes'])check('generic',{kind:'field',field});
for(const sourceLevelDb of [undefined,-200,250,-201,Infinity]){
  check('microphone',{kind:'acoustic',field:'audio',listener:[0,0,0],emitter:{entity:'a'},sourceLevelDb},
    sourceLevelDb===undefined||sourceLevelDb>=-200&&sourceLevelDb<=250);
}
for(const axis of [undefined,[1,2,3],[1e-11,0,0],[-1,0,0]])for(const equals of [true,false]){
  const data=check('displacement-probe',{kind:'geometry',axis,when:{field:'gate',equals},
    from:{entity:'x'},to:{field:'nodes',node:1},metersPerUnit:2.3});
  assert.equal(data.sample.status,equals?'ok':'unavailable');
}
for(let i=0;i<60;i++){
  const point=j=>[Math.sin(i+j),Math.cos(i-j),i*j];
  check('displacement-probe',{kind:'geometry',from:point(2),to:point(3),axis:i%2?point(1):undefined});
}
check('strain-gauge',{kind:'geometry',from:[0,0,0],to:{field:'nodes',node:5}});
check('strain-gauge',{kind:'geometry',from:[0,0,0],to:{field:'nodes',node:-1}},false);
check('unknown',undefined,false);
s.report();
