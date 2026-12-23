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
