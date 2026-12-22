// Adapted from Ink Web packages/web-compiler/scalar.mjs, 752cdca8d6e539048b458508a8f48ec424bd0450.
// Copyright (c) 2026 Ink contributors. See LICENSE. Only reviewed kernels
// with explicit argument domains are exposed through the Studio bridge.
import ts from 'typescript';
import {vectorInkType,vectorExpression,vectorShape,bindPattern,bindingNames} from './vectors.mjs';
const inkType = type => type==='number'?'f64':type==='boolean'?'Bool':vectorInkType(type,inkType);
const bits = value => {
  const storage = new ArrayBuffer(8), view = new DataView(storage);
  view.setFloat64(0, value, true);
  return view.getBigUint64(0, true).toString();
};

export function emitScalarInk(fn, name, {types, math=true}={}) {
  if(!/^[A-Za-z][a-zA-Z0-9_]*$/.test(name))throw Error('Invalid Ink name');
  const file=fn.getSourceFile();
  const fail=(node,message)=>{throw new SyntaxError(message+' in '+file.fileName+' at '+(node?.getStart(file)??0));};
  if(!fn.body||fn.asteriskToken||fn.modifiers?.some(m=>m.kind===ts.SyntaxKind.AsyncKeyword))fail(fn,'Expected synchronous function');
  types??=fn.parameters.map(()=>'number');
  if(types.some(t=>!inkType(t)))fail(fn,'Expected explicit number or boolean type');
  const functions=new Map([[name,fn]]);
  const generated = [], cache = new Map(), active = new Set();
  let fresh = 0;
  const binding = () => 'web_local_' + fresh++;
  function specialize(name, types) {
    const key = JSON.stringify([name, types]);
    if (active.has(key)) fail(functions.get(name), 'Recursive JavaScript needs the pending general execution machinery');
    if (cache.has(key)) return cache.get(key);
    const fn = functions.get(name);
    if (!fn || fn.parameters.length !== types.length) fail(fn, 'Unsupported function call or argument count');
    const local = new Map();
    const params = fn.parameters.map((parameter, i) => {
      if(parameter.initializer||parameter.dotDotDotToken)fail(parameter,'Default and rest parameters need explicit bindings');
      for(const n of bindingNames(parameter.name,fail))if(local.has(n))fail(parameter,'Duplicate parameter '+n);
      const value={type:types[i],code:binding()};
      bindPattern(parameter.name,value,local,fail);
      return `${value.code}:${inkType(value.type)}`;
    });
    const id = name;
    active.add(key);
    // Reserve an identity before nested specialisations.
    const pending = {id, type: null};
    cache.set(key, pending);
    const result=ts.isBlock(fn.body)?block(fn.body.statements,local):returned(expression(fn.body,local));
    pending.type = result.type;
    generated.push(`pub fn ${id}(${params.join(',')})->${inkType(result.type)} {\n${result.code}\n}`);
    active.delete(key);
    return pending;
  }
  function truth(value) {
    if(vectorShape(value.type))return 'true';
    return value.type === 'boolean' ? value.code : `number.truthy(${value.code})`;
  }
  function returned(value){return {type:value.type,code:'return '+value.code+';'};}
  function expression(node, env) {
    const array=vectorExpression(node,env,{expression,fail,inkType,truth,binding});
    if(array)return array;
    if(math&&!env.has('Math')){
      if(ts.isPropertyAccessExpression(node)&&node.expression.getText(file)==='Math'&&
          Object.hasOwn(Math,node.name.text)&&typeof Math[node.name.text]==='number')
        return {type:'number',code:'f64_from_bits('+bits(Math[node.name.text])+')'};
      if(ts.isCallExpression(node)&&!node.questionDotToken&&ts.isPropertyAccessExpression(node.expression)
        &&!node.expression.questionDotToken&&node.expression.expression.getText(file)==='Math'){
        const op=node.expression.name.text;
        const args=node.arguments.map(x=>expression(x,env));
        if(args.some(x=>x.type!=='number'))fail(node,'Math requires scalar numbers');
        const values=args.map(x=>x.code);
        if(['min','max','hypot'].includes(op)&&args.length>=2)
          return {type:'number',code:values.reduce((a,b)=>'numeric.'+op+'('+a+','+b+')')};
        const direct=['floor','ceil','trunc','sqrt'];
        const custom=['abs','sin','cos','acos','asin','atan','exp','log','log2','sign'];
        const binary=['atan2','pow'];
        const receiver=direct.includes(op)?'':op==='round'?'number.':'numeric.';
        if(!(args.length===1&&(direct.includes(op)||custom.includes(op)||op==='round')||args.length===2&&binary.includes(op)))
          fail(node,'Unsupported Math operation '+op);
        return {type:'number',code:receiver+op+'('+values.join(',')+')'};
      }
    }
    if (ts.isParenthesizedExpression(node)) return expression(node.expression, env);
    if (ts.isNumericLiteral(node)) return {type: 'number', code: `f64_from_bits(${bits(Number(node.text))})`};
    if (node.kind === ts.SyntaxKind.TrueKeyword || node.kind === ts.SyntaxKind.FalseKeyword) return {type: 'boolean', code: node.kind === ts.SyntaxKind.TrueKeyword ? 'true' : 'false'};
    if (ts.isIdentifier(node)) {
      if (env.has(node.text)) {
        const value = env.get(node.text);
        if (value.tdz) fail(node, 'Temporal dead-zone access requires general environment semantics');
        return value;
      }
      fail(node, 'Unresolved or not-yet-supported JavaScript binding: ' + node.text);
    }
    if (ts.isPrefixUnaryExpression(node)) {
      const a = expression(node.operand, env);
      if (node.operator === ts.SyntaxKind.ExclamationToken) return {type: 'boolean', code: `!(${truth(a)})`};
      if (a.type === 'number' && node.operator === ts.SyntaxKind.MinusToken) return {type: 'number', code: `number.negate(${a.code})`};
      if (a.type === 'number' && node.operator === ts.SyntaxKind.PlusToken) return a;
      fail(node, 'Unary operation needs general JavaScript coercion/update semantics');
    }
    if (ts.isConditionalExpression(node)) {
      const c = expression(node.condition, env), a = expression(node.whenTrue, env), b = expression(node.whenFalse, env);
      if (a.type !== b.type) fail(node, 'Mixed conditional values need the pending JsValue representation');
      return {type: a.type, code: `choose(${truth(c)},${a.code},${b.code})`};
    }
    if(ts.isCallExpression(node))fail(node,'Free calls require explicit bindings');
    if (ts.isBinaryExpression(node)) {
      const a = expression(node.left, env), b = expression(node.right, env), op = node.operatorToken.kind;
      const arithmetic = new Map([[ts.SyntaxKind.PlusToken, 'add'], [ts.SyntaxKind.MinusToken, 'subtract'], [ts.SyntaxKind.AsteriskToken, 'multiply'], [ts.SyntaxKind.SlashToken, 'divide']]);
      if(a.type==='number'&&b.type==='number'&&op===ts.SyntaxKind.PercentToken)return {type:'number',code:'number.remainder('+a.code+','+b.code+')'};
      if (a.type === 'number' && b.type === 'number' && arithmetic.has(op)) return {type: 'number', code: `number.${arithmetic.get(op)}(${a.code},${b.code})`};
      const comparison = new Map([[ts.SyntaxKind.LessThanToken, '<'], [ts.SyntaxKind.LessThanEqualsToken, '<='], [ts.SyntaxKind.GreaterThanToken, '>'], [ts.SyntaxKind.GreaterThanEqualsToken, '>='], [ts.SyntaxKind.EqualsEqualsEqualsToken, '=='], [ts.SyntaxKind.ExclamationEqualsEqualsToken, '!=']]);
      if (a.type === b.type && comparison.has(op) && (a.type === 'number' || a.type==='boolean' && [ts.SyntaxKind.EqualsEqualsEqualsToken, ts.SyntaxKind.ExclamationEqualsEqualsToken].includes(op))) return {type: 'boolean', code: `(${a.code}${comparison.get(op)}${b.code})`};
      if (a.type === 'boolean' && b.type === 'boolean' && [ts.SyntaxKind.AmpersandAmpersandToken, ts.SyntaxKind.BarBarToken].includes(op)) return {type: 'boolean', code: `(${a.code}${op === ts.SyntaxKind.AmpersandAmpersandToken ? '&&' : '||'}${b.code})`};
      fail(node, 'Binary operation needs pending coercion, mixed-value or operator semantics');
    }
    fail(node, 'JavaScript syntax has no executable Ink translation yet: ' + ts.SyntaxKind[node.kind]);
  }
  function block(statements, incoming) {
    const env = new Map(incoming), lines = [];
    const lexical = new Set();
    for (const statement of statements) if (ts.isVariableStatement(statement)) {
      for (const declaration of statement.declarationList.declarations) {
        for(const n of bindingNames(declaration.name,fail)){
          if(lexical.has(n)||env.has(n))fail(declaration,'Duplicate or shadowed binding '+n);
          lexical.add(n);
          env.set(n,{tdz:true});
        }
      }
    }
    for (let i = 0; i < statements.length; ++i) {
      const statement = statements[i];
      if (ts.isVariableStatement(statement)) {
        if (!(statement.declarationList.flags & (ts.NodeFlags.Const | ts.NodeFlags.Let))) fail(statement, 'var hoisting needs general environment semantics');
        for (const declaration of statement.declarationList.declarations) {
          if (!declaration.initializer) fail(declaration, 'This declaration requires general binding/TDZ/shadowing semantics');
          // Keep the original spelling unavailable during its initializer.
          const value = expression(declaration.initializer, env), name = binding();
          bindPattern(declaration.name,{type:value.type,code:name},env,fail);
          lines.push(`let ${name}:${inkType(value.type)}=${value.code};`);
        }
      } else if (ts.isReturnStatement(statement) && statement.expression) {
        if (i !== statements.length - 1) fail(statements[i + 1], 'Unreachable declarations need complete hoisting/early-error handling');
        const value = expression(statement.expression, env);
        return {type: value.type, code: [...lines, `return ${value.code};`].join('\n')};
      } else fail(statement, 'Statement needs general JavaScript control-flow semantics');
    }
    fail(null, 'Implicit undefined return needs the pending JsValue representation');
  }
  const root=specialize(name,types);
  return {source:generated.join('\n'),result:root.type,types};
}
