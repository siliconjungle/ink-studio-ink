import {decodeVector} from '../../web/geometry-vectors.mjs';
import {inferVectorTypes,vectorShape} from './vectors.mjs';
// Discover single-function candidates. The numeric domain is provisional for
// this experiment. Only opt-in signatures in kernels.mjs may enter the API.
import ts from 'typescript';
import {execFileSync} from 'node:child_process';
import {readFileSync,readdirSync,mkdirSync,writeFileSync} from 'node:fs';
import {relative,resolve,dirname,join} from 'node:path';
import {pathToFileURL} from 'node:url';
import {createRequire} from 'node:module';
import {emitScalarInk} from './scalar.mjs';
const require=createRequire(import.meta.url);
const vectors=process.argv.includes('--vectors');
const folder='build/raising'+(vectors?'-vectors':'');
mkdirSync(folder,{recursive:true});
const input=process.argv.slice(2).find(v=>!v.startsWith('--'))||join(dirname(require.resolve('ink-studio')),'src');
let all=0,files=0;
const seen=new Map(),candidates=[];
function visit(node){
  if((ts.isFunctionDeclaration(node)||ts.isFunctionExpression(node)||ts.isMethodDeclaration(node)||ts.isArrowFunction(node))&&node.body&&node.parameters.length){
    all++;
    if(node.end-node.pos<1800){
      const params=node.parameters.map(v=>v.getText());
      const body=ts.isBlock(node.body)?node.body.getText():'{return ('+node.body.getText()+');}';
      const key='('+params.join(',')+')=>'+body;
      if(!seen.has(key)){
        seen.set(key,true);
        const id='candidate_'+candidates.length;
        try{
          const types=vectors?inferVectorTypes(node):undefined;
          const program=emitScalarInk(node,id,{types});
          if(!vectors&&vectorShape(program.result))return ts.forEachChild(node,visit);
          if(vectors&&!vectorShape(program.result)&&!types.some(vectorShape))return ts.forEachChild(node,visit);
          let math=false;
          try{emitScalarInk(node,id,{types,math:false});}catch{math=true;}
          const file=node.getSourceFile();
          const line=file.getLineAndCharacterOfPosition(node.getStart()).line+1;
          candidates.push({id,key,source:program.source,types:program.types,math,location:relative(input,file.fileName)+':'+line});
        }catch(error){if(!(error instanceof SyntaxError))throw error;}
      }
    }
  }
  ts.forEachChild(node,visit);
}
for(const file of readdirSync(input,{recursive:true}).sort()){
  if(!/\.m?js$/.test(file))continue;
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
const close=(a,b)=>Array.isArray(a)?Array.isArray(b)&&a.length===b.length&&a.every((x,i)=>close(x,b[i])):Object.is(a,b)||(Number.isFinite(a)&&Number.isFinite(b)&&Math.abs(a-b)<=2e-12*Math.max(1,Math.abs(a),Math.abs(b)));
for(let i=0;i<candidates.length;i+=140){
  const file=join(folder,'candidates_'+i);
  const rows=candidates.slice(i,i+140);
  writeFileSync(file+'.ink','module ScalarReplay;\nimport "../../src/js_number.ink" as number;\nimport "../../src/js_math.ink" as numeric;\nimport "../../src/js_vectors.ink" as vectors;\n'+rows.map(row=>row.source).join('\n')+'\n');
  execFileSync(process.env.INK||'ink',['build',file+'.ink','--target','javascript','-o',file+'.mjs'],{stdio:['ignore','ignore','inherit']});
  const {functions}=await import(pathToFileURL(resolve(file+'.mjs')));
  for(const {id,key,location,math,types} of rows){
    // Only execute the pinned reference expression after the closed, pure
    // AST checker accepted it. The game player never evaluates source.
    const fn=Function('"use strict"; return ('+key+')')();
    const impl=functions[id];
    let ok=true;
    for(let j=0;j<96;j++){
      const sample=(type,k)=>{
        const shape=vectorShape(type);
        if(shape)return Array.from({length:shape.length},(_,i)=>sample(shape.element,i+k));
        return j<6?[0,-0,-1,1,.5,2][(j+k)%6]:rng();
      };
      const args=types.map(sample);
      const expected=fn(...args),actual=decodeVector(impl(...args));
      pairs++;
      if(!close(expected,actual)){
        console.error('Rejected',location,{args,expected,actual});ok=false;break;
      }
    }
    if(ok){verified++;if(math)withMath++;}
  }
}
console.log({verified,withMath,pairs});
if(verified!==candidates.length)process.exitCode=1;
