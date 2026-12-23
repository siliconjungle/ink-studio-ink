import {test} from 'node:test';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {mkdtempSync,rmSync,writeFileSync} from 'node:fs';
import {join,resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import ts from 'typescript';
import {emitScalarInk} from '../scripts/raising/scalar.mjs';
import {decodeVector} from '../web/geometry-vectors.mjs';

function convert(src,id='probe',types=['number']){
  const file=ts.createSourceFile('probe.js',src,ts.ScriptTarget.Latest,true,ts.ScriptKind.JS);
  return emitScalarInk(file.statements.at(-1),id,{types,link:true});
}

test('reject unknown arity, shadowed names, recursion, effects and forward references',()=>{
  for(const src of [
    'function calc(Number){return Number.EPSILON;}',
    'function calc(x){const Infinity=x;Infinity=7;return Infinity;}',
    'function calc(x=4){return x;}',
    'function calc(x){return typeof unknown;}',
    'const f=(a,b)=>b;function calc(x){return f(x);}',
    'const f=(a=b,b=3)=>a;function calc(x){return f();}',
    'const f=(a=Math.random())=>a;function calc(x){return f();}',
    'const f=(a=f())=>a;function calc(x){return f();}',
    'const f=(a,...b)=>a;function calc(x){return f(x);}'
  ])assert.throws(()=>convert(src),SyntaxError,src);
});

test('compiled helpers bind omitted values and preserve exact numeric constants',async()=>{
  const cases=[
    'const lift=(a,b=a,c=b+Number.EPSILON)=>{a+=2;return b+c;};function calc(x){return lift(x);}',
    'const f=(a,b=2,c=4)=>a*b+c;function calc(x){return f(x)+f(x,0)+f(x,-2,0);}',
    'const f=(a=true,s="ink")=>a?s:"";function calc(x){return f(x>0)+f();}',
    'function calc(x){return {min:Number.MIN_VALUE,max:Number.MAX_VALUE,eps:Number.EPSILON,x:Number.NaN};}',
    'function calc(x){return [Number.MAX_SAFE_INTEGER,Number.MIN_SAFE_INTEGER,Number.NEGATIVE_INFINITY,Number.POSITIVE_INFINITY];}',
    'function calc(x){return [Infinity,-Infinity,NaN,x];}',
    'function calc(x){return typeof x==="number"&&typeof [x]==="object"&&typeof {x}==="object";}',
    'function calc(NaN){return NaN;}',
    'const f=(a,b={v:a})=>b.v;function calc(x){return f(x);}'
  ];
  const dir=mkdtempSync('build/defaults-');
  try{
    const src=join(dir,'defaults.ink'),out=join(dir,'defaults.mjs');
    const code=cases.map((s,i)=>convert(s,'probe'+i).source);
    writeFileSync(src,['module Defaults;','import "../../src/js_vectors.ink" as vectors;',
      'import "../../src/js_number.ink" as number;','import "../../src/js_math.ink" as numeric;',...code].join('\n'));
    execFileSync(process.env.INK||'ink',['build',src,'--target','javascript','-o',out],{stdio:['ignore','ignore','inherit']});
    const {functions}=await import(pathToFileURL(resolve(out)));
    for(const [i,s] of cases.entries()){
      const expected=Function('"use strict";'+s+';return calc;')();
      for(const x of [0,-0,1,-1,NaN,Infinity,-Infinity,Number.MIN_VALUE,Number.MAX_VALUE,.25,-1e-7]){
        assert.deepEqual(decodeVector(functions['probe'+i](x)),expected(x),s);
      }
    }
  }finally{rmSync(dir,{recursive:true,force:true});}
});
