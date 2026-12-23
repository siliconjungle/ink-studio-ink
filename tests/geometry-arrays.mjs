import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdirSync,mkdtempSync,rmSync,writeFileSync} from 'node:fs';
import {join,resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import {execFileSync} from 'node:child_process';
import {emitScalarInk} from '../scripts/raising/scalar.mjs';
import {extractFunction} from '../scripts/raising/vectors.mjs';
import {decodeVector} from '../web/geometry-vectors.mjs';

const emit=(fn,types,name='probe')=>emitScalarInk(extractFunction(fn),name,{types,link:true});
const S='number',L='number[]';
test('Array.from and callback guards reject mutation and unproven sizes',()=>{
  for(const [fn,types] of [
    [x=>Array.from({length:x},(_,i)=>i),[S]], [()=>Array.from({length:4097},()=>0),[]],
    [()=>Array.from({length:3}),[]], [()=>Array.from({length:3},x=>x),[]],
    [()=>Array.from({length:4,0:1},(_,i)=>i),[]],
    [Array=>Array.from({length:1},()=>1),[S]], [a=>Array.from(a,x=>x,{}),[L]],
    [a=>Array.from(a,async x=>x),[L]], [a=>Array.from(a,(x,i,r)=>r[i]),[L]],
    [a=>a.map(x=>{const k=k+1;return k+x;}),[L]],
    [a=>a.filter(x=>{x=3;return x;}),[L]],
    [a=>a.map(x=>{if(x>0)return x;}),[L]],
    [a=>a.map(x=>{if(x>0)return true;return x;}),[L]],
    [a=>a.map(x=>{let k;return x;}),[L]], [a=>a.map(x=>{var y=x;return y;}),[L]],
    [x=>Array.from({length:Math.ceil(Math.min(4096.1,x))},()=>0),[S]],
    [x=>Array.from({length:Math.min(2049,x)},(_,i)=>[i,0]),[S]],
    [x=>Array.from({length:x>0?4:x},(_,i)=>i),[S]],
    [x=>{let length=3;length=x;return Array.from({length},()=>0);},[S]],
    [x=>{const a=Array.from({length},()=>0);const length=2;return a;},[S]],
    [x=>Array.from({length:3},(hole,i)=>{if(i>0)return x;return hole;}),[S]],
    [x=>Array.from({length:Math.min(4,x)},(_,i)=>[0,1,2][i]),[S]],
    [()=>Array.from({length:65},()=>Array.from({length:65},()=>1)),[]],
    [(a,b)=>Array.from({length:a.length},(_,i)=>b[i]),[L,L]]
  ])assert.throws(()=>emit(fn,types),SyntaxError,String(fn));
});

test('Array.from, map, reduce and filter compile to typed Ink lists',async t=>{
  const cases=[
    [x=>Array.from({length:4},(_,i)=>[i,x+i]),[S],'number[2][4]'],
    [()=>Array.from({length:0},()=>true),[],'boolean[0]'],
    [()=>Array.from({length:2.8},(_,i)=>i),[],'number[2]'],
    [()=>Array.from({length:-1.5},()=>1),[],'number[0]'],
    [n=>Array.from({length:Math.min(13,n)},(_,i)=>i*i),[S],L],
    [n=>{const width=5,length=width;return Array.from({length},(_,i)=>n+i);},[S],'number[5]'],
    [n=>{const length=Math.min(12,n);return Array.from({length},(_,i)=>[i,n]);},[S],'number[2][]'],
    [n=>Array.from({length:Math.max(1,Math.ceil(Math.min(3,n)))},(_,i)=>[2,3,4][i]),[S],L],
    [n=>Array.from({length:n<0?2:3},(_,i)=>[i,0,n]),[S],'number[3][]'],
    [n=>Array.from({length:Math.min(4,n)},(_,i)=>Array.from({length:4},(_,j)=>i===j)),[S],'boolean[4][]'],
    [x=>Array.from(x),[L],L],
    [x=>Array.from(x,(v,i)=>v+i),[L],L],
    [x=>Array.from({length:x.length},(_,i)=>x[i]-i),[L],L],
    [a=>a.map(x=>{const y=x+1,z=y*y;return z-y;}),[L],L],
    [a=>a.map(x=>{if(x>0){const s=x*x;return s;}const t=x*.5;return t;}),[L],L],
    [a=>a.filter(x=>{const q=x*x;if(q<1)return false;else return q<20;}),[L],L],
    [a=>a.reduce((sum,x)=>{const v=Math.abs(x);return sum+v;},0),[L],S],
    [()=>Array.from({length:4},(_,i)=>Array.from({length:4},(_,j)=>i===j?1:0)),[],'number[4][4]']
  ];
  const body=cases.map(([fn,types,result],i)=>{
    const lowered=emit(fn,types,'arrayRecipe'+i);
    assert.equal(lowered.result,result);
    return lowered.source;
  });
  mkdirSync('build',{recursive:true});
  const dir=mkdtempSync('build/arrays-');
  try{
    const input=join(dir,'arrays.ink'),output=join(dir,'arrays.mjs');
    writeFileSync(input,['module Arrays;','import "../../src/js_vectors.ink" as vectors;',
      'import "../../src/js_number.ink" as number;','import "../../src/js_math.ink" as numeric;',...body].join('\n'));
    execFileSync(process.env.INK||'ink',['build',input,'--target','javascript','-o',output],
      {stdio:['ignore','ignore','inherit']});
    const {functions}=await import(pathToFileURL(resolve(output)));
    let pairs=0;
    for(const [i,[fn,types]] of cases.entries()){
      const samples=types[0]===S?[0,-0,-1,-23,1.9,11,120,NaN,Infinity,-Infinity]:
        [[],[-0,1,2,-23],Array.from({length:73},(_,i)=>Math.sin(i)*6),[NaN,Infinity,-Infinity]];
      for(const sample of samples){
        const args=types.length?[sample]:[];
        assert.deepEqual(decodeVector(functions['arrayRecipe'+i](...args)),fn(...args),String(fn));
        pairs++;
      }
    }
    t.diagnostic('array recipes checked '+pairs);
  }finally{rmSync(dir,{recursive:true,force:true});}
});
