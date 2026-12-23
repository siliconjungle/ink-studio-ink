import {decodeVector,matchesShape} from '../../web/geometry-vectors.mjs';
import {inferStringTypes,stringSamples} from './strings.mjs';
import {inferVectorTypes,vectorShape} from './vectors.mjs';
import {inferRecordTypes} from './infer-records.mjs';
import {recordShape} from '../../web/record-shapes.mjs';
// Discover single-function candidates. The numeric domain is provisional for
// this experiment. Only opt-in signatures in kernels.mjs may enter the API.
import ts from 'typescript';
import {execFileSync} from 'node:child_process';
import {readFileSync,readdirSync,mkdirSync,writeFileSync,mkdtempSync,unlinkSync,rmdirSync} from 'node:fs';
import {relative,resolve,dirname,join} from 'node:path';
import {pathToFileURL} from 'node:url';
import {createRequire} from 'node:module';
import {emitScalarInk} from './scalar.mjs';
import {emitClosureInk,inferClosure} from './closures.mjs';
const require=createRequire(import.meta.url);
const closures=process.argv.includes('--closures');
const records=process.argv.includes('--records')||closures;
const stride=Number(process.argv.find(a=>a.startsWith('--stride='))?.slice(9)??1);
if(!Number.isSafeInteger(stride)||stride<1)throw Error('Expected --stride=positive-integer');
const strings=process.argv.includes('--strings');
const vectors=process.argv.includes('--vectors'),link=process.argv.includes('--linked')||closures;
const parent=vectors?'build/geometry':'build/raising';
mkdirSync(parent,{recursive:true});
const folder=mkdtempSync(join(parent,'corpus-'));
const input=process.argv.slice(2).find(v=>!v.startsWith('--'))||join(dirname(require.resolve('ink-studio')),'src');
let all=0,files=0;
const seen=new Map(),candidates=[];
function visit(node){
  if((ts.isFunctionDeclaration(node)||ts.isFunctionExpression(node)||ts.isMethodDeclaration(node)||ts.isArrowFunction(node))&&node.body&&(closures||vectors||node.parameters.length)){
    all++;
    if(node.end-node.pos<(strings?5000:1800)){
      const params=node.parameters.map(v=>v.getText());
      const body=ts.isBlock(node.body)?node.body.getText():'{return ('+node.body.getText()+');}';
      const key='('+params.join(',')+')=>'+body;
      if(link||!seen.has('\n'+key)){
        const id='candidate_'+candidates.length;
        try{
          let types=vectors||records?inferVectorTypes(node):undefined;
          if(strings||records)types=inferStringTypes(node,types);
          if(records){
            // Count a gain only if the same candidate failed without records.
            try{
              emitScalarInk(node,id,{types,link});
              return ts.forEachChild(node,visit);
            }catch(error){if(!(error instanceof SyntaxError))throw error;}
            types=inferRecordTypes(node,types);
            if(closures){
              try{
                emitScalarInk(node,id,{types,link});
                return ts.forEachChild(node,visit);
              }catch(error){if(!(error instanceof SyntaxError))throw error;}
            }else if(!types.some(recordShape))return ts.forEachChild(node,visit);
          }
          const scope=closures?inferClosure(node):undefined;
          const emit=math=>closures?emitClosureInk(node,id,{...scope,math}):emitScalarInk(node,id,{types,link,math});
          const program=emit(true);
          if(!records&&strings!==Boolean(program.types.some(t=>t.startsWith('string'))||program.result.startsWith('string')))return ts.forEachChild(node,visit);
          const fingerprint=(closures?JSON.stringify(scope):'')+program.captures+'\n'+key;
          if(seen.has(fingerprint))return ts.forEachChild(node,visit);
          seen.set(fingerprint,true);
          if(!records&&!vectors&&vectorShape(program.result))return ts.forEachChild(node,visit);
          if(vectors&&!vectorShape(program.result)&&!types.some(vectorShape))return ts.forEachChild(node,visit);
          let math=false;
          try{emit(false);}catch{math=true;}
          const file=node.getSourceFile();
          const line=file.getLineAndCharacterOfPosition(node.getStart()).line+1;
          candidates.push({id,key,inputs:program.inputs??[],samples:strings||records?stringSamples(node):[],captures:program.captures,source:program.source,types:program.types,result:program.result,math,location:relative(input,file.fileName)+':'+line});
        }catch(error){if(!(error instanceof SyntaxError))throw error;}
      }
    }
  }
  ts.forEachChild(node,visit);
}
const paths=readdirSync(input,{recursive:true}).filter(f=>/\.m?js$/.test(f)).sort();
for(let i=0;i<paths.length;i+=stride){
  const file=paths[i];
  const path=resolve(input,file);
  const script=ts.createSourceFile(path,readFileSync(path,'utf8'),ts.ScriptTarget.Latest,true,ts.ScriptKind.JS);
  if(script.parseDiagnostics.length) throw Error('Parse failed in '+file);
  visit(script);files++;
}
const selected=candidates.filter(c=>!c.math).length;
console.log({files,functions:all,eligible:candidates.length,withoutMath:selected,usingMath:candidates.length-selected});
let verified=0,withMath=0,pairs=0;
let seed=1337;
const rng=()=>((seed=(1664525*seed+1013904223)>>>0)/4294967296-.5)*12;
const close=(a,b)=>a&&typeof a==='object'&&!Array.isArray(a)?
  !!b&&typeof b==='object'&&!Array.isArray(b)&&Object.keys(a).length===Object.keys(b).length&&
    Object.keys(a).every((k,i)=>Object.keys(b)[i]===k&&close(a[k],b[k])):
  Array.isArray(a)?Array.isArray(b)&&a.length===b.length&&a.every((x,i)=>close(x,b[i])):Object.is(a,b)||((!vectors&&!records||a!==0||b!==0)&&Number.isFinite(a)&&Number.isFinite(b)&&Math.abs(a-b)<=2e-12*Math.max(1,Math.abs(a),Math.abs(b)));
const edge=[0,-0,-1,1,.5,2,-.5,NaN,Infinity,-Infinity,Number.MIN_VALUE,-Number.MIN_VALUE,Number.MAX_VALUE,
  -Number.MAX_VALUE,2**-1022,1e-12,-1e-12,Math.PI,-Math.PI,1e20,-1e20,2**53,-(2**53),.9999999999999999];
const emitted=[];
try{
for(let i=0;i<candidates.length;i+=140){
  const file=join(folder,'candidates_'+i);
  const rows=candidates.slice(i,i+140);
  emitted.push(file+'.ink',file+'.mjs',file+'.mjs.plan.json');
  const root=relative(folder,'src').replaceAll('\\','/');
  writeFileSync(file+'.ink','module ScalarReplay;\nimport "' + root + '/js_number.ink" as number;\nimport "' + root + '/js_math.ink" as numeric;\nimport "' + root + '/js_vectors.ink" as vectors;\n'+rows.map(row=>row.source).join('\n')+'\n');
  execFileSync(process.env.INK||'ink',['build',file+'.ink','--target','javascript','-o',file+'.mjs'],{stdio:['ignore','ignore','inherit']});
  const {functions}=await import(pathToFileURL(resolve(file+'.mjs')));
  for(const {id,key,captures,location,math,types,result,samples,inputs} of rows){
    // Only execute the pinned reference expression after the closed, pure
    // AST checker accepted it. The game player never evaluates source.
    const reference=Function(...inputs,'"use strict";\n'+captures+'\nreturn ('+key+')');
    const fn=inputs.length?(...args)=>reference(...args.slice(-inputs.length))(...args.slice(0,-inputs.length)):reference();
    const impl=functions[id];
    let ok=true;
    for(let j=0;j<(vectors?128:96);j++){
      const sample=(type,k)=>{
        const fields=recordShape(type);
        if(fields)return Object.fromEntries([...fields].map(([key,t],i)=>[key,sample(t,k+i)]));
        const shape=vectorShape(type);
        if(shape)return Array.from({length:shape.length},(_,i)=>sample(shape.element,i+k));
        if(type==='string')return samples[(j+k*7)%samples.length];
        if(type==='boolean')return !!((j+k)%2);
        if((vectors||records)&&j<edge.length)return edge[(j+k)%edge.length];
        return j<6?[0,-0,-1,1,.5,2][(j+k)%6]:rng();
      };
      const args=types.map(sample);
      const expected=fn(...args),actual=decodeVector(impl(...args));
      pairs++;
      if(!close(expected,actual)||(vectors||records)&&!matchesShape(actual,result)){
        console.error('Rejected',location,{args,expected,actual});ok=false;break;
      }
    }
    if(ok){verified++;if(math)withMath++;}
  }
}
}finally{
  {
    for(const path of emitted)try{unlinkSync(path);}catch(error){if(error.code!=='ENOENT')throw error;}
    rmdirSync(folder);
  }
}
console.log({verified,withMath,pairs});
if(verified!==candidates.length)process.exitCode=1;
