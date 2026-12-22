import {test} from 'node:test';
import {createRequire} from 'node:module';
import assert from 'node:assert/strict';
import ts from 'typescript';
import {createStudio} from '../build/studio.mjs';
import {kernels} from '../web/studio.mjs';
import {emitScalarInk} from '../scripts/raising/scalar.mjs';
const reference=createRequire(import.meta.url)('ink-studio');

test('only closed typed functions and reviewed standard math operations are eligible',()=>{
  const convert=(expr,options)=>{
    const ast=ts.createSourceFile('probe.js',expr,ts.ScriptTarget.Latest,true,ts.ScriptKind.JS);
    return emitScalarInk(ast.statements[0].expression,'probe',options);
  };
  for(const expr of ['x=>Math.random()','x=>self(x)','x=>thing.x','x=>x.i','x=>{y=x;return y;}',
    'x=>x++','x=>Math.max(...x)','Math=>Math.abs(0)','x=>Math.PI+outside','async x=>1',
    'x=>{let y=x,x=1;return y;}'])assert.throws(()=>convert(expr),SyntaxError,expr);
  assert.throws(()=>convert('x=>Math.abs(x)',{math:false}),SyntaxError);
  assert.ok(convert('x=>Math.abs(x)').source.includes('numeric.abs'));
});

test('the reviewed Studio signatures match original calls through the installed bridge',()=>{
  const runtime=createStudio(reference);
  let count=0;
  for(const [path,name,types] of kernels){
    assert.equal(runtime.coverage[path].part,'studio');
    const fn=runtime.load(path),original=runtime.original(path);
    const values=[-Infinity,-1e6,-3,-1,-.5,-0,0,.001,.5,1,1.5,2,Math.PI,1e6,Infinity,NaN];
    for(let i=0;i<2048;i++){
      const args=Array.from({length:original.length},(_,j)=>types?.[j]==='boolean'?!!(i&1):
        i<values.length?values[(i+j)%values.length]:Math.sin(i*.151+j*3.141)*1.5);
      const a=fn(...args),b=original(...args);
      assert.ok(Object.is(a,b)||Number.isFinite(a)&&Number.isFinite(b)&&Math.abs(a-b)<2e-12*Math.max(1,Math.abs(b)),path+'('+args.join(',')+') '+a+' / '+b);
      count++;
    }
  }
  assert.equal(count,2048*kernels.length);
});
