// Only closed, effect-free array callbacks can be specialized. Array.from
// with an array-like object passes undefined as its first argument. Never
// treat the synthetic buffer's zero as an observable JS value.
import ts from 'typescript';
import {bindingAt} from './bindings.mjs';

const MAX_WIDTH=4096;
function shape(type){
  const match=typeof type==='string'&&/^(.+)\[(0|[1-9]\d*|)\]$/.exec(type);
  if(!match)return;
  return {item:match[1],width:match[2]===''?null:+match[2]};
}
function unwrap(node){
  while(ts.isParenthesizedExpression(node))node=node.expression;
  return node;
}
const global=(node,key,env)=>ts.isIdentifier(node)&&node.text===key&&!env.has(key)&&bindingAt(node)===undefined;
function literal(node){
  node=unwrap(node);
  if(ts.isNumericLiteral(node))return Number(node.text);
  if(ts.isPrefixUnaryExpression(node)&&[ts.SyntaxKind.MinusToken,ts.SyntaxKind.PlusToken].includes(node.operator)){
    const value=literal(node.operand);
    if(value!==undefined)return node.operator===ts.SyntaxKind.MinusToken?-value:value;
  }
}
function capped(node,env){
  node=unwrap(node);
  const value=literal(node);
  if(value!==undefined)return value<=MAX_WIDTH;
  if(!ts.isCallExpression(node)||!ts.isPropertyAccessExpression(node.expression)||
     !global(node.expression.expression,'Math',env))return false;
  const method=node.expression.name.text,args=node.arguments;
  if(method==='min')return args.some(x=>capped(x,env));
  if(method==='max')return args.length>0&&args.every(x=>capped(x,env));
  return ['floor','trunc','round','ceil'].includes(method)&&args.length===1&&capped(args[0],env);
}

function lengthOf(object,env,{fail,expression,binding}){
  const field=object.properties[0];
  if(object.properties.length!==1||!field||!ts.isPropertyAssignment(field)||
    (!ts.isIdentifier(field.name)&&!ts.isStringLiteral(field.name))||field.name.text!=='length')
    fail(object,'Expected an array-like object with only an explicit length');
  const node=unwrap(field.initializer),value=literal(node);
  if(value!==undefined){
    const width=Math.max(0,Math.trunc(value));
    if(width>MAX_WIDTH)fail(node,'Array.from exceeds the fixed-shape limit');
    return {width,code:String(width)};
  }
  if(ts.isPropertyAccessExpression(node)&&!node.questionDotToken&&node.name.text==='length'){
    const source=expression(node.expression,env),list=shape(source.type);
    if(!list)fail(node,'Length source requires a reviewed list');
    return {width:list.width,owner:source.code,code:'length('+source.code+')'};
  }
  if(!capped(node,env))fail(node,'Array.from length has no proven upper bound');
  const size=expression(node,env),i=binding();
  if(size.type!=='number')fail(node,'Array.from expected a numeric length');
  // ToLength rounds toward zero; negative values and NaN produce zero.
  // The bound above excludes positive infinity and u32 overflow.
  const code='u32_from_f64(trunc('+size.code+')).fold(fn('+i+')=>'+i+',fn(unit)=>0)';
  return {width:null,code};
}

export function arrayFrom(node,env,context){
  if(!ts.isCallExpression(node)||!ts.isPropertyAccessExpression(node.expression)||
    node.expression.name.text!=='from'||!global(node.expression.expression,'Array',env))return;
  const {callback,fail,binding,expression}=context,args=node.arguments;
  if(node.expression.questionDotToken||node.questionDotToken||!args.length||args.length>2)
    fail(node,'Array.from requires a source and optional pure callback');
  const source=unwrap(args[0]),idx=binding(),item=binding();
  let width,owner,values,first;
  if(ts.isObjectLiteralExpression(source)){
    if(args.length!==2)fail(source,'Array-like holes cannot be materialized as Ink values');
    const size=lengthOf(source,env,context);
    width=size.width;
    owner=size.owner;
    first={tdz:true};
    values='buffer_fill('+size.code+',0f64).freeze()';
  }else{
    const input=expression(source,env),list=shape(input.type);
    if(!list)fail(source,'Array.from requires a reviewed list or length');
    width=list.width;
    owner=input.code;
    values='('+input.code+')';
    first={type:list.item,code:item};
  }
  const index={type:'number',code:'f64_from_u32('+idx+')',ordinal:{code:idx,limit:width,owner}};
  const result=args.length===1?first:callback(args[1],[first,index],env,context);
  if(!result.type||!result.code)fail(node,'Array.from cannot expose an undefined element');
  // Reject nested synthetic expansions of unknown or unbounded total size.
  if(ts.isObjectLiteralExpression(source)){
    let size=width;
    for(let list=shape(result.type);list;list=shape(list.item)){
      if(size===null||list.width===null||size*list.width>MAX_WIDTH)
        fail(node,'Nested Array.from exceeds the fixed-shape limit');
      size*=list.width;
    }
  }
  return {type:result.type+'['+(width??'')+']',
    code:values+'.map_indexed(fn('+idx+')=>fn('+item+')=>'+result.code+')'};
}

// A callback returns a single expression in generated Ink. Inline pure
// local bindings only after reserving their lexical names, which keeps a
// use before initialization from resolving to an outer capture.
export function pureCallback(statements,incoming,context){
  const {fail,expression,bindPattern,bindingNames,truth}=context;
  function sequence(steps,env){
    for(const statement of steps){
      if(!ts.isVariableStatement(statement))continue;
      if(!(statement.declarationList.flags&(ts.NodeFlags.Let|ts.NodeFlags.Const)))
        fail(statement,'Array callback var hoisting is unsupported');
      for(const declaration of statement.declarationList.declarations){
        if(!declaration.initializer)fail(declaration,'Array callback requires an initialized binding');
        for(const name of bindingNames(declaration.name,fail)){
          if(env.has(name))fail(declaration,'Duplicate or shadowed array callback binding '+name);
          env.set(name,{tdz:true});
        }
      }
    }
    for(const [i,statement] of steps.entries()){
      if(ts.isVariableStatement(statement)){
        for(const declaration of statement.declarationList.declarations){
          const value=expression(declaration.initializer,env);
          if(value.code?.length>65536)fail(declaration,'Array callback expansion exceeds the expression limit');
          bindPattern(declaration.name,value,env,fail);
        }
        continue;
      }
      if(ts.isReturnStatement(statement)&&statement.expression&&i===steps.length-1)
        return expression(statement.expression,env);
      if(ts.isIfStatement(statement)){
        const branch=s=>ts.isBlock(s)?s.statements:[s];
        const condition=expression(statement.expression,env);
        const yes=sequence(branch(statement.thenStatement),new Map(env));
        if(statement.elseStatement&&i+1!==steps.length)fail(statement,'Unreachable callback statements');
        const tail=new Map(env);
        if(!statement.elseStatement)for(const [key,value] of tail)if(value.tdz)tail.delete(key);
        const no=sequence(statement.elseStatement?branch(statement.elseStatement):steps.slice(i+1),tail);
        if(yes.type!==no.type)fail(statement,'Array callback branches return different types');
        return {type:yes.type,code:'(if '+truth(condition)+' {'+yes.code+'} else {'+no.code+'})'};
      }
      fail(statement,'Array callbacks only support pure bindings, guards and returns');
    }
    fail(steps[0],'Implicit callback return requires undefined');
  }
  return sequence(statements,new Map(incoming));
}
