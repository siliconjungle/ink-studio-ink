import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsocial/random.mjs';
import {randomness} from '../web/portsocial-random.mjs';
const K=original.KIT,R=K.random,P=randomness(I,K,original.Randomness),s=suite('addressed randomness');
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
s.report();
