// Specialize a reviewed JS signature before scalar lowering. Optional
// parameters carry a separate presence bit so false, zero, -0 and NaN
// stay distinguishable from undefined. Default expressions execute in Ink.
import ts from 'typescript';
import {bindingAt} from './bindings.mjs';

const primitive=new Set(['number','boolean','string']);
const forbidden=new Set(['__proto__','prototype','constructor']);
const plain=key=>/^[a-zA-Z_$][a-zA-Z0-9_$]*$/.test(key)&&!forbidden.has(key);
const supported=node=>ts.isArrowFunction(node)||ts.isFunctionExpression(node)||ts.isFunctionDeclaration(node)||
  ts.isMethodDeclaration(node);

function access(node){
  const names=[];
  while(ts.isPropertyAccessExpression(node)&&!node.questionDotToken){
    names.unshift(node.name.text);
    node=node.expression;
  }
  if(ts.isIdentifier(node)&&names.length)return {root:node,path:names};
}
function unwrap(node){
  while(ts.isParenthesizedExpression(node))node=node.expression;
  return node;
}

// 'types' entries can be ordinary typed arguments, or a reviewed projection
// of a read-only argument into named primitive fields. Captures must name
// both the declaration expression and the complete list of permitted paths.
export function specializeParameters(fn,{types,captures={}}){
  const file=fn.getSourceFile();
  const fail=message=>{throw new SyntaxError(message+' in '+file.fileName+' at '+fn.getStart(file));};
  if(!supported(fn)||!fn.body||fn.asteriskToken||fn.modifiers?.length||fn.parameters.length!==types.length||
     fn.parameters.some(p=>!ts.isIdentifier(p.name)||p.dotDotDotToken))
    fail('Expected a synchronous function with simple typed arguments');
  let serial=0;
  function fresh(){
    let name;
    do{name='ink_binding_'+serial++;}while(file.text.includes(name));
    return name;
  }
  const input=new Map(),layout=[],names=[],slots=new Map(),changes=[],initializers=[];
  const writeEnd=new Map(),checks=[];
  function slot(key,entry,name=fresh()){
    if(slots.has(key))return slots.get(key);
    names.push(name);
    layout.push(entry);
    slots.set(key,name);
    return name;
  }
  function flag(param){
    if(!primitive.has(param.type))fail('Optional input must be a primitive');
    param.slot.optional=true;
    return slot('defined:'+param.index,{kind:'defined',index:param.index,type:'boolean'});
  }
  function fields(group){
    if(group===null||typeof group!=='object'||Array.isArray(group)||!Object.keys(group).length)
      fail('Expected explicit field types');
    for(const [key,type] of Object.entries(group)){
      if(!key.split('.').every(plain)||!primitive.has(type))fail('Invalid projected field '+key);
    }
    return group;
  }
  for(const [index,param] of fn.parameters.entries()){
    const name=param.name.text,type=types[index];
    if(!plain(name)||Object.hasOwn(captures,name)||input.has(name))fail('Duplicate or unsafe parameter '+name);
    const item={name,index,type};
    input.set(name,item);
    if(typeof type==='object'){
      if(param.initializer)fail('A projected argument cannot have an object default');
      item.fields=fields(type);
    }else{
      const entry={kind:'argument',index,type};
      item.slot=entry;
      const arg=slot('value:'+index,entry,param.initializer?fresh():name);
      if(param.initializer){
        item.defaulted=true;
        initializers.push({name,arg,test:flag(item),node:param.initializer});
      }
    }
  }
  for(const [root,config] of Object.entries(captures)){
    if(!plain(root)||!config||typeof config.source!=='string'||!config.source.length)
      fail('Expected a reviewed immutable capture origin');
    fields(config.fields);
  }
  const patch=(node,text)=>changes.push({begin:node.getStart(file),end:node.end,text});
  function visit(node){
    if(ts.isVariableDeclaration(node)||ts.isParameter(node)||ts.isBindingElement(node)||
       ts.isClassDeclaration(node)||ts.isFunctionDeclaration(node)||ts.isFunctionExpression(node)){
      if(node.name&&ts.isIdentifier(node.name)&&(input.has(node.name.text)||Object.hasOwn(captures,node.name.text)))
        fail('Shadowed parameter or capture '+node.name.text);
    }
    if(ts.isBinaryExpression(node)){
      const op=node.operatorToken.kind;
      if(op>=ts.SyntaxKind.FirstAssignment&&op<=ts.SyntaxKind.LastAssignment){
        if(!ts.isIdentifier(node.left))fail('Projected data cannot be modified');
        writeEnd.set(node.left.text,Math.min(node.end,writeEnd.get(node.left.text)??Infinity));
      }
      if(op===ts.SyntaxKind.EqualsEqualsEqualsToken||op===ts.SyntaxKind.ExclamationEqualsEqualsToken){
        for(const [left,right] of [[node.left,node.right],[node.right,node.left]]){
          const x=unwrap(left),u=unwrap(right);
          if(!ts.isIdentifier(u)||u.text!=='undefined'||bindingAt(u)!==undefined||
             !ts.isIdentifier(x)||!input.has(x.text))continue;
          const item=input.get(x.text);
          if(item.defaulted)fail('Redundant undefined guard on a defaulted parameter');
          checks.push({name:x.text,start:node.getStart(file)});
          patch(node,op===ts.SyntaxKind.EqualsEqualsEqualsToken?'(!'+flag(item)+')':'('+flag(item)+')');
          return;
        }
      }
    }
    const use=access(node);
    if(use){
      const {root,path}=use,key=root.text,property=path.join('.');
      const capture=Object.hasOwn(captures,key)?captures[key]:undefined;
      const param=input.get(key);
      if(capture||param?.fields){
        if(ts.isCallExpression(node.parent)&&node.parent.expression===node)fail('Projected methods are not data');
        const allowed=capture?.fields??param.fields;
        if(!Object.hasOwn(allowed,property))fail('Unreviewed field '+key+'.'+property);
        if(capture){
          const declaration=bindingAt(root);
          if(declaration?.kind!=='value'||declaration.expr.getText(file)!==capture.source)
            fail('Capture declaration changed for '+key);
        }
        const entry=capture?{kind:'capture',name:key}:{kind:'field',index:param.index};
        patch(node,slot('field:'+key+'.'+property,{...entry,path,type:allowed[property]}));
        return;
      }
    }
    if(ts.isIdentifier(node)){
      const name=node.text,parent=node.parent;
      if((ts.isPropertyAccessExpression(parent)||ts.isPropertyAssignment(parent))&&parent.name===node)return;
      if(ts.isShorthandPropertyAssignment(parent)&&['NaN','Infinity'].includes(name))
        fail('Constant shorthand would rename an output field');
      if(input.get(name)?.fields||Object.hasOwn(captures,name))fail('Whole projected value or dynamic lookup '+name);
      if((name==='Infinity'||name==='NaN')&&bindingAt(node)===undefined){
        patch(node,slot('constant:'+name,{kind:'constant',name,type:'number'}));
        return;
      }
    }
    ts.forEachChild(node,visit);
  }
  for(const entry of initializers)visit(entry.node);
  visit(fn.body);
  for(const {name,start} of checks)if(writeEnd.get(name)<=start)fail('Undefined guard after local reassignment');
  function rewrite(node){
    let position=node.getStart(file),source='';
    for(const {begin,end,text} of changes){
      if(begin<position||end>node.end)continue;
      source+=file.text.slice(position,begin)+text;
      position=end;
    }
    return source+file.text.slice(position,node.end);
  }
  const defaults=initializers.map(v=>'let '+v.name+'='+v.test+'?'+v.arg+':('+rewrite(v.node)+');').join('\n');
  const body=ts.isBlock(fn.body)?rewrite(fn.body).slice(1,-1):'return ('+rewrite(fn.body)+');';
  const prefix=ts.isArrowFunction(fn)?'':ts.isMethodDeclaration(fn)?fn.name.getText(file):'function '+(fn.name?.text??'');
  const declaration=prefix+'('+names.join(',')+')'+(ts.isArrowFunction(fn)?'=>':'')+'{\n'+defaults+'\n'+body+'\n}';
  const offset=fn.getStart(file);
  // Reparse in the original file, preserving the lexical environment of
  // local helper calls. Reconstructing a detached expression loses bindings.
  const source=file.text.slice(0,offset)+declaration+file.text.slice(fn.end);
  const parsed=ts.createSourceFile(file.fileName,source,ts.ScriptTarget.Latest,true,ts.ScriptKind.JS);
  if(parsed.parseDiagnostics.length)fail('Invalid parameter specialization');
  let result;
  function locate(node){
    if(offset<node.pos||offset>=node.end||result)return;
    if(node.kind===fn.kind&&node.getStart(parsed)===offset)result=node;
    else ts.forEachChild(node,locate);
  }
  locate(parsed);
  if(!result||result.parameters.length!==layout.length)fail('Unable to rebind specialized definition');
  return {node:result,layout,types:layout.map(entry=>entry.type)};
}
