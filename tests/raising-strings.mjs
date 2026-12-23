import {test} from 'node:test';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {mkdirSync,mkdtempSync,rmSync,writeFileSync} from 'node:fs';
import {join,resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import ts from 'typescript';
import {emitScalarInk} from '../scripts/raising/scalar.mjs';
import {inferStringTypes,stringSamples} from '../scripts/raising/strings.mjs';
import {numberValue} from '../web/numeric-values.mjs';

function parse(body){
  const ast=ts.createSourceFile('strings.js','('+body+')',ts.ScriptTarget.Latest,true,ts.ScriptKind.JS);
  assert.equal(ast.parseDiagnostics.length,0);
  return ast.statements[0].expression.expression;
}
const cases=[
  ['units',s=>s.length,['string']],
  ['literal',s=>s+'a\r\n\t\0\\"🌳',['string']],
  ['template',(s,t)=>`<${s}>🌱${t}`,['string','string']],
  ['chain',(s,t)=>(s||'a').concat('b',t),['string','string']],
  ['selectString',(s,t)=>s?t:s&&'unreachable',['string','string']],
  ['same',(s,t)=>s===t,['string','string']],
  ['prefix',(s,t)=>s.startsWith(t),['string','string']],
  ['suffix',(s,t)=>s.endsWith(t),['string','string']],
  ['contains',(s,t)=>s.includes(t),['string','string']],
  ['grouped',(motion,t)=>{
    switch(motion){
      case 'walk':
      case 'pace':return t*2;
      default:return -t;
      case 'jump':return t+1;
    }
  },['string','number']],
  ['states',(kind,t)=>{
    let x=0,y=t;
    switch(kind){
      case 'walk':x+=2;
      case 'pace':y+=x;break;
      case 'jump':{const factor=2;x=t*factor;y=x*t;break;}
      case 'stop':return [0,0];
      default:y-=3;
    }
    const weight=0.5;
    return [x*weight,y*weight];
  },['string','number']],
  ['names',(mode,base)=>{
    let value=base;
    switch(mode){
      case 'é':value+='!';break;
      case '🌳':{const suffix='/leaf';value+=suffix;break;}
    }
    return value;
  },['string','string']],
  ['empty',mode=>{switch(mode){case 'walk':break;case 'jump':return 'up';}return 'rest';},['string']],
  ['numbers',t=>{switch(t){case 0:return 'zero';case 2:return 'two';default:return 'other';}},['number']],
  ['flags',f=>{switch(f){case false:return 'disabled';default:return 'enabled';}},['boolean']],
  ['nested',(tag,second)=>{
    switch(tag){
      case 'walk':switch(second){case 'pace':return 1;default:return 2;}
      default:return 3;
    }
  },['string','string']]
];

test('string and switch lowering preserves JavaScript result values',async t=>{
  const programs=cases.map(([name,fn,types])=>emitScalarInk(parse(fn),name,{types}));
  const source=['module Raising.Strings;',
    'import "../../../src/js_math.ink" as numeric;',
    'import "../../../src/js_number.ink" as number;',
    'import "../../../src/js_vectors.ink" as vectors;',...programs.map(p=>p.source)].join('\n');
  mkdirSync('build/animation',{recursive:true});
  const dir=mkdtempSync('build/animation/strings-');
  try {
    const input=join(dir,'samples.ink'),output=join(dir,'samples.mjs');
    writeFileSync(input,source);
    execFileSync(process.env.INK||'ink',['build',input,'--target','javascript','-o',output],
      {stdio:['ignore','ignore','inherit']});
    const {functions:I}=await import(pathToFileURL(resolve(output)));
    const samples={number:[1.5,0,-0,2,-8,NaN,Infinity,-Infinity],boolean:[true,false],
      string:['','a','aa','a🌳','🌳','🌳a','é','e\u0301','森林🌳','\0','walk','pace','jump','stop','unknown','"\\\n']};
    const decoded=x=>Array.isArray(x)?x.map(decoded):numberValue(x);
    let compared=0;
    for(const [name,fn,types] of cases){
      for(const first of samples[types[0]])for(const last of samples[types[1]]??[undefined]){
        const args=types.length===1?[first]:[first,last];
        const actual=decoded(I[name](...args));
        assert.deepEqual(actual,fn(...args),name+' '+JSON.stringify(args));
        compared++;
      }
    }
    t.diagnostic(JSON.stringify({programs:cases.length,compared}));
  } finally {
    rmSync(dir,{recursive:true,force:true});
  }
});
test('switch and string hints are only inferred from argument use',()=>{
  const fn=parse(cases.find(([name])=>name==='grouped')[1]);
  assert.deepEqual(inferStringTypes(fn),['string','number']);
  for(const s of ['walk','pace','jump',''])assert.ok(stringSamples(fn).includes(s));
  assert.deepEqual(inferStringTypes(parse((s,v)=>s.startsWith('x')?v[0]:v[1]),['number','number[2]']),['string','number[2]']);
  assert.deepEqual(inferStringTypes(parse((s,t)=>t==='walk'?s:0)),['number','string']);
  assert.deepEqual(inferStringTypes(parse(x=>x.length)),['number']);
});
test('unsupported coercions, mutation, TDZ and effectful branches are rejected',()=>{
  for(const code of [
    "s=>s+1","s=>s==='x'?1:'x'","s=>s.startsWith('x',1)","s=>s.includes(/x/)",
    "s=>s+'\\uD800'","s=>{switch(s){case 'x':return 1;}}",
    "s=>{switch(s){case 1:return 'one';default:return 'zero';}}",
    "s=>{switch(s){case 'x':return 1;default:return 'other';}}",
    "s=>{switch(s){case 'x':s='changed';break;}return s;}",
    "s=>{const a=1;switch(s){case 'x':a=2;break;}return a;}",
    "s=>{switch(s){case 'x':let x=3;break;case 'y':return x;}return 0;}",
    "s=>{switch(s){case 'x':return x;default:return 0;}let x=4;return x;}",
    "s=>{switch(s){case 'x':call();break;}return 0;}",
    "s=>{switch(s){case 'x':var v=1;break;}return v;}"
  ])assert.throws(()=>emitScalarInk(parse(code),'invalid',{types:['string']}),SyntaxError,code);
});
