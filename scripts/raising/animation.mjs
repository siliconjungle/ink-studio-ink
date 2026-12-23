import {createRequire} from 'node:module';
import {readFileSync,writeFileSync} from 'node:fs';
import assert from 'node:assert/strict';
import {fileURLToPath} from 'node:url';
import {dirname,join,resolve} from 'node:path';
import ts from 'typescript';
import {emitScalarInk} from './scalar.mjs';
import {specializeParameters,specializeSamples,specializeMarker,specializeBatch,specializeCallArgument,
  specializeDestination} from './parameters.mjs';
import {bindingAt} from './bindings.mjs';

const require=createRequire(import.meta.url);
const kit=join(dirname(require.resolve('ink-studio')),'src','kit');
const N='number',S='string';
const kernels=[
  ['kn-effects.js','dissolve.at','dissolve',[N,N,N,N],null,{width:4}],
  ['k1-stage.js','stage','stage_seed',['{count:number}'],null,{argument:{callee:'K.seed'}}],
  ['k1-stage.js','palIndex','palette_color',[N],null,{argument:{callee:'m.set'}}],
  ['k0-math.js','hash','act_hash',[N,N,N]],
  ['kh-animate.js','anim.multiplies','multiplies',[S]],
  ['kh-animate.js','anim.shortAngle','short_angle',[N,N]],
  ['kh-animate.js','anim.wave','wave',[N,N,N,N]],
  ['ki-deform.js','deform.emoteField','emote_field',[S,N,N,N,N]],
  ['kj-acts.js','acts.hitFlash','hit_flash',[N,N],{}],
  ['kj-acts.js','acts.treeFollow','tree_follow',[N,N],{
    P:{source:'T.PERFORMANCE',fields:{'tree.lag':N,'tree.amplitude':N,'tree.frequency':N,'tree.decay':N}}
  }],
  ['kj-acts.js','acts.cloud','cloud',[{period:N,phase:N,x:N,y:N,z:N,drift:N,meander:N},N,N],{}],
  ['kj-acts.js','acts.breathe','breathing',[N,{k:N,rate:N,phase:N}],{}],
  ['kj-acts.js','acts.hit','hit',[N,S,N],{}],
  ['kj-acts.js','acts.envelope','envelope',[N,N],{
    F:{source:'T.FEEL',local:true,fields:{appear:N,exit:N,overshoot:N,overshootTime:N,decay:N,shrink:N,rise:N}}
  }],
  ['kj-acts.js','acts.fell','fell',[N,N],{}],
  ['kj-acts.js','acts.gait','gait',[N,N],{
    P:{source:'T.PERFORMANCE',fields:{'gait.swingFraction':N}}
  }],
  ['kj-acts.js','acts.bird','bird',[{takeoffDuration:N,at:N,duration:N,arc:N,
    'from.x':N,'from.y':N,'from.z':N,'to.x':N,'to.y':N,'to.z':N},N],{}],
  ['kj-acts.js','acts.swingFollow','swing_follow',[N,S],{
    P:{source:'T.PERFORMANCE',fields:{'follow.delay':N,'follow.decay':N},
      lookups:{follow:{key:'kind',fallback:'work',type:N}}}
  }],
  ['kj-acts.js','acts.smear','smear',[N,'number[2]',N],{
    P:{source:'T.PERFORMANCE',fields:{'smear.maxLength':N,'smear.threshold':N}}
  },{callback:1}],
  ['kj-acts.js','acts.leaf','leaf',[{phase:N,vx:N,vz:N,origin:'number[3]',landAt:N,life:N,size:N},N,N],
    {},{marker:{index:0,field:'landAt'}}],
  ['kj-acts.js','acts.butterflies','butterflies',[{x:N,z:N,floor:N},N,N,N],{},{batch:true}]
];
const privateKernels=[
  ['kf-creature.js','scl','creature_scale',[N,N,N]],
  ['kn-frame-splats.js','palette','frame_color',['number[3]'],'map'],
  ['phe-motion-fx.js','inRange','fx_range',[N,N,N]],
  ['phg-animation-timeline.js','mod','timeline_mod',[N,N]],
  ['p80zz-hybrid-cage.js','coordinate','cage_coordinate',[N]],
  ['kr-route-followers.js','mod','route_mod',[N,N]],
  ['kr-route-followers.js','positive','route_positive',[N]],
  ['phc-clip-sequence.js','xz','sequence_xz',['number[3]','number[3]']],
  ['phc-clip-sequence.js','distance','sequence_distance',['number[3]','number[3]']],
  ['pha-pose-blocking.js','unit','blocking_weight',[N]],
  ['phb-motion-review.js','horizontal','review_horizontal',['number[3]','number[3]']],
  ['phb-motion-review.js','smooth','review_smooth',[N]],
  ['p04-time-domains.js','time','domain_time',[N]],
  ['p04-time-domains.js','near','domain_near',[N,N]],
  ['p04-time-domains.js','floor','domain_floor',[N]],
  ['kj-pose-correctives.js','scaleFor','corrective_scale',[N]],
  ['kj-view-poses.js','angle','view_angle',[N]],
  ['par-deformation-motion.js','coordinate','landmark_coordinate',[N]],
  ['phd-authored-contacts.js','unit','contact_weight',[N]],
  ['phd-authored-contacts.js','phase','transfer_phase',[N,'{reachStart:number,time:number,settleEnd:number}']]
];

// Lift a private table such as FR[kind] || FR.windup. Never freeze a
// public object. Admit literal rows, a direct alias to an earlier entry,
// and Object.keys(table), which exposes names without exposing the data.
export function emitNumberTable(fn,{name,id,width}){
  const fail=message=>{throw new SyntaxError(name+': '+message);};
  if(!/^[a-z][a-z_0-9]*$/.test(id)||!Number.isSafeInteger(width)||width<1)fail('invalid schema');
  if(!ts.isBlock(fn.body)||!fn.body.statements.length||!fn.parameters.length)fail('expected a lookup function');
  const first=fn.body.statements[0];
  if(!ts.isVariableStatement(first)||!(first.declarationList.flags&ts.NodeFlags.Const))fail('expected constant lookup');
  const expr=first.declarationList.declarations[0]?.initializer;
  if(!expr||!ts.isBinaryExpression(expr)||expr.operatorToken.kind!==ts.SyntaxKind.BarBarToken||
     !ts.isElementAccessExpression(expr.left)||!ts.isPropertyAccessExpression(expr.right)||
     expr.left.questionDotToken||expr.right.questionDotToken)fail('expected table[key] || table.default');
  const read=expr.left.expression,backup=expr.right.expression,key=expr.left.argumentExpression;
  if(!ts.isIdentifier(read)||read.text!==name||!ts.isIdentifier(backup)||backup.text!==name||
     !ts.isIdentifier(key)||!ts.isIdentifier(fn.parameters[0].name)||key.text!==fn.parameters[0].name.text)
    fail('unexpected selector');
  const table=bindingAt(read);
  if(table?.kind!=='value'||bindingAt(backup)!==table||!ts.isObjectLiteralExpression(table.expr))
    fail('expected an immutable table binding');
  const reg=table.expr.parent,scope=reg.parent.parent.parent;
  if(!ts.isVariableDeclaration(reg)||!ts.isIdentifier(reg.name)||table.expr.end>fn.getStart())fail('unexpected declaration');
  const entries=new Map(),sources=[],allowed=new Set([reg.name,read,backup]);
  const literal=node=>ts.isNumericLiteral(node)&&Number.isFinite(Number(node.text))||
    ts.isPrefixUnaryExpression(node)&&node.operator===ts.SyntaxKind.MinusToken&&ts.isNumericLiteral(node.operand)&&
      Number.isFinite(Number(node.operand.text));
  function add(key,target){
    if(!/^[a-zA-Z][\w.-]*$/.test(key)||Object.hasOwn(Object.prototype,key)||entries.has(key))
      fail('invalid or duplicate row group '+key);
    entries.set(key,target);
  }
  for(const field of table.expr.properties){
    if(!ts.isPropertyAssignment(field)||!(ts.isIdentifier(field.name)||ts.isStringLiteral(field.name))||
       !ts.isArrayLiteralExpression(field.initializer)||!field.initializer.elements.length)
      fail('expected nonempty literal row groups');
    for(const row of field.initializer.elements)
      if(!ts.isArrayLiteralExpression(row)||row.elements.length!==width||!row.elements.every(literal))
        fail('expected '+width+' numeric columns');
    const arrow=ts.createSourceFile('table.js','()=>'+field.initializer.getText(),ts.ScriptTarget.Latest,true,ts.ScriptKind.JS);
    const target=id+'_'+sources.length;
    add(field.name.text,target);
    sources.push(emitScalarInk(arrow.statements[0].expression,target,{types:[]}).source);
  }
  for(const statement of scope.statements){
    if(!ts.isExpressionStatement(statement)||statement.end>=fn.getStart()||statement.getStart()<table.expr.end)continue;
    const alias=statement.expression;
    if(!ts.isBinaryExpression(alias)||alias.operatorToken.kind!==ts.SyntaxKind.EqualsToken||
       !ts.isPropertyAccessExpression(alias.left)||!ts.isPropertyAccessExpression(alias.right)||
       alias.left.questionDotToken||alias.right.questionDotToken||bindingAt(alias.left.expression)!==table||
       bindingAt(alias.right.expression)!==table)continue;
    const target=entries.get(alias.right.name.text);
    if(!target)fail('forward or missing alias');
    add(alias.left.name.text,target);
    allowed.add(alias.left.expression);
    allowed.add(alias.right.expression);
  }
  function validate(node){
    if(ts.isIdentifier(node)&&node.text===name&&!allowed.has(node)&&bindingAt(node)===table){
      const call=node.parent;
      if(!ts.isCallExpression(call)||call.arguments.length!==1||call.arguments[0]!==node||
         !ts.isPropertyAccessExpression(call.expression)||call.expression.name.text!=='keys'||
         !ts.isIdentifier(call.expression.expression)||call.expression.expression.text!=='Object'||
         bindingAt(call.expression.expression)!==undefined)fail('table escaped or was modified');
    }
    ts.forEachChild(node,validate);
  }
  validate(scope);
  const fallback=entries.get(expr.right.name.text);
  if(!fallback)fail('missing default group');
  sources.push('pub fn '+id+'(key:String)->List<List<f64>> {');
  for(const [name,target] of entries)if(target!==fallback)
    sources.push('    if key=='+JSON.stringify(name)+' { return '+target+'(); }');
  sources.push('    return '+fallback+'();','}');
  return sources.join('\n');
}

// The lexical declarations matter for constants such as TAU, local Math
// aliases in emoteField, and captured helpers in the original module.
export function generateAnimation(api,layouts={}){
  const lines=[
    'module Studio.AnimationRaised;', '',
    '// Generated by scripts/raising/animation.mjs from pinned Studio modules.',
    'import "js_number.ink" as number;',
    'import "js_math.ink" as numeric;',
    'import "js_vectors.ink" as vectors;', ''
  ];
  const files=new Map();
  for(const [file,path,id,types,captures,shape={}] of kernels){
    if(!files.has(file)){
      const ast=ts.createSourceFile(file,readFileSync(join(kit,file),'utf8'),ts.ScriptTarget.Latest,true,ts.ScriptKind.JS);
      assert.equal(ast.parseDiagnostics.length,0);
      const entries=new Map();
      function visit(node){
        if(ts.isArrowFunction(node)||ts.isMethodDeclaration(node)){
          const key=node.getText();
          if(entries.has(key))entries.set(key,null);else entries.set(key,node);
        }
        ts.forEachChild(node,visit);
      }
      visit(ast);
      files.set(file,entries);
    }
    const fn=path.split('.').reduce((src,key)=>src[key],api.KIT);
    const node=files.get(file).get(Function.prototype.toString.call(fn));
    assert.ok(node,'Unknown or ambiguous source for KIT.'+path);
    const options={types,captures,...shape},metadata={};
    let config;
    if(shape.width){
      config=specializeDestination(node,options);
      metadata.destination=config.destination;
    }else if(shape.argument){
      config=specializeCallArgument(node,options);
    }else if(shape.callback!==undefined){
      const {sampler,result,callback,arity,width}=specializeSamples(node,options);
      const name=id+'_points';
      lines.push('// KIT.'+path+' callback times',emitScalarInk(sampler.node,name,{types:sampler.types,link:true}).source,'');
      metadata.sampler={id:name,layout:sampler.layout,callback,arity,width};
      config=result;
    }else if(shape.batch){
      const {query,result,arity,limit}=specializeBatch(node,options);
      const name=id+'_count';
      lines.push('// KIT.'+path+' item count',emitScalarInk(query.node,name,{types:query.types,link:true}).source,'');
      metadata.batch={id:name,layout:query.layout,arity,limit};
      config=result;
    }else if(shape.marker){
      config=specializeMarker(node,options);
      metadata.marker=config.marker;
    }else config=captures?specializeParameters(node,options):{node,types};
    if(config.layout)layouts[path]={id,layout:config.layout,...metadata};
    const {source}=emitScalarInk(config.node,id,{types:config.types,link:true});
    lines.push('// KIT.'+path,source,'');
  }
  const frames=files.get('kj-acts.js').get(Function.prototype.toString.call(api.KIT.acts.frames));
  assert.ok(frames,'Unknown or ambiguous source for KIT.acts.frames');
  lines.push('// KIT.acts.frames',emitNumberTable(frames,{name:'FR',id:'act_rows',width:6}),'');
  for(const [file,local,id,types,sourceKind] of privateKernels){
    const ast=ts.createSourceFile(file,readFileSync(join(kit,file),'utf8'),ts.ScriptTarget.Latest,true,ts.ScriptKind.JS);
    assert.equal(ast.parseDiagnostics.length,0);
    const candidates=[];
    function inspect(node){
      if(ts.isVariableDeclaration(node)&&ts.isIdentifier(node.name)&&node.name.text===local&&
         node.parent.flags&ts.NodeFlags.Const&&node.initializer){
        const fn=node.initializer;
        if(!sourceKind&&ts.isArrowFunction(fn))candidates.push(fn);
        // A reviewed array mapper can also be used by a streaming or
        // paged caller. Preserve its lexical scope and tuple bindings.
        if(sourceKind==='map'&&ts.isCallExpression(fn)&&!fn.questionDotToken&&
           ts.isPropertyAccessExpression(fn.expression)&&!fn.expression.questionDotToken&&
           fn.expression.name.text==='map'&&fn.arguments.length===1&&ts.isArrowFunction(fn.arguments[0])&&
           fn.arguments[0].parameters.length===1)candidates.push(fn.arguments[0]);
      }
      if(!sourceKind&&ts.isFunctionDeclaration(node)&&node.name?.text===local)candidates.push(node);
      ts.forEachChild(node,inspect);
    }
    inspect(ast);
    assert.equal(candidates.length,1,'Unknown or ambiguous helper '+file+' '+local);
    const {source}=emitScalarInk(candidates[0],id,{types,link:true});
    lines.push('// '+file+' '+local,source,'');
  }
  // The camera sampler's hash and noise functions are private to its
  // closure. Resolve them in that file so Math, smooth and local captures
  // follow the same binding checks as exported Studio methods.
  const cameraFile=join(kit,'..','camera-impulses.js');
  const camera=ts.createSourceFile('camera-impulses.js',readFileSync(cameraFile,'utf8'),ts.ScriptTarget.Latest,true,ts.ScriptKind.JS);
  assert.equal(camera.parseDiagnostics.length,0);
  const call=camera.statements[0].declarationList.declarations[0].initializer;
  assert.ok(ts.isCallExpression(call)&&ts.isParenthesizedExpression(call.expression));
  const closure=call.expression.expression;
  assert.ok(ts.isArrowFunction(closure)&&ts.isBlock(closure.body));
  for(const name of ['hash','noise']){
    const matches=closure.body.statements.filter(node=>ts.isFunctionDeclaration(node)&&node.name?.text===name);
    assert.equal(matches.length,1,'Missing camera helper '+name);
    const {source}=emitScalarInk(matches[0],'camera_'+name,{types:[N,N],link:true});
    lines.push('// CameraImpulses.'+name,source,'');
  }
  return lines.join('\n');
}
export function signatures(layouts){
  return '// Generated by scripts/raising/animation.mjs from reviewed signatures.\nexport const signatures='+
    JSON.stringify(layouts,null,2)+';\n';
}

if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)){
  const layouts={},source=generateAnimation(require('ink-studio').load(),layouts);
  for(const [path,text] of [['src/animation_raised.ink',source],['web/animation-signatures.mjs',signatures(layouts)]]){
    const file=new URL('../../'+path,import.meta.url);
    if(process.argv.includes('--check'))assert.equal(readFileSync(file,'utf8'),text);
    else writeFileSync(file,text);
  }
}
