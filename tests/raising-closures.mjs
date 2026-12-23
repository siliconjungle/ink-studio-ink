import {test} from 'node:test';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {mkdtempSync,rmSync,writeFileSync} from 'node:fs';
import {resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import ts from 'typescript';
import {emitClosureInk,inferClosure} from '../scripts/raising/closures.mjs';
import {emitScalarInk} from '../scripts/raising/scalar.mjs';
import {decodeVector} from '../web/geometry-vectors.mjs';

function inner(program){
  const file=ts.createSourceFile('nested.js',program,ts.ScriptTarget.Latest,true,ts.ScriptKind.JS);
  assert.deepEqual(file.parseDiagnostics,[]);
  return file.statements.at(-1).body.statements.at(-1).expression;
}
test('only lexically visible data can be lifted and a callee cannot write it',()=>{
  const src='function scope(scale){const travel=2;return x=>x*scale+travel;}';
  const fn=inner(src);
  assert.throws(()=>emitScalarInk(fn,'f',{link:true}),SyntaxError);
  assert.throws(()=>emitClosureInk(fn,'f',{types:['number'],environment:{x:'number'}}),SyntaxError);
  assert.throws(()=>emitClosureInk(fn,'f',{types:['number'],environment:{missing:'number'}}),SyntaxError);
  assert.throws(()=>emitClosureInk(fn,'f',{types:['number'],environment:{travel:'number'}}),SyntaxError);
  for(const source of [
    'function scope(x){return y=>{x+=y;return x;};}',
    'function scope(x){return y=>x(y);}',
    'function scope(x){return y=>x[missing]+y;}',
    'function scope(x){return y=>{const x=y;return x;};}',
    'function scope(x){return y=>{let c=x;return y+c++;};}',
    'function scope(x){return y=>{const a=x;let x=1;return a;};}',
    'function scope(x){return y=>({x:2}).x+y;}',
    'function scope(x){return y=>{x.a=y;return y;};}',
    'function scope(){const x=1;function add(y){return y+x;}return y=>x+add(y);}'
  ]){
    const fn=inner(source);
    assert.throws(()=>emitClosureInk(fn,'test',inferClosure(fn)),SyntaxError,source);
  }
});
test('changes in the caller are sampled for every invocation',async()=>{
  const inputs=[
    ['function scope(k,s){return x=>x*s+k;}',{s:'number',k:'number'}],
    ['function scope(b){return x=>b.x*x+b.y;}',{b:'{x:number,y:number}'}],
    ['function scope(v){return x=>v[0]*x-v[1];}',{v:'number[2]'}],
    ['function scope(x,flag){return x=>flag?x:-x;}',{flag:'boolean'}],
    ['function scope(x){return y=>({x,y});}',{x:'number'}],
    ['function scope(mode){return x=>mode==="clip"?Math.min(1,x):x;}',{mode:'string'}],
    ['function scope(k){return x=>{x+=k;return x*x;};}',{k:'number'}],
    ['function scope(t){return ()=>t;}',{t:'number'}],
    ['function scope(t){const over=x=>x+1;return y=>over(y)*t;}',{t:'number'}]
  ];
  const dir=mkdtempSync('build/closures-');
  try{
    const src=dir+'/checks.ink',out=dir+'/checks.mjs';
    const programs=inputs.map(([text,environment],index)=>{
      const fn=inner(text),types=fn.parameters.map(()=>'number');
      const result=emitClosureInk(fn,'probe'+index,{types,environment});
      assert.deepEqual(result.inputs,Object.keys(environment));
      assert.deepEqual(result.types,[...types,...Object.values(environment)]);
      return result;
    });
    writeFileSync(src,['module ClosureTests;','import "../../src/js_vectors.ink" as vectors;',
      'import "../../src/js_number.ink" as number;','import "../../src/js_math.ink" as numeric;',
      ...programs.map(p=>p.source)].join('\n'));
    execFileSync(process.env.INK||'ink',['build',src,'--target','javascript','-o',out],{stdio:['ignore','ignore','inherit']});
    const {functions}=await import(pathToFileURL(resolve(out)));
    for(const [i,[text]] of inputs.entries()){
      const factory=Function('"use strict";'+text+';return scope;')();
      const names=inner(text).parent.parent.parent.parameters.map(p=>p.name.text);
      for(const k of [0,1,-1,1.25,Math.PI,42,Number.MIN_VALUE]){
        const scope={k,s:2-k,b:{x:k,y:1-k},v:[1+k,k],x:k,flag:k>1,mode:k>0?'clip':'scale',t:k};
        const fn=factory(...names.map(id=>scope[id]));
        for(const x of [0,-0,1,-3,NaN,-Infinity,1e-308]){
          const args=[...(fn.length?[x]:[]),...programs[i].inputs.map(id=>scope[id])];
          assert.deepEqual(decodeVector(functions['probe'+i](...args)),fn(x),text);
        }
      }
    }
  }finally{rmSync(dir,{recursive:true,force:true});}
});
