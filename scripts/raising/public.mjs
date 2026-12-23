import {inferStringTypes} from './strings.mjs';
import ts from 'typescript';
import {createRequire} from 'node:module';
import {join,dirname} from 'node:path';
import {readFileSync,readdirSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
import {emitScalarInk} from './scalar.mjs';
import {inventory,pathFields} from '../../web/bridge.mjs';
import {inferVectorTypes} from './vectors.mjs';
import {inferRecordTypes} from './infer-records.mjs';
const require=createRequire(import.meta.url);
const source=join(dirname(require.resolve('ink-studio')),'src');
// Let each source file and its syntax tree go as soon as the callback returns.
// Keeping every match here also retained all of its parent and sibling nodes.
export function visitCallables(reference,paths,accept){
  const root={...reference.load(),studio:reference};
  const functions=new Map(),counts=new Map();
  for(const path of paths){
    const fn=pathFields(path).reduce((o,k)=>o[k],root);
    const text=Function.prototype.toString.call(fn);
    if(!functions.has(text))functions.set(text,[]);
    functions.get(text).push(path);
  }
  for(const name of readdirSync(source,{recursive:true}).sort()){
    if(!/\.m?js$/.test(name))continue;
    const body=readFileSync(join(source,name),'utf8');
    if(functions.size<512&&![...functions.keys()].some(text=>body.includes(text)))continue;
    const file=ts.createSourceFile(name,body,ts.ScriptTarget.Latest,true,ts.ScriptKind.JS);
    if(file.parseDiagnostics.length)throw Error('Unexpected JS parse failure in '+name);
    const visit=node=>{
      if(ts.isFunctionDeclaration(node)||ts.isFunctionExpression(node)||ts.isMethodDeclaration(node)||ts.isArrowFunction(node)){
        const paths=functions.get(node.getText());
        if(paths)for(const path of paths){
          counts.set(path,(counts.get(path)??0)+1);
          accept(path,node);
        }
      }
      ts.forEachChild(node,visit);
    };
    visit(file);
  }
  return counts;
}
if(process.argv[1]===fileURLToPath(import.meta.url)){
  const reference=require('ink-studio');
  const {createStudio}=await import('../../build/studio.mjs');
  const {coverage}=createStudio(reference);
  const missing=inventory(reference).filter(path=>!coverage[path]);
  const candidates=[];
  const counts=visitCallables(reference,missing,(path,node)=>{
    try{
      let types=inferStringTypes(node,inferVectorTypes(node)),program;
      try{program=emitScalarInk(node,'candidate',{types,link:true});}
      catch(error){
        if(!(error instanceof SyntaxError))throw error;
        types=inferRecordTypes(node,types);
        if(!types.some(t=>t.startsWith('{')))throw error;
        program=emitScalarInk(node,'candidate',{types,link:true});
      }
      candidates.push({path,types,result:program.result,source:node.getText(),file:node.getSourceFile().fileName});
    }catch(error){if(!(error instanceof SyntaxError))throw error;}
  });
  for(const c of candidates)c.ambiguous=counts.get(c.path)>1;
  console.log(JSON.stringify(candidates,null,2));
}
