// Rank unsupported source idioms by the number of distinct kernels which
// encounter them first. Report occurrences separately so a pasted helper
// does not dominate the work list. Use --json for file and line diagnostics.
import {readdirSync,readFileSync} from 'node:fs';
import {dirname,join,relative,resolve} from 'node:path';
import {createRequire} from 'node:module';
import ts from 'typescript';
import {emitScalarInk} from './scalar.mjs';
import {inferStringTypes} from './strings.mjs';
import {inferVectorTypes} from './vectors.mjs';
const args=process.argv.slice(2);
const input=resolve(args.find(a=>!a.startsWith('--'))||join(dirname(createRequire(import.meta.url).resolve('ink-studio')),'src'));
const groups=new Map(),seen=new Map();
let routines=0,files=0;
function category(error){
  return error.message
    .replace(/ in .+ at \d+$/,'')
    .replace(/Unresolved or not-yet-supported JavaScript binding:.*/,'Captured name')
    .replace(/^Unsupported Math operation .*/,'Math call')
    .replace(/^JavaScript syntax has no executable Ink translation yet: /,'')
    .replace(/^Statement needs general JavaScript control-flow semantics.*/,'Control flow');
}
function examine(fn){
  if(!fn.body)return;
  routines++;
  const file=fn.getSourceFile();
  const expression='('+fn.parameters.map(p=>p.getText()).join(',')+')=>'+fn.body.getText();
  const previous=seen.get(expression);
  if(previous){
    previous.occurrences++;
    return;
  }
  let group='Accepted',detail;
  try{emitScalarInk(fn,'probe',{types:inferStringTypes(fn,inferVectorTypes(fn)),link:true});}
  catch(error){
    if(!(error instanceof SyntaxError))throw error;
    group=category(error);
    detail=error.message.split(' in '+file.fileName)[0];
    if(group==='Control flow'&&ts.isBlock(fn.body)){
      const first=fn.body.statements.find(s=>!ts.isVariableStatement(s)&&!ts.isReturnStatement(s));
      if(first)group=ts.SyntaxKind[first.kind];
    }
  }
  if(!groups.has(group))groups.set(group,[]);
  const row={file:relative(input,file.fileName),line:file.getLineAndCharacterOfPosition(fn.getStart()).line+1,
    name:fn.name?.getText()||fn.parent.name?.getText(),length:expression.length,occurrences:1,detail};
  groups.get(group).push(row);
  seen.set(expression,row);
}
function visit(node){
  if(ts.isFunctionDeclaration(node)||ts.isFunctionExpression(node)||ts.isMethodDeclaration(node)||ts.isArrowFunction(node))examine(node);
  ts.forEachChild(node,visit);
}
for(const file of readdirSync(input,{recursive:true}).sort()){
  if(!/\.m?js$/.test(file))continue;
  const path=join(input,file);
  const source=ts.createSourceFile(path,readFileSync(path,'utf8'),ts.ScriptTarget.Latest,true,ts.ScriptKind.JS);
  if(source.parseDiagnostics.length)throw Error('Parse failure in '+file);
  visit(source);
  files++;
}
const rows=[...groups].map(([reason,examples])=>({
  reason,distinct:examples.length,occurrences:examples.reduce((n,row)=>n+row.occurrences,0),
  compact:examples.filter(row=>row.length<=320).length,examples
})).sort((a,b)=>b.compact-a.compact||b.distinct-a.distinct);
if(args.includes('--json'))console.log(JSON.stringify({files,routines,unique:seen.size,rows},null,2));
else{
  console.log({files,routines,unique:seen.size});
  console.table(rows.map(({examples,...row})=>row));
}
