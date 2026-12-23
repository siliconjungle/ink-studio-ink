import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsocial/random.mjs';
import {install} from '../web/portsocial.mjs';
const installed={},calls=new Map();
const tracked=Object.fromEntries(Object.entries(I).map(([key,fn])=>[key,(...args)=>{
  calls.set(key,(calls.get(key)??0)+1);
  return fn(...args);
}]));
install({
  ink:name=>name==='portsocial_random'?tracked:{},
  original:key=>original[key],
  provide(path,fn){
    const names=path.split('.'),method=names.pop(),prefix=names.join('.');
    if(['Randomness','KIT.random','KIT.procedural.random'].includes(prefix))(installed[prefix]??={})[method]=fn;
  }
});
assert.equal(calls.size,0,'no Ink work during installation');
const K=original.KIT,R=K.random,P=installed['KIT.random'],s=suite('addressed randomness');
assert.equal(K.procedural.random,R);
for(const name of ['create','from','distribution','correlated','isStream'])assert.equal(original.Randomness[name],R[name]);
function run(fn){try{return {value:fn()};}catch(e){return {error:[e.name,e.message]};}}
function compare(label,fn){
  const a=run(()=>fn(R)),b=run(()=>fn(P));
  assert.deepStrictEqual(b,a,label);
  s.near(a,b,label,0);
  return b.value;
}
const channels=[{name:'a'},{name:'b',distribution:{type:'normal',mean:5}},{name:'c',distribution:{type:'choice',values:[1,'x']}}];
const correlated={channels,correlation:[[1,.25,-.1],[.25,1,0],[-.1,0,1]]};
const recipes=[undefined,{type:'uniform',min:-4,max:9},{type:'integer',min:-2147483648,max:1},
  {type:'integer',min:-2147483648,max:2147483647},{type:'triangular',min:-3,mode:1,max:2},
  {type:'normal'},{type:'normal',min:-2,max:3,mean:1,deviation:2},{type:'normal',bounds:'clamp',min:0},
  {type:'logNormal'},{type:'power',exponent:1.45},{type:'exponential',mean:2,max:3},{type:'bernoulli'},
  {type:'choice',values:[1,{x:[2,3]},null,'x'],weights:[0,1,3,0]},{type:'correlated',...correlated}];
for(const seed of [0,-7,'7','seed/😃','\ud800',Number.MAX_SAFE_INTEGER]){
  for(const recipe of recipes){
    const result=compare(String(seed)+' '+recipe?.type,api=>{
      const root=api.create(seed,{maxDraws:Number.MAX_SAFE_INTEGER}),stream=root.stream('a',3).fork('b');
      const d=api.distribution(recipe);
      assert.equal(api.distribution(d),d);
      assert.equal(stream,root.stream('a',3,'b'));
      const samples=stream.batch(16,d),snap=root.snapshot(),next=stream.next(d);
      const resumed=api.from(snap).stream(...stream.path);
      assert.deepStrictEqual(next,resumed.next(d));
      stream.skip(2).seek(2**40);
      const large=stream.next(recipe),keyed=stream.sample(['a/b','☃',-0],d);
      root.stream('extra').next();
      root.restore(snap);
      const restore=root.snapshot(),order=stream.order([1,'1',['1',2],'a/b',['a','b']]);
      root.reset();
      return {spec:d.spec,cost:d.cost,samples,seed32:stream.seed32,next,large,keyed,snap,restore,order,reset:root.snapshot(),
        quantiles:d.quantile&&[0,1e-6,.02425,.1,.5,.97575,.99999,1].map(u=>d.quantile(u))};
    });
    assert.ok(result);
  }
}
for(const raw of [null,{}, {type:'choice',values:[]},{type:'choice',values:[1],weights:[0]},
  {type:'normal',min:6,max:6.01,mean:-100},{type:'integer',min:.2},{type:'triangular',mode:3}]){
  compare('invalid recipe',api=>api.distribution(raw));
}
for(const correlation of [undefined,[[1]],[[1,0,0],[1,1,0],[0,0,1]],[[1,1,-1],[1,1,1],[-1,1,1]],[[1,1,1],[1,1,1],[1,1,1]]]){
  compare('factor',api=>api.create('x').stream('test').batch(3,api.correlated({channels,correlation})));
}
for(const maxWords of [1,2,5,64])compare('budgets',api=>{
  const root=api.create(1,{maxWords,maxDraws:12,maxStreams:2}),stream=root.stream('a');
  const results=recipes.map(d=>run(()=>stream.batch(2,d)));
  const snap=root.snapshot();
  return {results,snap,errors:[()=>stream.at(-1),()=>stream.order(['a','a']),()=>stream.seek(13),
    ()=>root.restore({...snap,streams:[...snap.streams,...snap.streams]}),()=>api.from({})].map(run),after:root.snapshot()};
});
for(const dimension of [2,3,4])for(const octaves of [1,4,8]){
  const result=compare('spatial',api=>{
    const field=api.spatial(api.create(5).stream('field'),{dimension,octaves,min:-2,max:4,scale:2});
    return Array.from({length:8},(_,i)=>{
      const p=Array.from({length:dimension},(_,j)=>Math.sin(i+j));
      return [field(...p),field.sample(...p),field.gradient(...p)];
    });
  });
  assert.ok(result);
}
for(const value of [null,{},R.create().stream('old')])compare('stream identity',api=>api.isStream(value));
assert.ok(P.isStream(P.create().stream('new')));
for(const recipe of recipes){
  const native=R.distribution(recipe);
  assert.equal(P.distribution(native),native);
  compare('native recipe',api=>api.create('legacy').stream(1).batch(3,native));
}
compare('native nested',api=>api.correlated({channels:[{name:'x',distribution:R.correlated(correlated)}]}));
compare('forged recipe',api=>api.distribution(Object.freeze({spec:{type:'uniform'},cost:2})));
compare('replay handles',api=>{
  const root=api.create('restore',{maxStreams:3}),a=root.stream('a'),b=root.stream('b');
  a.skip(5);
  b.skip(7);
  const other=api.create('restore');
  other.stream('a').skip(2);
  other.stream('c').skip(10);
  root.restore(other.snapshot());
  const snap=root.snapshot();
  assert.equal(root.stream('a'),a);
  other.stream('d').skip(11);
  const failure=run(()=>root.restore(other.snapshot()));
  const after=root.snapshot();
  const result=[a.next(),b.next(),root.stream('c').next()];
  root.restore({...snap,streams:[]});
  return {snap,failure,after,result,reset:root.snapshot(),cursors:[a.cursor,b.cursor]};
});
// Use actual registered aliases, native frozen handles, and native consumers.
for(const [prefix,api] of Object.entries(installed)){
  assert.deepEqual(Object.keys(api).sort(),Object.keys(P).filter(k=>prefix!=='Randomness'||k!=='spatial').sort());
  for(const [name,fn] of Object.entries(api))assert.equal(fn,P[name]);
  assert.equal(api.distribution(),R.distribution());
  const old=R.create('handoff').stream('channel');
  const root=api.create('handoff'),stream=root.stream('channel');
  for(const recipe of recipes){
    const handle=api.distribution(recipe);
    assert.equal(R.distribution(handle),handle);
    assert.equal(Object.isFrozen(handle),true);
    for(const alias of Object.values(installed))assert.equal(alias.distribution(handle),handle);
    const expected=old.batch(6,handle);
    const sample=stream.batch(6,handle);
    assert.deepStrictEqual(sample,expected);
    s.near(expected,sample,prefix+' recipe',0);
  }
  const bundle=api.correlated({channels:[{name:'a',distribution:api.distribution({type:'normal'})}]});
  assert.equal(R.distribution(bundle),bundle);
  calls.clear();
  assert.deepStrictEqual(old.next(bundle),stream.next(bundle));
  for(const method of ['derive','openUnit','normal','correlate','normalValue','cursor']){
    assert.ok(calls.get(method),prefix+' must use Ink '+method+' for a published recipe');
  }
  const resumed=R.from(root.snapshot()).stream(...stream.path);
  assert.equal(R.isStream(resumed),true);
  for(const alias of Object.values(installed)){
    assert.equal(alias.isStream(stream),true);
    assert.equal(alias.isStream(resumed),true);
    assert.equal(alias.isStream({...stream}),false);
    const restored=alias.from(root.snapshot()).stream(...stream.path);
    assert.deepStrictEqual(restored.at(5),resumed.at(5));
    if(alias.spatial){
      const expected=R.spatial(resumed).sample(1,2,3);
      assert.deepStrictEqual(alias.spatial(resumed).sample(1,2,3),expected);
      assert.deepStrictEqual(alias.spatial(stream).sample(1,2,3),expected);
    }
  }
}
assert.equal(Object.keys(installed).length,3);
s.report();
