import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portgraph/groups.mjs';
import {installGroups} from '../web/portgraph-groups.mjs';
import {valid,literal} from '../web/portgraph.mjs';
const {near,report}=suite('portgraph-groups');
const get=path=>path.split('.').reduce((v,k)=>v[k.replaceAll('%2E','.')],original);
const paths=new Map(),used=new Set();
installGroups({ink:name=>{assert.equal(name,'portgraph_groups');return I;},original:get,
  provide(path,fn,{partial}){
    assert.equal(partial,['graphTypes.validator','graph.group','graph.operationSchema','graph.operations.quantity%2Econvert.specialize']
      .some(key=>path.endsWith('.'+key)));
    assert.equal(typeof get(path),'function',path);
    assert(!paths.has(path));
    paths.set(path,[get(path),fn]);
  }},{valid,literal});
function pair(name){
  const path='KIT.procedural.'+name;
  used.add(path);
  return paths.get(path);
}
function attempt(fn){
  try{return {result:fn()};}
  catch(e){if(e.name==='AssertionError')throw e;return {error:e.name,message:e.message};}
}
function compare(fns,call,label){
  const [expected,actual]=fns.map(fn=>attempt(()=>call(fn)));
  assert.deepStrictEqual(actual,expected,label);
  near(expected,actual,label);
  return actual;
}
const names=['any','number','integer','unitScalar','string','boolean','vec2','vec3','vec4','srgb','rgb8','srgb-linear',
  'pixels','uv','worldPosition','seconds','frames','frameRate','axialDepth','pixelCount','array','array<number>',
  'array<integer>','array<array<frames>>','array<array<number>>','array<field>','array<unknown>','array<>','array<string>',
  'points','geometry','mesh','record','field','cameraGrid','image','raster','typedImage','heightImage','colorImage',
  'normalImage','grayImage','linearRaster','scalarRaster','displayRaster','reliefHeight','regionField','materialChannels',
  'functionLocals','trace','sceneMesh','worldFrame','liveSnapshot','unknown','constructor','__proto__','',null,undefined,1];
for(const k of ['validType','validResultType','validInputType']){
  const f=pair('graphFunctions.'+k);
  for(const name of names)compare(f,g=>g(name),k+' '+name);
}
for(const k of ['graphFunctions.compatible','graphTypes.compatible','graphTypes.conversion']){
  const f=pair(k);
  for(const a of names)for(const b of names)compare(f,g=>g(a,b),k+' '+a+' '+b);
}
for(const name of names){
  compare(pair('graphTypes.description'),g=>g(name),'description '+name);
  compare(pair('graphTypes.validator'),g=>{
    const v=g(name);
    return v&&[undefined,null,0,1,.5,-1,Infinity,NaN,'',true,false,{},[],[0,1],[0,1,2],[1,1,1,1],[[1,2]],Array(3),
      {width:1,height:1,data:[1,2,3]},new Float64Array([1,2]),()=>0].map(x=>attempt(()=>v(x)));
  },'validator '+name);
}
const sort=pair('graph.arrays.stableSort');
for(const items of [[1,2,1,-0,0],['a','aa','𐀀','\ue000','a','\ud800'],[1,''],[Infinity],[],Array(4),null]){
  for(const order of [undefined,'asc','desc','bad'])compare(sort,fn=>{
    const calls=[];
    const output=attempt(()=>fn(items,(item,i)=>{calls.push([item,i]);return item;},order));
    return {calls,output};
  },'sort '+order);
}
compare(sort,fn=>fn([{a:2},{a:1},{a:2,b:3}],row=>row.a,'desc'),'ties');
for(const n of [1,2,3,7,8,9,31,64,65,257])for(const order of ['asc','desc']){
  const items=Array.from({length:n},(_,i)=>({value:(i*29)%13,id:i}));
  compare(sort,fn=>fn(items,row=>row.value,order),'merge '+n);
  compare(sort,fn=>fn(items,row=>'🫐'+String(row.value),order),'UTF-16 '+n);
}
compare(sort,fn=>fn([,2,,1,,3],x=>x),'sparse sort');
compare(sort,fn=>fn(Array(100001),x=>x),'sort cap');
function op(name){
  return pair('graph.operations.'+name.replace('.','%2E')+'.specialize');
}
function schema(result){
  const {instantiate,run,...ports}=result;
  return {ports,create:typeof instantiate,run:typeof run};
}
const flows=()=>({time:1.25,take:'take',seed:7,textureCache:'cache',
  functionExecution:{system:{time:2,seed:7,position:[0,1],size:[2,3],context:{foo:[4,5]}},work:{remaining:40}}});
for(const name of names)compare(op('data.typed'),fn=>{
  const data=fn({type:name});
  const v={a:2};
  assert.equal(data.run({value:v}).value,v);
  return schema(data);
},'typed '+name);
for(const kind of ['map','filter','sort','mapById','reduce']){
  const name='array.'+kind,f=op(name),spec={op:name,group:'g'};
  const keyed=kind==='mapById',reducing=kind==='reduce',filter=kind==='filter';
  const inputs={item:{type:keyed?'record':'number'},index:'number',extra:{type:'string',default:'x'},
    ...(reducing&&{accumulator:'number'})};
  const output=filter?'boolean':'number';
  for(const result of [false,true])assert.ok(compare(f,fn=>{
    const log=[];
    let next=0;
    const port=result?'result':'value';
    const group={system:true,inputs,outputs:{[port]:{type:output}},functionResult:result?output:undefined,
      expandedNodes:2,instantiate(){
        const id=++next;
        log.push(['open',id]);
        let visits=0;
        const call=(args,ctx,workers)=>{
          log.push(['call',id,args,ctx,workers]);
          visits++;
          if(args.extra==='fail')throw new RangeError('worker failure');
          const value=filter?args.extra==='invalid'?1:args.item>1:reducing?args.accumulator+args.item:
            keyed?visits:kind==='sort'?args.item%2:args.item+visits;
          return {[port]:value};
        };
        call.clear=()=>log.push(['clear',id]);
        return call;
      }};
    const definition=fn(spec,{g:group}),run=definition.instantiate();
    const items=keyed?[{id:'1'},{id:'_second',splitFrom:'1'},{id:'A.b-c'}]:[4,1,3];
    function execute(items,sequence,extra='ok',seed=-27){
      const values={items,extra,...(reducing&&{initial:10}),...(kind==='sort'&&{direction:'desc'})};
      log.push(attempt(()=>run(values,{...flows(),sequence,seed},'worker')));
    }
    execute(items,undefined);
    execute(items,'a');
    execute(items.slice(1).reverse(),'a','ok',null);
    execute(items.slice(0,1),'b');
    execute(items,undefined,'fail');
    if(filter)execute(items,undefined,'invalid');
    if(keyed)for(const id of ['1','constructor','!bad','',null,'a'.repeat(97)])execute([{id:'1'},{id}],'c');
    if(keyed)execute([{id:'a',splitFrom:'a'}],'c');
    execute([],'c');
    execute(Array(50001),'c');
    run.clear();
    return {schema:schema(definition),log};
  },name+' function='+result).result);
  for(const [sockets,out] of [[{},output],[{...inputs,index:'boolean'},output],[{...inputs,items:'number'},output],
    [{...inputs,accumulator:'string'},output],[inputs,'unknown'],[inputs,'record'],[{...inputs,item:'number'},output],
    [{...inputs,direction:'string',initial:'number'},output],[{item:'array<vec3>'},'array<frames>']]){
    compare(f,fn=>schema(fn(spec,{g:{inputs:sockets,outputs:{value:out},instantiate(){}}})),name+' contract');
  }
  compare(f,fn=>fn(spec,{}),name+' missing group');
}
compare(op('array.sort'),fn=>{
  const s=fn({op:'array.sort'});
  return [schema(s),s.run({items:['z','b','a']}),s.run({items:[1,4,2],direction:'desc'})];
},'standalone sort');

for(const name of ['scope','get','set','system','branch','sequence','loop','withSystem']){
  const f=op('fn.'+name);
  compare(f,fn=>schema(fn({type:'other',params:{name:'constructor'}},{})),name+' invalid');
}
const locals=['scope','get','set','system'].map(k=>op('fn.'+k));
compare([0,1],index=>{
  const [scope,get,set,system]=locals.map(f=>f[index]);
  const top=scope({inputs:{variables:{value:{x:'vec2',y:'number'}}}});
  const child=scope({params:{variables:{flag:'boolean'},parent:{node:'parent'}}});
  const x=[1,2],parent=top.run({x,y:3}).value;
  const current=child.run({parent,flag:true}).value;
  const spec={type:'vec2',params:{name:'x'}},read=get(spec),write=set(spec);
  const updated=write.run({scope:current,value:[3,4]}).value;
  assert.equal(updated.bindings,current.bindings);
  assert.notEqual(parent.bindings.x.value,x);
  const imported=JSON.parse(JSON.stringify(current));
  const adopted=write.run({scope:imported,value:[5,6]}).value;
  const frozen=[current,updated,adopted,adopted.parent,adopted.parent.bindings,adopted.parent.bindings.x,
    read.run({scope:current}).value].map(Object.isFrozen);
  const errors=[attempt(()=>get({...spec,type:'number'}).run({scope:current})),
    attempt(()=>get({type:'number',params:{name:'missing'}}).run({scope:current})),
    attempt(()=>scope({params:{variables:{parent:'vec3'}}})),
    attempt(()=>{let frame=parent;for(let i=0;i<16;i++)frame=child.run({parent:frame,flag:true}).value;})];
  const reads=['time','position','size','seed','context'].map(name=>{
    const s=system({params:{name},...(name==='context'&&{type:'vec2'})});
    return [schema(s),s.run({key:'foo'},flows()),attempt(()=>s.run({key:'absent'},flows()))];
  });
  return {frozen,errors,reads,adopted,updated,current,read:read.run({scope:updated}),
    schemas:[top,child,read,write].map(schema)};
},'typed lexical scopes');
for(const kind of ['branch','sequence','loop','withSystem']){
  const f=op('fn.'+kind);
  for(const limited of [false,true])assert.ok(compare(f,fn=>{
    const log=[];
    function group(label,result='number'){
      const inputs={state:{type:'number'},gain:{type:'number',default:2},...(kind==='loop'&&{index:{type:'integer'}})};
      return {inputs,functionResult:result,expandedNodes:2,system:true,instantiate(){
        log.push(['open',label]);
        let last;
        const call=(args,context,workers)=>{
          log.push([label,args,context.functionExecution.system,context.functionExecution.work.remaining,workers]);
          last=result==='boolean'?args.index<2:args.state+(label==='a'?1:2);
          return {result:last};
        };
        call.inspect=()=>last;
        call.clear=()=>log.push(['clear',label]);
        return call;
      }};
    }
    const groups={a:group('a'),b:group('b'),test:group('test','boolean')};
    const params={steps:['a','b','a'],whenTrue:'a',whenFalse:'b',limit:4,while:'test'};
    const node={group:'a',params};
    const spec=fn(node,groups),run=spec.instantiate(),ctx=flows();
    if(limited)ctx.functionExecution.work.remaining=3;
    for(const condition of [true,false,true]){
      const args=kind==='branch'?{condition,state:1,whenTrue:'a',whenFalse:'b'}:
        kind==='withSystem'?{position:[3,4],size:condition?[2,2]:[0,1],context:{foo:3},state:1}:
        kind==='loop'?{initial:1,count:condition?4:5,limit:4,while:'test'}:{steps:params.steps,initial:1};
      log.push(attempt(()=>run(args,ctx,'workers')),run.inspect());
    }
    run.clear();
    log.push(run.inspect());
    const bad=attempt(()=>schema(fn(node,{...groups,a:{...groups.a,inputs:{...groups.a.inputs,
      [({branch:'condition',sequence:'initial',loop:'count',withSystem:'size'})[kind]]:{type:'integer'}}}})));
    return {schema:schema(spec),log,ctx,bad};
  },kind+' limited='+limited).result);
}
for(const [path,[before,after]] of paths){
  if(!path.includes('graphFunctions.operations.')&&!path.includes('graph.arrays.operations.'))continue;
  const main=path.replace('graphFunctions.operations.','graph.operations.').replace('graph.arrays.operations.','graph.operations.');
  assert.equal(before,paths.get(main)[0]);
  assert.equal(after,paths.get(main)[1]);
  used.add(path);
}
for(const options of [undefined,{seed:-42},{seed:1.5},{limit:2},{limit:250001}]){
  for(const n of [0,5,-1,.5])compare(pair('graph.repeat'),fn=>fn([],n,(a,row)=>[...a,row],options),'repeat');
  for(const values of [[1,2,{id:'a😀'}],[{id:1},{id:'1'}],[{id:1},null],[{id:{}}],null])
    compare(pair('graph.each'),fn=>fn(values,(v,row)=>[v,row],options),'each');
}
for(const options of [{},{cache:0},{dt:0},{checkpoint:1.5},{seed:1.5},{clone:null},
  {clone:v=>({...v})},{initial:{a:undefined}},{initial:{constructor:1}}]){
  compare(pair('graph.simulation'),fn=>{
    const log=[];
    const sim=fn({initial:(inputs,seed)=>({n:inputs.n+seed}),seed:-7,dt:.1,checkpoint:2,cache:2,maxSteps:12,
      step:(state,ctx)=>{log.push(ctx);state.n+=ctx.index;return state;},...options});
    const calls=[];
    for(const [time,version] of [[0,0],[.3,0],[.8,0],[.3,0],[1.2,1],[-1,1],[Infinity,1],[99,1]]){
      const value=attempt(()=>sim.sample(time,{version,inputs:{n:5}}));
      calls.push(value);
      if(value.result)value.result.state.n=999;
    }
    sim.clear();
    calls.push(attempt(()=>sim.sample(.2,{inputs:{n:3}})));
    return {log,calls};
  },'simulation');
}
const quantity={unit:'cm',sampleRate:{numerator:24,denominator:1}};
for(const inputs of [{},{a:'number',b:{type:'vec3',default:[1,2,3],quantity}},
  {bad:'nope'},{a:{type:'string',quantity}},{a:{type:'integer',default:2.5}},{'1x':'number'},
  {constructor:'number'},{[('x').repeat(100)]:'number'},[],{r:{type:'raster',default:1}}])
  compare(pair('graph.operationSchema'),fn=>fn({inputs}),'schema');
for(const [from,to,shape] of [['cm','m','vec3'],['degC','K'],['m','s'],['mm','m','vec4'],['degC','K','vec2'],
  ['m','m'],['m/s','cm/s','vec2'],['bad','m'],['kg','g'],['%','1']]){
  compare(op('quantity.convert'),fn=>{
    const def=fn({params:{from:{unit:from},shape},inputs:{to:{value:{unit:to}}}});
    return [schema(def),...[0,-0,1,100,[1,2,3],NaN,1e308].map(value=>attempt(()=>def.run({value})))];
  },'quantity '+from);
}
for(const opts of [undefined,{system:false,outputs:{result:'number'}},{system:true,outputs:{other:'number'}}]){
  const outcome=compare(pair('graph.group'),fn=>{
    const def=fn({inputs:{x:'number'},nodes:{},outputs:{result:{input:'x'}},result:'number'},opts);
    const run=def.instantiate();
    const values=[run({x:2}),run({x:3},{time:0},{})];
    const inspected=run.inspect().outputs;
    run.clear();
    return {schema:schema(def),values,inspected};
  },'group');
  if(!opts?.outputs?.other)assert.deepEqual(outcome.result.values,[{result:2},{result:3}]);
}
const asyncGroups=[];
for(const make of pair('graph.group')){
  const group=make({inputs:{x:'number'},nodes:{},outputs:{value:{input:'x'}}});
  const evaluate=group.instantiate();
  const result=await evaluate.async({x:42},{time:0});
  asyncGroups.push([schema(group),result,evaluate.inspect().outputs]);
  evaluate.clear();
}
assert.deepEqual(asyncGroups[1],asyncGroups[0]);
assert.equal(asyncGroups[1][1].value,42);
assert.deepEqual(used,new Set(paths.keys()));
assert.equal(paths.size,43);
report();
