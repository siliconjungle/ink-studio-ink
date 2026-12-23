import ts from 'typescript';
import {readFileSync,writeFileSync} from 'node:fs';
import {emitScalarInk} from './scalar.mjs';

const output=['module StudioSkyRaised;', 'import "js_vectors.ink" as vectors;', 'import "js_math.ink" as numeric;', 'import "js_number.ink" as number;'];
for(const [file,entries] of Object.entries({
  'sky-environment':{mix:null,mod:null,airTransmission:['{contrast:number,density:number}','number']},
  'celestial-tracks':{direction:null,smooth:null},
  'atmosphere-depth-bands':{envelope:['number','number[2]','number[2]']}
})){
  const path='node_modules/ink-studio/src/'+file+'.js';
  const source=ts.createSourceFile(path,readFileSync(path,'utf8'),ts.ScriptTarget.Latest,true,ts.ScriptKind.JS);
  const bindings=new Map();
  function visit(node){
    if(ts.isFunctionDeclaration(node)||ts.isVariableDeclaration(node)){
      if(Object.hasOwn(entries,node.name.getText(source)))bindings.set(node.name.text,node.initializer??node);
    }
    ts.forEachChild(node,visit);
  }
  visit(source);
  for(const [name,types] of Object.entries(entries)){
    output.push('// '+file+' '+name,emitScalarInk(bindings.get(name),name,{types:types??undefined,link:true}).source);
  }
}
writeFileSync('src/portsky_raised.ink',output.join('\n')+'\n');

// Keep cloud specializations out of the sky clock module. Select only private
// functions whose complete argument domain is known from the cloud descriptor.
const cloud=['module StudioCloudRaised;',...output.slice(1,4)];
for(const [file,entries] of Object.entries({
  'cloud-recipes':{hash:null,noise:null,layered:null},
  'cloud-field':{smooth:null,integral:null,topOf:null,wrap:null},
  'cloud-detail':{basis:null,angles:null}
})){
  const path='node_modules/ink-studio/src/'+file+'.js';
  const tree=ts.createSourceFile(path,readFileSync(path,'utf8'),ts.ScriptTarget.Latest,true,ts.ScriptKind.JS);
  const found=new Set();
  function visit(n){
    if(ts.isFunctionDeclaration(n)||ts.isVariableDeclaration(n)){
      const name=n.name.getText(tree);
      if(Object.hasOwn(entries,name)){
        if(found.has(name))throw Error('Duplicate cloud helper '+name);
        found.add(name);
        cloud.push('// '+file+' '+name,emitScalarInk(n.initializer??n,name,{link:true}).source);
      }
    }
    ts.forEachChild(n,visit);
  }
  visit(tree);
  if(found.size!==Object.keys(entries).length)throw Error('Missing helper in '+path);
}
writeFileSync('src/portsky_cloud_raised.ink',cloud.join('\n')+'\n');

const weather=['module StudioWeatherRaised;',...output.slice(1,4)];
for(const [file,names] of Object.entries({'wind-field':['clamp','smooth'],'weather-front':['mix']})){
  const path='node_modules/ink-studio/src/'+file+'.js';
  const tree=ts.createSourceFile(path,readFileSync(path,'utf8'),ts.ScriptTarget.Latest,true,ts.ScriptKind.JS);
  function visit(node){
    if(ts.isVariableDeclaration(node)&&names.includes(node.name.getText(tree)))
      weather.push('// '+file,emitScalarInk(node.initializer,node.name.text,{link:true}).source);
    ts.forEachChild(node,visit);
  }
  visit(tree);
}
// Expose the numeric part of Airflow.frame, keeping argument validation at the ABI.
const file='node_modules/ink-studio/src/airflow.js';
const airflow=ts.createSourceFile(file,readFileSync(file,'utf8'),ts.ScriptTarget.Latest,true,ts.ScriptKind.JS);
function selectFrame(node){
  if(ts.isFunctionDeclaration(node)&&node.name.text==='frame'){
    const [validation,scale,result]=node.body.statements;
    if(!ts.isIfStatement(validation)||!ts.isVariableStatement(scale)||!ts.isReturnStatement(result))
      throw Error('Unexpected Airflow.frame body');
    const tree=ts.createSourceFile(file,'function flex(wind){'+scale.getText(airflow)+result.getText(airflow)+'}',ts.ScriptTarget.Latest,true,ts.ScriptKind.JS);
    weather.push('// airflow.frame',emitScalarInk(tree.statements[0],'flex',{types:['number[2]'],link:true}).source);
  }
  ts.forEachChild(node,selectFrame);
}
selectFrame(airflow);
writeFileSync('src/portsky_weather_raised.ink',weather.join('\n')+'\n');

const transforms=['module StudioDioramaRaised;',...output.slice(1,4)];
const mathFile='node_modules/ink-studio/src/kit/k0-math.js';
const math=ts.createSourceFile(mathFile,readFileSync(mathFile,'utf8'),ts.ScriptTarget.Latest,true,ts.ScriptKind.JS);
const signatures={rot:['number[3]','number'],mul:['number[9]','number[9]'],app:['number[9]','number[3]'],tr:['number[9]'],det:['number[9]']};
function matrixMethods(n){
  if(ts.isVariableDeclaration(n)&&n.name.getText(math)==='M'){
    for(const prop of n.initializer.expression.right.properties){
      const name=prop.name.getText(math);
      if(Object.hasOwn(signatures,name))
        transforms.push('// K.M.'+name,emitScalarInk(prop.initializer,name,{types:signatures[name],link:true}).source);
    }
  }
  ts.forEachChild(n,matrixMethods);
}
matrixMethods(math);
if(transforms.length!==14)throw Error('Expected five matrix helpers');
writeFileSync('src/portsky_matrix.ink',transforms.join('\n')+'\n');

const dataPath='node_modules/ink-studio/src/kit/kc-data.js';
const data=ts.createSourceFile(dataPath,readFileSync(dataPath,'utf8'),ts.ScriptTarget.Latest,true,ts.ScriptKind.JS);
let format;
function findReport(n){
  if(ts.isBinaryExpression(n)&&ts.isPropertyAccessExpression(n.left)&&n.left.getText(data)==='DIO.report'){
    const map=n.right.body.expression.expression;
    if(!ts.isCallExpression(map)||!ts.isArrowFunction(map.arguments[0]))throw Error('Expected report row formatter');
    format=emitScalarInk(map.arguments[0],'reportRow',{types:['{level:string,path:string,problem:string,hint:string}'],link:true}).source;
  }
  ts.forEachChild(n,findReport);
}
findReport(data);
if(!format)throw Error('Missing DIO.report');
writeFileSync('src/portsky_report.ink',['module StudioDioramaReport;',...output.slice(1,4),format].join('\n')+'\n');
