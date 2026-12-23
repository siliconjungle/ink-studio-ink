import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync,readFileSync,writeFileSync,unlinkSync,rmdirSync} from 'node:fs';
import {fileURLToPath,pathToFileURL} from 'node:url';
import {execFileSync} from 'node:child_process';
import {createRequire} from 'node:module';
import {join} from 'node:path';
import {emitScalarInk} from '../scripts/raising/scalar.mjs';
import {extractFunction,inferVectorTypes,vectorShape} from '../scripts/raising/vectors.mjs';
import {generateGeometry} from '../scripts/raising/geometry.mjs';
import {decodeVector,matchesShape,vectorBindings,vectorKernels} from '../web/geometry-vectors.mjs';
import {functions} from '../build/geometry/vectors.mjs';

const reference=createRequire(import.meta.url)('ink-studio').load();
const convert=(fn,types,id='kernel')=>emitScalarInk(extractFunction(fn),id,{types});
const V='number[3]',U='number[2]',M='number[3][2]';
function same(actual,expected,label){
  if(Array.isArray(expected)){
    assert.ok(Array.isArray(actual),label);
    assert.equal(actual.length,expected.length,label);
    for(let i=0;i<expected.length;i++)same(actual[i],expected[i],label+'['+i+']');
    return;
  }
  if(Object.is(actual,expected))return;
  if(!Number.isFinite(actual)||!Number.isFinite(expected)||!actual&&!expected)assert.equal(actual,expected,label);
  assert.ok(Math.abs(actual-expected)<=2e-12*Math.max(1,Math.abs(actual),Math.abs(expected)),
    label+' '+actual+' / '+expected);
}

test('fixed shape checks cover dense arrays, primitive types, holes, getters and signed bits',()=>{
  assert.deepEqual(vectorShape(M),{element:V,length:2});
  assert.ok(matchesShape([[1,2,3],[4,5,6]],M));
  assert.ok(matchesShape([NaN,Infinity,-Infinity],V));
  assert.ok(matchesShape([true,false],'boolean[2]'));
  for(const v of [[1,2],[1,2,3,4],[1,2,'3'],[,2,3],[1,2,null],{},null,new Float32Array(3)])
    assert.equal(matchesShape(v,V),false);
  const getter=[0,1,2];
  Object.defineProperty(getter,0,{get(){throw Error('unexpected accessor');}});
  assert.equal(matchesShape(getter,V),false);
  assert.deepEqual(decodeVector([[-0,{F64Bits:'9218868437227405312'}],[{F64Bits:'9221120237041090560'}]]),
    [[-0,Infinity],[NaN]]);
});

test('unsupported vector semantics are rejected before emission',()=>{
  for(const [fn,types] of [
    [a=>a[3],[V]],[(a,i)=>a[i],[V,'number']],[a=>a[-1],[V]],[a=>a.at(-4),[V]],
    [a=>a.map((x,i)=>[1,2][i]),[V]], [([x,y,z])=>x,[U]], [([x=2])=>x,[V]],
    [a=>[a[0],true],[V]],[a=>[a[0],,a[1]],[V]],[a=>a.reverse(),[V]],[a=>a.sort(),[V]],
    [a=>a.map(x=>x++),[V]], [a=>a.reduce((v,x)=>[v,x],0),[V]], [a=>a.slice(a[0]),[V]],
    [a=>a.map(x=>x+missing),[V]], [a=>a===a,[V]],[a=>[a,...a],[V]], [a=>a.map(async x=>x),[V]]
  ])assert.throws(()=>convert(fn,types),SyntaxError,String(fn));
  assert.throws(()=>extractFunction(Math.min),SyntaxError);
  assert.deepEqual(inferVectorTypes(extractFunction((a,[x,y],t)=>[a[2],x+y+t])),[V,U,'number']);
});

test('compiled literals, destructuring and callback indices preserve nested shape and values',async()=>{
  const tests=[
    [(a,b)=>a.map((x,i)=>x+b[i]),[V,V],'number[3]'],
    [([x,,z],a)=>{const [,y]=a;return [x,y,z];},[V,U],V],
    [a=>[a[0][1],a[1][2]],[M],U],
    [([[a,b],[c,d]])=>a*d-b*c,['number[2][2]'],'number'],
    [a=>a.map(([x,y,z])=>[y,z,x]),[M],M],
    [(a,b)=>[...a,0,...b.slice(1)],[U,V],'number[5]'],
    [a=>a.slice(1).concat(a.at(-1)),[V],V],
    [a=>a.map((x,i)=>x+i+a.length),[V],V],
    [a=>a.every(x=>x<1),[V],'boolean'],
    [a=>a.some(x=>x>=0),[V],'boolean'],
    [a=>a.map(x=>x>0).map(b=>!b),[V],'boolean[3]'],
    [a=>a.reduce((v,x)=>v+x,0),[V],'number'],
    [a=>a.reduce((v,x)=>v*x),[V],'number'],
    [a=>a[0]?a.slice():a.map(x=>-x),[V],V],
    [({flip(a){return [a[1],a[0]];}}).flip,[U],U]
  ];
  const code=tests.map(([fn,types,result],i)=>{
    const output=convert(fn,types,'raised_'+i);
    assert.equal(output.result,result,fn.toString());
    return output.source;
  });
  const folder=mkdtempSync(fileURLToPath(new URL('../build/geometry/probe-',import.meta.url)));
  const src=join(folder,'arrays.ink'),out=join(folder,'arrays.mjs');
  try{
    writeFileSync(src,['module VectorTest;','import "../../../src/js_vectors.ink" as vectors;',
      'import "../../../src/js_number.ink" as number;','import "../../../src/js_math.ink" as numeric;',...code].join('\n'));
    execFileSync(process.env.INK||'ink',['build',src,'--target','javascript','-o',out]);
    const {functions:ops}=await import(pathToFileURL(out));
    for(let i=0;i<tests.length;i++){
      const [fn,types,result]=tests[i];
      for(let k=0;k<90;k++){
        let phase=k;
        const sample=type=>{
          const shape=vectorShape(type);
          if(!shape)return Math.sin(++phase*1.234)*100;
          return Array.from({length:shape.length},()=>sample(shape.element));
        };
        const args=types.map(sample),v=decodeVector(ops['raised_'+i](...args));
        same(v,fn(...args),fn.toString());
        assert.ok(matchesShape(v,result));
      }
    }
  }finally{
    for(const file of [src,out,out+'.plan.json'])try{unlinkSync(file);}catch(e){if(e.code!=='ENOENT')throw e;}
    rmdirSync(folder);
  }
});

test('reviewed public vector signatures reproduce the pinned reference and generated source',t=>{
  assert.equal(generateGeometry(reference),readFileSync(new URL('../src/geometry_vectors.ink',import.meta.url),'utf8'));
  const bound=vectorBindings(functions);
  const lists=vectorBindings(Object.fromEntries(Object.entries(functions).filter(([k])=>!k.endsWith('Components'))));
  let comparisons=0;
  const specials=[0,-0,1,-1,1e-300,-1e-200,1e12,Infinity,-Infinity,NaN];
  for(const [path,id,types] of vectorKernels){
    const fn=bound.get(path),original=path.split('.').reduce((o,key)=>o[key],reference);
    assert.equal(fn.length,original.length);
    for(let i=0;i<1024;i++){
      let j=0;
      const next=()=>i<specials.length?specials[(i+j++)%specials.length]:Math.cos(i*.0441+j++*.915)*23;
      const args=types.map(type=>{
        const shape=vectorShape(type);
        if(!shape)return next();
        const out=Array.from({length:shape.length},next);
        return i%2?Float64Array.from(out):out;
      });
      const result=fn(...args);
      same(result,original(...args),path+' #'+i);
      same(result,lists.get(path)(...args),path+' list ABI #'+i);
      comparisons++;
    }
  }
  assert.strictEqual(bound.get('ColorCurves.luminance'),bound.get('KIT.procedural.materials.colorCurves.luminance'));
  assert.deepEqual(bound.get('KIT.V.mul')([1,2,3,4],2),[2,4,6]);
  assert.throws(()=>bound.get('KIT.V.len')([0,1]),TypeError);
  assert.throws(()=>bound.get('KIT.V.add')([1,'2',3],[4,5,6]),TypeError);
  assert.throws(()=>bound.get('KIT.V.mul')([1,2,3],'2'),TypeError);
  assert.ok(!convertComponents('vectorCross').includes('atNumber'));
  function convertComponents(name){
    const source=generateGeometry(reference);
    return source.split('pub fn '+name+'Components(')[1].split('}')[0];
  }
  t.diagnostic(comparisons+' generated kernel comparisons');
});
