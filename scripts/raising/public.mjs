import {inferStringTypes} from './strings.mjs';
import ts from 'typescript';
import {createRequire} from 'node:module';
import {join,dirname} from 'node:path';
import {readFileSync,readdirSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
import {emitScalarInk} from './scalar.mjs';
import {inventory,pathFields} from '../../web/bridge.mjs';
import {inferVectorTypes} from './vectors.mjs';
const require=createRequire(import.meta.url);
const source=join(dirname(require.resolve('ink-studio')),'src');
export function callableSources(reference,paths){
  const root={...reference.load(),studio:reference};
  const functions=new Map(),found=new Map();
  for(const path of paths){
    const fn=pathFields(path).reduce((o,k)=>o[k],root);
    const text=Function.prototype.toString.call(fn);
    if(!functions.has(text))functions.set(text,[]);
    functions.get(text).push(path);
  }
  for(const name of readdirSync(source,{recursive:true}).sort()){
    if(!/\.m?js$/.test(name))continue;
    const file=ts.createSourceFile(name,readFileSync(join(source,name),'utf8'),ts.ScriptTarget.Latest,true,ts.ScriptKind.JS);
    if(file.parseDiagnostics.length)throw Error('Unexpected JS parse failure in '+name);
    const visit=node=>{
      if(ts.isFunctionDeclaration(node)||ts.isFunctionExpression(node)||ts.isMethodDeclaration(node)||ts.isArrowFunction(node)){
        const paths=functions.get(node.getText());
        if(paths)for(const path of paths){
          if(!found.has(path))found.set(path,[]);
          found.get(path).push(node);
        }
      }
      ts.forEachChild(node,visit);
    };
    visit(file);
  }
  return found;
}
if(process.argv[1]===fileURLToPath(import.meta.url)){
  const reference=require('ink-studio');
  const {createStudio}=await import('../../build/studio.mjs');
  const {coverage}=createStudio(reference);
  const missing=inventory(reference).filter(path=>!coverage[path]);
  const index=callableSources(reference,missing);
  const candidates=[];
  for(const [path,nodes] of index){
    for(const node of nodes){
      try{
        const types=inferStringTypes(node,inferVectorTypes(node));
        const program=emitScalarInk(node,'candidate',{types,link:true});
        candidates.push({path,types,result:program.result,source:node.getText(),file:node.getSourceFile().fileName,ambiguous:nodes.length>1});
      }catch(error){if(!(error instanceof SyntaxError))throw error;}
    }
  }
  console.log(JSON.stringify(candidates,null,2));
}
