import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdirSync,mkdtempSync,rmSync,writeFileSync} from 'node:fs';
import {join,resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import {execFileSync} from 'node:child_process';
import {emitScalarInk} from '../scripts/raising/scalar.mjs';
import {extractFunction} from '../scripts/raising/vectors.mjs';
import {decodeVector,matchesShape} from '../web/geometry-vectors.mjs';
import {recordShape} from '../web/record-shapes.mjs';
import {inferRecordTypes} from '../scripts/raising/infer-records.mjs';
import {inferVectorTypes} from '../scripts/raising/vectors.mjs';
const P='{x:number,y:number}',C='{point:'+P+',visible:boolean,label:string}';
const emit=(fn,types,id='probe')=>emitScalarInk(extractFunction(fn),id,{types,link:true});

test('discovery proposes exact nested fields without replacing existing array signatures',()=>{
  const examples=[
    [p=>p.x+p.y,[P]],
    [({x:dx,y})=>dx-y,[P]],
    [p=>{const {x,y}=p;return y*x;},[P]],
    [(p,q)=>p.at.x+p.at['y']+q[1],['{at:'+P+'}','number[2]']],
    [p=>p.axis[2]+p.axis[0],['{axis:number[3]}']],
    [p=>p.kind==='mark'&&p.hidden!==true,['{kind:string,hidden:boolean}']],
    [p=>p.x===true&&p.x==='x',['number']],
    [p=>p.__proto__,['number']],
    [p=>p.read(),['number']],
    [p=>p?.missing,['number']]
  ];
  for(const [fn,types] of examples){
    const node=extractFunction(fn);
    const got=inferRecordTypes(node,inferVectorTypes(node));
    assert.deepEqual(got,types,String(fn));
    if(got.some(recordShape))emitScalarInk(node,'probe',{types:got});
    else assert.throws(()=>emitScalarInk(node,'probe',{types:got}),SyntaxError);
  }
});

test('record checks reject getters, symbol keys, unknown fields and malformed types',()=>{
  let count=0;
  for(const t of ['{}','{x:}','{x:foo}','{x:number,x:number}','{x:number,}','{x:number}junk',
    '{__proto__:boolean}','{x:string[9999]}','{a:{b:string}', '{a:number[01]}']){
    assert.equal(recordShape(t),undefined,t);
    assert.throws(()=>emit(x=>x,[t]),SyntaxError);
  }
  for(const v of [{x:1,get y(){count++;return 3;}},{x:1,y:2,z:3},{x:1,y:true},{x:1},
    Object.create({x:1,y:2}),{x:1,y:3,[Symbol()]:2},{y:1,x:1}])
    assert.equal(matchesShape(v,P),false);
  assert.equal(count,0);
  assert.ok(matchesShape({x:NaN,y:Infinity},P));
  for(const [fn,types] of [
    [p=>{if(p.x){const x=x+1;return x;}const x=p.y;return x;},[P]],
    [p=>{if(p.x)return y;const y=p.y;return y;},[P]],
    [p=>p.z,[P]],[({x=2})=>x,[P]],[({x,...rest})=>rest,[P]],
    [p=>({...p}),['number']], [p=>({get x(){return p;}}),['number']],
    [p=>({[p]:true}),['string']],[p=>p?.x,[P]],[p=>{p.x=4;return p;},[P]],
    [p=>p?'a':{x:p},['number']],[()=>({__proto__:1}),[]],[p=>p[0],[P+'[]']]])
    assert.throws(()=>emit(fn,types),SyntaxError,String(fn));
});

test('nested JS values become nominal Ink records across list and helper boundaries',async t=>{
  const cases=[
    [p=>{if(p.x){const stride=p.x;return stride;}const stride=p.y;return stride;},[P],'number'],
    [p=>{const a=p.y;if(p.x){const a=p.x;return a;}else{return a;}},[P],'number'],
    [p=>({x:p.x+1,y:-p.y}),[P],P],
    [({point:{x:a,y},label,visible})=>({label,rev:!visible,xy:[a,y]}),[C],'{label:string,rev:boolean,xy:number[2]}'],
    [p=>{const {x,y:b}=p;return {...p,x:x+b};},[P],P],
    [p=>({origin:p,next:{...p,y:p['x']}}),[P],'{origin:'+P+',next:'+P+'}'],
    [items=>items.map(({x,y},i)=>({i,x,y})),[P+'[]'],'{i:number,x:number,y:number}[]'],
    [items=>items.reduce((a,b)=>({x:a.x+b.x,y:a.y+b.y}),{x:0,y:0}),[P+'[]'],P],
    [items=>items.at(-1).point.x,[C+'[2]'],'number'],
    [([a,{x,y}])=>({x:a.x-x,y:a.y-y}),[P+'[2]'],P],
    [b=>b?{x:1,y:3}:{x:-1,y:2},['boolean'],P],
    [p=>Array.from({length:4},(_,i)=>({x:p.x+i,y:p.y*i})),[P],P+'[4]'],
    [p=>({x:p.x,other:[{a:p.y}]}),[P],'{x:number,other:{a:number}[1]}']
  ];
  const code=cases.map(([fn,types,result],i)=>{
    const raised=emit(fn,types,'probe'+i);
    assert.equal(raised.result,result,String(fn));
    return raised.source;
  });
  mkdirSync('build',{recursive:true});
  const temp=mkdtempSync('build/records-');
  try{
    const src=join(temp,'records.ink'),dest=join(temp,'records.mjs');
    writeFileSync(src,['module Records;','import "../../src/js_vectors.ink" as vectors;',
      'import "../../src/js_number.ink" as number;','import "../../src/js_math.ink" as numeric;',...code].join('\n'));
    execFileSync(process.env.INK||'ink',['build',src,'--target','javascript','-o',dest],{stdio:['ignore','ignore','inherit']});
    const {functions}=await import(pathToFileURL(resolve(dest)));
    let runs=0;
    for(const x of [NaN,Infinity,-Infinity,-0,0,.15,23,-8,1e-210,1e149]){
      const p={x,y:x*.4},q={x:-x,y:0};
      const c={point:p,visible:x>0,label:'é ⛺'};
      const args={[P]:p,[C]:c,boolean:x>0,[P+'[]']:[q,p],[P+'[2]']:[q,p],[C+'[2]']:[c,c]};
      for(const [i,[fn,[type],result]] of cases.entries()){
        const actual=decodeVector(functions['probe'+i](args[type]));
        assert.deepEqual(actual,fn(args[type]),String(fn));
        assert.ok(matchesShape(actual,result),String(fn));
        runs++;
      }
    }
    t.diagnostic(runs+' exact record comparisons');
  }finally{rmSync(temp,{recursive:true,force:true});}
});
