import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync,rmSync,writeFileSync} from 'node:fs';
import {execFileSync} from 'node:child_process';
import {resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import {emitScalarInk} from '../scripts/raising/scalar.mjs';
import {extractFunction} from '../scripts/raising/vectors.mjs';
import {decodeVector,matchesShape} from '../web/geometry-vectors.mjs';

const convert=(fn,types,name='probe')=>emitScalarInk(extractFunction(fn),name,{types});
const L='number[]',S='string[]';
test('variable input sizes never imply valid indices or identical widths',()=>{
  for(const [fn,args] of [
    [a=>a[0],[L]],[a=>a.at(-1),[L]],[a=>a.reduce((x,y)=>x+y),[L]],
    [(a,b)=>a.map((x,i)=>x+b[i]),[L,L]], [([x,y])=>x+y,[L]],
    [x=>x.includes(1),[S]], [a=>a.slice(-1),[L]],
    [a=>a.filter((x,i)=>i===1),[L]], [a=>a.filter(x=>x>1)[0],[L]]
  ])assert.throws(()=>convert(fn,args),SyntaxError,String(fn));
  assert.equal(matchesShape([1,,3],L),false);
  assert.equal(matchesShape([],S),true);
  assert.equal(matchesShape(['a','🌔',''],S),true);
  assert.equal(matchesShape(['a','\ud800'],S),false);
});

test('compiled lists preserve empty, long, mixed-sign and Unicode inputs',async t=>{
  const cases=[
    [a=>a.map((x,i)=>x+a[i]+i+a.length),[L]],
    [a=>a.reduce((x,y)=>x+y,0),[L]],
    [a=>a.filter(x=>x<0).map(x=>-x),[L]],
    [a=>[...a.slice(1,7),...a.slice(3),1],[L]],
    [a=>a.some(x=>!x),[L]], [a=>a.every(x=>x<10),[L]],
    [(a,b)=>a.includes(b),[L,'number']],
    [a=>a.map((x,i)=>a[i]+x),[S]],
    [a=>a.filter(x=>x.startsWith('🌲')),[S]],
    [a=>a.includes('forest')||a.includes('🌲'),[S]]
  ];
  const dir=mkdtempSync('build/list-');
  try{
    const source=dir+'/check.ink',dest=dir+'/check.mjs';
    const programs=cases.map(([fn,types],i)=>convert(fn,types,'check'+i));
    writeFileSync(source,'module Check;\nimport "../../src/js_vectors.ink" as vectors;\nimport "../../src/js_number.ink" as number;\n'+programs.map(p=>p.source).join('\n'));
    execFileSync(process.env.INK||'ink',['build',source,'--target','javascript','-o',dest],{stdio:['ignore','ignore','inherit']});
    const {functions}=await import(pathToFileURL(resolve(dest)));
    const numbers=[-0,-1,0,4,5,NaN,Infinity,-Infinity,9,10,11];
    const texts=['','fog','🌲森','pine','forest','🌲','e\u0301'];
    let checked=0;
    for(const [i,[fn,types]] of cases.entries()){
      const values=types[0]===L?numbers:texts;
      for(const length of [0,1,2,3,4,5,6,9,16,32,255,1025,4099]){
        const a=Array.from({length},(_,j)=>values[j%values.length]);
        for(const sample of types.length>1?numbers:[0]){
          const args=types.length>1?[a,sample]:[a];
          const expected=fn(...args),actual=decodeVector(functions['check'+i](...args));
          assert.equal(matchesShape(actual,programs[i].result),true);
          assert.deepEqual(actual,expected,String(fn)+' '+length);
          checked++;
        }
      }
    }
    t.diagnostic('list inputs checked '+checked);
  }finally{rmSync(dir,{recursive:true,force:true});}
});
