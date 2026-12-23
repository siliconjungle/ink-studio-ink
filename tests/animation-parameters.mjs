import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync,rmSync,writeFileSync} from 'node:fs';
import {execFileSync} from 'node:child_process';
import {resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import ts from 'typescript';
import {emitScalarInk} from '../scripts/raising/scalar.mjs';
import {specializeParameters,specializeSamples,specializeMarker,specializeBatch} from '../scripts/raising/parameters.mjs';
import {bindParameters,bindKernel} from '../web/animation-parameters.mjs';

const N='number';
function parse(code){
  const file=ts.createSourceFile('params.js',code,ts.ScriptTarget.Latest,true,ts.ScriptKind.JS);
  assert.equal(file.parseDiagnostics.length,0);
  return file.statements.at(-1);
}
function convert(code,types,captures={},id='candidate'){
  const prepared=specializeParameters(parse(code),{types,captures});
  return {...prepared,...emitScalarInk(prepared.node,id,{types:prepared.types,link:true})};
}
test('defaults preserve argument presence, lexical helpers and typed projections',async t=>{
  const T={feel:{base:2}};
  const cases=[
    ['function f(x=3,y=x*2){return x+y;}',[N,N],(x=3,y=x*2)=>x+y],
    ['function f(x){return x===undefined?-Infinity:x;}',[N],x=>x===undefined?-Infinity:x],
    ['function f(x){return undefined!==x?x:true;}',['boolean'],x=>x!==undefined?x:true],
    ["function f(x='fall'){return x+'!';}",['string'],(x='fall')=>x+'!'],
    ['const next=x=>x+1;function f(x){x=x===undefined?2:x;return next(x);}',[N],x=>x===undefined?3:x+1],
    ['function f(item,x=4){return item.lo+item.offset.y*x;}',[{lo:N,'offset.y':N},N],(item,x=4)=>item.lo+item.offset.y*x],
    ['function f(o={}){return o.k===undefined?5:o.k;}',[{k:N}],(o={})=>o.k===undefined?5:o.k],
    ['function f(o){o=o||{};return (o.rate||3)+(undefined!==o.k?o.k:-1);}',[{k:N,rate:N}],
      o=>{o=o||{};return (o.rate||3)+(undefined!==o.k?o.k:-1);}],
    ['function f(x){const F=T.feel, a=F.base*x;return a;}',[N],x=>T.feel.base*x,
      {F:{source:'T.feel',local:true,fields:{base:N}}}],
    ['function f(x){const F=T.feel;return F.base+x;}',[N],x=>T.feel.base+x,
      {F:{source:'T.feel',local:true,fields:{base:N}}}],
    ["const F=T.feel;function f(key){return (F.byName[key||'idle']||0)+F.base;}",['string'],
      key=>(T.feel.byName[key||'idle']||0)+T.feel.base,
      {F:{source:'T.feel',fields:{base:N},lookups:{byName:{key:'key',fallback:'idle',type:N}}}}]
  ];
  const entries=cases.map(([src,types,,captures],i)=>convert(src,types,captures,'params_'+i));
  const dir=mkdtempSync('build/params-');
  try{
    const inFile=dir+'/params.ink',dest=dir+'/params.mjs';
    writeFileSync(inFile,'module Parameters;\nimport "../../src/js_number.ink" as number;\n'+entries.map(e=>e.source).join('\n'));
    execFileSync(process.env.INK||'ink',['build',inFile,'--target','javascript','-o',dest],{stdio:['ignore','ignore','inherit']});
    const {functions}=await import(pathToFileURL(resolve(dest)));
    const samples={number:[undefined,0,-0,1,-.25,NaN,Infinity,-Infinity],boolean:[undefined,true,false],
      string:[undefined,'','wind','🌱']};
    let count=0;
    for(const [i,[,types,expected]] of cases.entries()){
      const fn=bindParameters(functions['params_'+i],entries[i].layout,{get F(){return T.feel;}});
      const options=[undefined,{},...samples.number.map(k=>({k,rate:k}))];
      if(i===7)options.push(false,null);
      for(const x of samples[types[0]]??(types[0].k?options:[{lo:-4,offset:{y:2}}])){
        T.feel={base:count/4,byName:{idle:count/8,wind:-1.25}};
        for(const y of samples[types[1]]??[undefined]){
          assert.deepEqual(fn(x,y),expected(x,y));
          count++;
        }
      }
    }
    t.diagnostic(count+' parameter combinations');
  }finally{rmSync(dir,{recursive:true,force:true});}
});

test('unsupported parameter and capture behavior fails before generation',()=>{
  const P={P:{source:'T.config',fields:{'tree.lag':N}}};
  const table={P:{...P.P,lookups:{gain:{key:'key',fallback:'idle',type:N}}}};
  const local=convert('function f(x){let undefined=2;return x===undefined?2:x;}',[N]);
  assert.deepEqual(local.layout,[{kind:'argument',index:0,type:N}]);
  for(const [source,types,captures] of [
    ['function f(...x){return x[0];}',[N]],
    ['function f(x){x=1;return x===undefined?2:x;}',[N]],
    ['function f(x){return x.bad;}',[{ok:N}]],
    ['function f(x){x.ok=2;return x.ok;}',[{ok:N}]],
    ['function f(x){return x.ok();}',[{ok:N}]],
    ['function f(x){return x["name"];}',[{name:N}]],
    ['function f(x){return x.constructor;}',[{constructor:N}]],
    ['function f(o={k:2}){return o.k;}',[{k:N}]],
    ['function f(o){const k=o.k;o=o||{};return k;}',[{k:N}]],
    ['function f(o){o=o||{k:2};return o.k;}',[{k:N}]],
    ['function f(o){return o.other===undefined?1:0;}',[{k:N}]],
    ['function f(){const P=T.config;return P.tree.lag;}',[],P],
    ['function f(){return P.tree.lag;const P=T.config;}',[],{P:{...P.P,local:true}}],
    ['let P=T.config;function f(){return P.tree.lag;}',[],P],
    ['const P=T.other;function f(){return P.tree.lag;}',[],P],
    ['const P=T.config;function f(){return P.tree.level;}',[],P],
    ['const P=T.config;function f(key){return P.gain[key];}',['string'],table],
    ["const P=T.config;function f(key){return P.gain[key||'fall'];}",['string'],table],
    ["const P=T.config;function f(key){key='wind';return P.gain[key||'idle'];}",['string'],table],
    ["const P=T.config;function f(key){return P.gain[key||'idle']();}",['string'],table],
    ['const P=T.config;function f(){return P.tree;}',[],P]
  ])assert.throws(()=>convert(source,types,captures),SyntaxError,source);
});

test('live sampler calls preserve order, guard boundaries, scratch vectors and capture updates',async()=>{
  const config={types:[N,'number[2]',N],callback:1,captures:{P:{source:'T.config',fields:{strength:N}}}};
  const plan=expr=>specializeSamples(parse('const P=T.config;const f='+expr+';').declarationList.declarations[0].initializer,config);
  for(const expr of [
    '(p,head,d)=>{const a=head(P.strength);return a[0];}',
    '(p,head,d)=>{const a=head(p,0);return a[0];}',
    '(p,head,d)=>{const a=head(p++);return a[0];}',
    '(p,head,d)=>{const a=head(p);return head(d)[0];}',
    '(p,head,d)=>{const a=head(p),b=head(a[0]);return b[0];}',
    '(p,head,d)=>{if(p>0)return 1;else return 2;}'
  ])assert.throws(()=>plan(expr),SyntaxError);
  const {sampler,result,callback,arity,width}=plan(
    '(p,head,d)=>{if(p<=0||p>=1)return 0;const a=head(p*.5),b=head(p+.5);return (b[0]-a[1])*d*P.strength;}');
  const points=emitScalarInk(sampler.node,'samples',{types:sampler.types});
  const finish=emitScalarInk(result.node,'finalize',{types:result.types});
  const dir=mkdtempSync('build/params-');
  try{
    const input=dir+'/sample.ink',output=dir+'/sample.mjs';
    writeFileSync(input,'module Samples;\nimport "../../src/js_number.ink" as number;\n'+
      'import "../../src/js_vectors.ink" as vectors;\n'+points.source+'\n'+finish.source);
    execFileSync(process.env.INK||'ink',['build',input,'--target','javascript','-o',output],{stdio:['ignore','ignore','inherit']});
    const {functions}=await import(pathToFileURL(resolve(output)));
    const P={strength:1},log=[],tmp=[0,0];
    const fn=bindKernel(functions,{id:'finalize',layout:result.layout,
      sampler:{id:'samples',layout:sampler.layout,callback,arity,width}},{P});
    assert.equal(fn(0),0);
    assert.equal(fn(1),0);
    const sample=t=>{log.push(t);P.strength+=1;tmp[0]=t;tmp[1]=-t;return tmp;};
    assert.equal(fn(.25,sample,2),(.75+.75)*2*3);
    assert.deepEqual(log,[.125,.75]);
    assert.throws(()=>fn(.25,()=>{throw Error('fixture');}),/fixture/);
    assert.equal(fn(.75,t=>new Float64Array([t,t*2]),2),(1.25-.75)*2*3);
  }finally{rmSync(dir,{recursive:true,force:true});}
});

test('nullable contact markers only write through on a successful transition',()=>{
  const config={types:[{at:N,p:'number[3]'},N],marker:{index:0,field:'at'}};
  const prepare=body=>specializeMarker(parse('const f=(x,t)=>{'+body+'};').declarationList.declarations[0].initializer,config);
  const plan=prepare('if(x.p[1]<0&&x.at===null)x.at=t;return x.at!==null?t-x.at:0;');
  assert.equal(plan.layout.filter(input=>input.kind==='marker').length,2);
  assert.doesNotMatch(plan.node.getText(),/\.at\b|\bnull\b/);
  const calls=[];
  const read=bindKernel({fixture:(...args)=>{
    calls.push(args);
    return {written:calls.length===2,value:.5,result:'contact'};
  }},{id:'fixture',layout:plan.layout,marker:plan.marker});
  const row={p:new Float32Array([0,-1,0]),at:null};
  assert.equal(read(Object.freeze({...row}),.1),'contact');
  assert.equal(read(row,.5),'contact');
  assert.equal(row.at,.5);
  read(row,.9);
  assert.equal(row.at,.5);
  const presence=plan.layout.findIndex(input=>input.kind==='marker'&&input.type==='boolean');
  assert.deepEqual(calls.map(values=>values[presence]),[false,false,true]);
  for(const body of [
    'x.at=t;return t;',
    'if(t>0)x.other=t;return x.at;',
    'if(t>0)x.at=t;if(t<0)x.at=0;return x.at;',
    'if(t>0)x.at=t;x.at=0;return x.at;',
    'if(t<0)return t;if(t>0)x.at=t;return x.at;'
  ])assert.throws(()=>prepare(body),SyntaxError);
});

test('Array.from queries preserve empty guards, ToLength and increasing callback indices',async()=>{
  const prepare=(body,limit=7)=>specializeBatch(parse('const f=(n,t)=>{'+body+'};').declarationList.declarations[0].initializer,
    {types:[N,N],limit});
  const source='t=t||2;if(t<0)return [];const a=t+1;return Array.from({length:n||3},(_,i)=>{const x=i*a;return x+t;});';
  for(const limit of [0,-1,4097,2.5])assert.throws(()=>prepare(source,limit),SyntaxError);
  for(const body of ['return Array.from(n,(_,i)=>i);','return Array.from({length:n},()=>0);',
    'return Array.from({length:n},(_,i)=>i,{});','if(t<0)return [1];return Array.from({length:n},(_,i)=>i);'])
    assert.throws(()=>prepare(body),SyntaxError);
  const {query,result,limit,arity}=prepare(source);
  const measure=emitScalarInk(query.node,'count_items',{types:query.types});
  const fill=emitScalarInk(result.node,'fill_items',{types:result.types});
  const dir=mkdtempSync('build/params-');
  try{
    const input=dir+'/chunks.ink',output=dir+'/chunks.mjs';
    writeFileSync(input,'module Chunks;\nimport "../../src/js_number.ink" as number;\n'+
      'import "../../src/js_math.ink" as numeric;\nimport "../../src/js_vectors.ink" as vectors;\n'+
      measure.source+'\n'+fill.source);
    execFileSync(process.env.INK||'ink',['build',input,'--target','javascript','-o',output],{stdio:['ignore','ignore','inherit']});
    const {functions}=await import(pathToFileURL(resolve(output)));
    const fn=bindKernel(functions,{id:'fill_items',layout:result.layout,
      batch:{id:'count_items',layout:query.layout,limit,arity}});
    const expected=(n,t)=>{
      t=t||2;
      if(t<0)return [];
      const a=t+1;
      return Array.from({length:n||3},(_,i)=>{const x=i*a;return x+t;});
    };
    for(const n of [-Infinity,-4.5,-0,0,1,6,7,8,10.5,14,15,64,NaN,undefined]){
      for(const t of [-1,0,.25,2,undefined])assert.deepEqual(fn(n,t),expected(n,t));
    }
    assert.deepEqual(fn(8),expected(8));
    assert.deepEqual(fn(Infinity,-1),[]);
    assert.throws(()=>fn(Infinity),RangeError);
  }finally{rmSync(dir,{recursive:true,force:true});}
});
