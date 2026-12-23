import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync,rmSync,writeFileSync} from 'node:fs';
import {execFileSync} from 'node:child_process';
import {resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import ts from 'typescript';
import {emitScalarInk} from '../scripts/raising/scalar.mjs';
import {specializeParameters} from '../scripts/raising/parameters.mjs';
import {bindParameters} from '../web/animation-parameters.mjs';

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
  const cases=[
    ['function f(x=3,y=x*2){return x+y;}',[N,N],(x=3,y=x*2)=>x+y],
    ['function f(x){return x===undefined?-Infinity:x;}',[N],x=>x===undefined?-Infinity:x],
    ['function f(x){return undefined!==x?x:true;}',['boolean'],x=>x!==undefined?x:true],
    ["function f(x='fall'){return x+'!';}",['string'],(x='fall')=>x+'!'],
    ['const next=x=>x+1;function f(x){x=x===undefined?2:x;return next(x);}',[N],x=>x===undefined?3:x+1],
    ['function f(item,x=4){return item.lo+item.offset.y*x;}',[{lo:N,'offset.y':N},N],(item,x=4)=>item.lo+item.offset.y*x]
  ];
  const entries=cases.map(([src,types],i)=>convert(src,types,{},'params_'+i));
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
      const fn=bindParameters(functions['params_'+i],entries[i].layout);
      for(const x of samples[types[0]]??[{lo:-4,offset:{y:2}}]){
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
    ['let P=T.config;function f(){return P.tree.lag;}',[],P],
    ['const P=T.other;function f(){return P.tree.lag;}',[],P],
    ['const P=T.config;function f(){return P.tree.level;}',[],P],
    ['const P=T.config;function f(){return P.tree;}',[],P]
  ])assert.throws(()=>convert(source,types,captures),SyntaxError,source);
});
