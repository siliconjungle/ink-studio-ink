import {test} from 'node:test';
import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import ts from 'typescript';
import {createStudio} from '../build/studio.mjs';
import {linkedKernels} from '../web/studio-linked.mjs';
import {emitScalarInk} from '../scripts/raising/scalar.mjs';
const studio=createRequire(import.meta.url)('ink-studio');

test('lexical resolution rejects mutable, shadowed, ambiguous and recursive dependencies',()=>{
  const convert=source=>{
    const file=ts.createSourceFile('calc.js',source,ts.ScriptTarget.Latest,true,ts.ScriptKind.JS);
    return emitScalarInk(file.statements.at(-1),'example',{link:true});
  };
  const valid=convert('const {floor:down}=Math; const bits=4; const trim=x=>down(x) & bits; function f(x){return trim(x);}');
  assert.match(valid.source,/number\.bit_and/);
  assert.match(valid.captures,/Math\.floor/);
  const locals=convert('function f(x){const s=Math.sin,{cos:c}=Math; x=s(x);let y=c(x); y*=x; return y;}');
  assert.match(locals.source,/numeric\.sin/);
  assert.match(locals.source,/numeric\.cos/);
  assert.match(locals.source,/number\.multiply/);
  assert.equal(locals.captures,'');
  for(const code of [
    'function f(x){const s=Math.sin;return s;}',
    'function f(x){const s=Math.sin;s=x;return s(x);}',
    'function f(x){const y=x;y*=3;return y;}',
    'function f(x){x=true;return x;}',
    'function f(x){x.y=2;return x;}',
    'function f(x){y=x;let y=2;return y;}',
    'let k=2; function f(x){return k+x;}',
    'const k=x=>m(x); const m=y=>k(y); function f(x){return k(x);}',
    'function f(Math){return Math.sin(0);}',
    'const Math={};function f(x){return Math.sin(x);}',
    'const k=1,k=2;function f(x){return x+k;}',
    'const a=b,b=a;function f(x){return a+x;}',
    'function f(x){return Date.now()+x;}'
  ])assert.throws(()=>convert(code),SyntaxError,code);
});

test('installed kernels match their public call sites including aliases and numeric boundaries',()=>{
  const runtime=createStudio(studio);
  const edge=[0,-0,-1,1,-.5,.5,1.25,255,0xffff,0xffffff,0x7fffffff,0xffffffff,2**32,1e-15,1e10,NaN,Infinity,-Infinity];
  let samples=0,errors=0,worst=0;
  function compare(a,b,label){
    if(Array.isArray(b)){
      assert.equal(a.length,b.length,label);
      return b.forEach((x,i)=>compare(a[i],x,label+'['+i+']'));
    }
    samples++;
    if(Object.is(a,b))return;
    if(typeof b==='number'&&Number.isFinite(b)&&Number.isFinite(a)&&a!==0&&b!==0){
      const error=Math.abs(a-b)/Math.max(1,Math.abs(b));
      if(error<1e-12){worst=Math.max(error,worst);return;}
    }
    if(++errors<12)console.error(label,'expected',b,'observed',a);
  }
  for(const [name,paths,types,domain] of linkedKernels){
    for(const path of paths){
      const ref=runtime.original(path),ink=runtime.load(path);
      assert.equal(runtime.coverage[path].part,'studio',path);
      for(let j=0;j<512;j++){
        const sample=k=>j<edge.length?edge[(j+3*k)%edge.length]:
          Math.sin(j*19.3+k*11.71)*[.5,1,10,255,1e7,2**32][j%6];
        const args=types.map((type,k)=>{
          if(type==='string')return ['','step','smooth','linear','increasing','decreasing','long','colorImage','grayImage',
            'orthographic','perspective','unknown','🌿'][j%13];
          if(type==='string[]')return ['surfaceMotion','surfaceMotionValid','strandMotion','strandMotionValid','other']
            .filter((_,i)=>j&(1<<i));
          if(type==='number[]')return Array.from({length:j%23},(_,i)=>sample(k+i));
          if(type==='boolean')return !(j%2);
          if(type==='number')return sample(k);
          return Array.from({length:+type.match(/\d+/)[0]},(_,i)=>sample(k+i));
        });
        compare(ink(...args),ref(...args),name+'('+args.join(',')+')');
      }
      if(domain==='validate')for(const value of [undefined,null,'1',{},true]){
        compare(ink(value,0,2),ref(value,0,2),name+' invalid');
      }
    }
  }
  console.log({paths:linkedKernels.flatMap(x=>x[1]).length,samples,worst,errors});
  assert.equal(errors,0);
});
