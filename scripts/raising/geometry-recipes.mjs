// Raise reviewed tables and scalar transforms in the original module
// scope. Copying just a nested arrow would lose its captured helpers.
import assert from 'node:assert/strict';
import {readFileSync,writeFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,join,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import ts from 'typescript';
import {emitScalarInk} from './scalar.mjs';

const kit=join(dirname(createRequire(import.meta.url).resolve('ink-studio')),'src','kit');
const tables=[
  ['pu44-world-link-geometry.js','fractions','spanFractions','number[9]'],
  ['p74-hermite-surfaces.js','corners','hermiteCorners','number[3][8]'],
  ['par-geometry-raster.js','octants','rasterOctants','number[3][8]'],
  ['p06-implicit-meshing.js','corners','implicitCorners','number[3][8]'],
  ['p06-implicit-meshing.js','tets','implicitTets','number[4][6]'],
  ['p42-spectral-fields.js','quadrature','quadrature','number[2][128]']
];
function parse(file,text){
  const source=ts.createSourceFile(file,text,ts.ScriptTarget.Latest,true,ts.ScriptKind.JS);
  assert.equal(source.parseDiagnostics.length,0,'Syntax error in '+file);
  return source;
}
function initializer(file,source,name){
  const matches=[];
  // These declarations belong to the module's installation closure. A
  // nested analysis function also has a local named "quadrature".
  function walk(node,depth=0){
    if(ts.isFunctionLike(node))depth++;
    if(depth>1)return;
    if(depth===1&&ts.isVariableDeclaration(node)&&ts.isIdentifier(node.name)&&node.name.text===name&&node.initializer)
      matches.push(node.initializer);
    ts.forEachChild(node,child=>walk(child,depth));
  }
  walk(source);
  assert.equal(matches.length,1,'Ambiguous '+file+' '+name);
  return matches[0];
}
function select(root,label,predicate){
  const matches=[];
  function walk(node){
    if(predicate(node))matches.push(node);
    ts.forEachChild(node,walk);
  }
  walk(root);
  assert.equal(matches.length,1,'Ambiguous recipe '+label);
  return matches[0];
}
function outputs(emit){
  const file='p84-field-outputs.js',source=parse(file,readFileSync(join(kit,file),'utf8'));
  const numeric='number',vector='number[3]';
  const packed=select(source,'pigment.packed',n=>ts.isVariableDeclaration(n)&&n.name.getText()==='packed');
  assert.ok(ts.isArrowFunction(packed.initializer));
  emit(packed.initializer,file,'pigment.packed','pigment',[vector],numeric);
  const world=initializer(file,source,'twoToWorld');
  assert.ok(ts.isArrowFunction(world)&&world.parameters[1].initializer?.getText()==='0');
  // Make the optional height explicit. The adapter supplies the reviewed
  // default for callers without an authored elevation.
  const lift=parse(file,'(point,y)=>('+world.body.getText()+')').statements[0].expression;
  emit(lift,file,'twoToWorld','toWorld',['number[2]',numeric],vector);
  const relief=select(source,'relief',n=>ts.isFunctionDeclaration(n)&&n.name?.text==='relief');
  const method=select(relief,'relief.point',n=>ts.isMethodDeclaration(n)&&n.name.getText()==='point');
  const [distance,output]=method.body.statements.slice(-2);
  assert.ok(ts.isVariableStatement(distance)&&distance.declarationList.declarations[0].name.getText()==='distance');
  assert.ok(ts.isReturnStatement(output)&&ts.isCallExpression(output.expression)&&
    output.expression.expression.getText()==='Array.from');
  // The carrier and optional projection are host callbacks. The pure
  // displacement after those calls has an explicit, closed input list.
  const body='(p,n,length,offset,scale,value)=>{'+distance.getText()+output.getText()+'}';
  emit(parse(file,body).statements[0].expression,file,'relief.point','relief',
    [vector,vector,numeric,numeric,numeric,numeric],vector);
  const density=select(source,'density',n=>ts.isFunctionDeclaration(n)&&n.name?.text==='density');
  const sampler=select(density,'density.sample',n=>ts.isMethodDeclaration(n)&&n.name.getText()==='sample');
  const value=sampler.body.statements[0].expression;
  const input=select(value,'density input',n=>ts.isBinaryExpression(n)&&n.operatorToken.kind===ts.SyntaxKind.QuestionQuestionToken);
  assert.equal(input.left.getText(),'field.sample(x, y, z)');
  assert.equal(input.right.getText(),'0');
  const numericBody=value.getText().slice(0,input.getStart()-value.getStart())+'value'+
    value.getText().slice(input.end-value.getStart());
  emit(parse(file,'(value,scale)=>'+numericBody).statements[0].expression,file,'density.sample','density',
    [numeric,numeric],numeric);
}
export function generateRecipes(){
  const out=['module Studio.GeometryRecipes;','',
    '// Generated from the pinned Studio package by scripts/raising/geometry-recipes.mjs.',
    'import "js_number.ink" as number;','import "js_math.ink" as numeric;',
    'import "js_vectors.ink" as vectors;',''];
  function emit(node,file,key,name,types,result){
    const program=emitScalarInk(node,name,{types,link:true});
    assert.equal(program.result,result,'Unexpected shape for '+name);
    out.push('// '+file+' '+key,program.source,'');
  }
  for(const [file,key,name,result] of tables){
    const text=readFileSync(join(kit,file),'utf8');
    const value=initializer(file,parse(file,text),key);
    assert.ok(ts.isArrayLiteralExpression(value)||
      ts.isCallExpression(value)&&value.expression.getText()==='Array.from',file+' '+key);
    const wrapped=text.slice(0,value.getStart())+'()=>('+value.getText()+')'+text.slice(value.end);
    const fn=initializer(file,parse(file,wrapped),key);
    assert.ok(ts.isArrowFunction(fn));
    emit(fn,file,key,name,[],result);
  }
  const file='par-geometry-raster.js';
  const table=initializer(file,parse(file,readFileSync(join(kit,file),'utf8')),'orient');
  assert.ok(ts.isObjectLiteralExpression(table));
  for(const axis of ['x','y','z']){
    const matches=table.properties.filter(p=>ts.isPropertyAssignment(p)&&p.name.getText()===axis);
    assert.equal(matches.length,1);
    const fn=matches[0].initializer;
    assert.ok(ts.isArrowFunction(fn));
    emit(fn,file,'orient.'+axis,'slice'+axis.toUpperCase(),['number[3]'],'number[3]');
  }
  const spectral='p42-spectral-fields.js';
  const scope=parse(spectral,readFileSync(join(kit,spectral),'utf8'));
  const phase=initializer(spectral,scope,'timePhase');
  assert.ok(ts.isArrowFunction(phase));
  emit(phase,spectral,'timePhase','timePhase',['number','number','number'],'number');
  outputs(emit);
  return out.join('\n');
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)){
  const generated=generateRecipes(),file=new URL('../../src/geometry_recipes.ink',import.meta.url);
  if(process.argv.includes('--check'))assert.equal(readFileSync(file,'utf8'),generated);
  else writeFileSync(file,generated);
}
