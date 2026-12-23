import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portgraph/groups.mjs';
import {installGroups} from '../web/portgraph-groups.mjs';
import {valid,literal} from '../web/portgraph.mjs';
const {near,report}=suite('portgraph-groups');
const get=path=>path.split('.').reduce((v,k)=>v[k.replaceAll('%2E','.')],original);
const paths=new Map(),used=new Set();
const privateTypes=new Set(),services=new Set();
const invoked=new Map();
const tracked=Object.fromEntries(Object.entries(I).map(([key,fn])=>[key,(...args)=>{
  invoked.set(key,(invoked.get(key)??0)+1);
  return fn(...args);
}]));
installGroups({ink:name=>{assert.equal(name,'portgraph_groups');return tracked;},
  original:path=>{
    assert.equal(path,'KIT.procedural.graphTypes.validator');
    return type=>{privateTypes.add(type);return get(path)(type);};
  },
  load:path=>{services.add(path);return get(path);},
  provide(path,fn,{partial}){
    assert.equal(partial,['graphTypes.validator','graph.group','graph.operationSchema','graph.operations.quantity%2Econvert.specialize',
      'operations.atlas%2Ecompile.run','operations.model%2Emodifiers.run']
      .some(key=>path.endsWith('.'+key)));
    assert.equal(typeof get(path),'function',path);
    assert(!paths.has(path));
    paths.set(path,[get(path),fn]);
  }},{valid,literal});
assert.equal(invoked.size,0,'group installation must not call Ink');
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
  'functionLocals','trace','sceneMesh','worldFrame','liveSnapshot','unknown','constructor','__proto__','',null,undefined,1,
  'vectorDocument','fontResource','shape2d','shapeLibrary','scatterSurface','fieldSpriteMaterial','fieldSpriteSurface',
  'world','renderFrame','path','palette','atlas','audio','gridField','pointBuffer','eventLog'];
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
assert.deepEqual(privateTypes,new Set(['fontResource','vectorDocument']));
const [refValidator,validator]=pair('graphTypes.validator');
function contract(type,valid,bad=[]){
  const expected=refValidator(type),actual=validator(type);
  assert.equal(actual,validator(type),type+' stable validator identity');
  assert(expected(valid),type+' fixture');
  for(const input of [valid,...bad]){
    const reference=expected(input);
    const result=actual(input);
    assert.equal(result,reference,type+' return identity');
    near(reference,result,type,0);
    compare(pair('graphTypes.validator'),fn=>fn('array<array<'+type+'>>')([[input]]),type+' nested');
  }
}
const pixels={width:1,height:1,data:new Float32Array([1.5,0,-1,.5])};
const one={width:1,height:1,data:[.3]};
const wide=new Float64Array(16388);
wide[16387]=1.01;
contract('raster',pixels,[{...pixels,channels:0},{...pixels,channels:2},{...one,data:[Infinity]},
  {...one,data:new BigUint64Array(1)},{...one,data:Array(1)},{...one,data:['1']}]);
contract('displayRaster',{...pixels,data:new Uint8ClampedArray(4)},[pixels,{...one,colorSpace:'srgb-linear'}]);
contract('linearRaster',pixels,[{width:4097,height:1,data:wide},{...pixels,data:new Uint8Array(4)},
  {...pixels,colorSpace:'srgb'},{...pixels,data:[1,2,3,-.1]}]);
contract('scalarRaster',one,[pixels,{...one,colorSpace:'srgb'}]);
contract('reliefHeight',one,[null,pixels]);
contract('image',one,[{...one,width:NaN},{width:0,height:1,data:0}]);
const poly={points:[[1,2,3],[0,0,0],[1,0,0]],faces:[new Uint16Array([0,1,2])]};
const packed={positions:new Float64Array(poly.points.flat()),indices:[0,1,2]};
contract('mesh',poly,[packed,{...packed,indices:[1,1,3]},{...poly,faces:[[2,2,-1]]},{...packed,indices:[1,2]}]);
contract('geometry',packed,[poly,{points:[],faces:[]},{positions:null}]);
contract('path',poly,[poly.points,{...poly,closed:0},[[0,0],[1,2,3]]]);
contract('palette',{palette:['#c0ffee',0xffffff,[.5,0,1]]},[[0xff0000],['#fff'],[[0,1,2]]]);
const atlas={metadata:{width:1,height:1,frames:[{rect:{x:0,y:0,width:1,height:1}}]},images:{color:[0,0,0,255]}};
contract('atlas',atlas,[{...atlas,metadata:{width:1,height:1,scenery:{}}},{...atlas,images:{color:[1,0,0,1.5]}},
  {...atlas,metadata:{...atlas.metadata,width:0}},{...atlas,metadata:{...atlas.metadata,frames:[{rect:{x:1,y:0,width:1,height:1}}]}},
  {[Symbol.for('ink-studio.sprite-atlas')]:true,select(){},snapshot(){}}]);
const audio={sampleRate:44100,channels:2,samples:new Float32Array([-1,1,.5,0])};
contract('audio',audio,[{...audio,samples:[1,0,1]},{...audio,samples:[1,-1.1]},{...audio,sampleRate:'48'}]);
contract('frameRate',{numerator:30000,denominator:1001},[.001,1000,1001,{numerator:1,denominator:0}]);
const camera={width:1,height:1,view:new Float32Array(16),tangent:1,ortho:false,clipNear:.1,clipFar:1};
contract('cameraGrid',camera,[{...camera,clipFar:.1},{...camera,ortho:1}]);
const grid={format:'ink-studio/grid-field',version:1,shape:[2,1],components:2,origin:[0,0],spacing:[1,1],
  frame:'local',unit:'m',data:new Float32Array(4)};
contract('gridField',grid,[{...grid,components:1},{...grid,spacing:[-1,0]},{...grid,shape:[0,2]}]);
const trace={format:'ink-studio/sample-trace',version:1,sampleRate:8000,startSample:0,frames:2,
  channels:{'0.left':{unit:'Pa',samples:[1,2]}}};
contract('trace',trace,[{...trace,frames:0},{...trace,startSample:Number.MAX_SAFE_INTEGER},
  {...trace,channels:{constructor:{unit:'m',samples:[1,2]}}}]);
const points={format:'ink-studio/point-buffer',version:1,count:2,frame:'world',unit:'m',positions:new Float32Array(6),
  velocities:new Float64Array(6),velocityValid:new Uint8Array([1,0]),ids:['x',2]};
contract('pointBuffer',points,[{...points,ids:[1,1]},{...points,velocityValid:[1,2]},{...points,velocities:undefined}]);
const event={event:{kind:'contact'},at:{numerator:0,denominator:1},exact:{numerator:'0',denominator:'2'}};
const log={format:'ink-studio/event-log',version:1,entries:[event],dropped:0};
contract('eventLog',log,[{...log,entries:[{...event,at:-1}]},{...log,entries:[{...event,exact:{numerator:'01',denominator:'1'}}]}]);
const world={format:'ink-studio/world-graph-frame',version:1,world:'A',branch:'main',tick:0,seed:-1,dt:.1,eventFrom:1,events:[],samples:{}};
contract('worldFrame',world,[null,{...world,eventFrom:2},{...world,branch:'prototype'}]);
contract('world',{count:1,data:new Float32Array(16)},[{count:2,data:[1]}]);
contract('renderFrame',{w:1,h:1,rgb:[1,2,3]},[{w:1,h:1,rgb:[1,2]}]);
contract('fieldSpriteMaterial',{format:'ink-studio/field-sprite-material',sample(){}});
contract('fieldSpriteSurface',{format:'ink-studio/field-sprite-surface',value:one,position:one,normal:one,illumination:one,coverage:one});
const images=original.KIT.procedural.graphImages;
const color=images.declare({width:2,height:1,data:new Uint8Array([255,0,0,128,0,255,255,255])},{intent:'color',layout:'rgba'});
const gray=images.declare({width:2,height:1,data:new Uint8Array([8,244])},{intent:'data'});
for(const [name,source] of [['sampleGray',gray],['sampleColor',color]]){
  const main=pair('graph.operations.fn%2E'+name+'.run');
  const alias=pair('graphFunctions.operations.fn%2E'+name+'.run');
  assert.equal(main[0],alias[0]);
  assert.equal(main[1],alias[1]);
  for(const options of [{},{filter:'linear',wrapU:'mirror',wrapV:'wrap',mip:.6,mipFilter:'linear'},
    {filter:'bad'},{mip:-1},{unexpected:true}])for(const uv of [[.25,.5],[-2.1,.6],[NaN,0]]){
    compare(main,fn=>{
      const cache=images.textureSampling.createCache(),context={calls:0,textureCache(){this.calls++;return cache;}};
      const value=fn({source,uv,...options},context);
      assert.equal(context.calls,1);
      return {value,bytes:cache.bytes};
    },name);
  }
  const success=compare(alias,fn=>fn({source,uv:[0,0]}),name);
  assert(success.result);
  compare(alias,fn=>fn({source:{},uv:[1,2]}),name+' invalid texture');
  assert(services.has('KIT.procedural.graphImages.textureSampling.'+name));
}
for(const [name,method] of [['materialSample','sample'],['rasterLayer','layer']]){
  const f=pair('graph.operations.'+name+'.run');
  for(const uv of [[.2,.4],new Float32Array([.5,.6]),new Set([1,2,3])]){
    const result=compare(f,fn=>{
      const sentinel={height:.5},calls=[];
      const source={[method](...args){assert.equal(this,source);calls.push(args);return sentinel;}};
      const value=fn({source,uv,layer:'ink',tag:'idle'},{time:.75});
      assert.equal(method==='sample'?value:value.value,sentinel);
      return calls;
    },name+' call shape');
    assert(result.result);
  }
  for(const source of [{},null])compare(f,fn=>fn({source,uv:[1,2]},{}),name+' bad handle');
}
const compileAtlas=pair('graph.operations.atlas%2Ecompile.run'),arrayAtlas=pair('graph.arrays.operations.atlas%2Ecompile.run');
assert.equal(compileAtlas[0],arrayAtlas[0]);
assert.equal(compileAtlas[1],arrayAtlas[1]);
const rawAtlas={metadata:{width:1,height:1,frames:[{frame:0,yaw:0,rect:{x:0,y:0,width:1,height:1}}]},
  images:{color:Uint8Array.of(200,30,20,255)}};
assert(compare(compileAtlas,fn=>{
  const {value}=fn({source:rawAtlas});
  assert.equal(fn({source:value}).value,value);
  return value.snapshot();
},'atlas snapshot').result);
compare(arrayAtlas,fn=>fn({source:{}}),'atlas invalid');
assert(services.has('KIT.sprite.atlas'));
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
const prefab=pair('graph.operations.model%2Eprefab.run'),review=pair('graph.operations.model%2Ecompare.run');
const part=(id,splitFrom)=>({id,splitFrom,value:{points:[1,2,3]}});
const define=(rows,extra={})=>({model:'test',revision:1,sections:{parts:rows},...extra});
function build(spec){
  return compare(prefab,fn=>{
    const {value}=fn(spec);
    assert(Object.isFrozen(value)&&Object.isFrozen(value.generation.sections));
    return value;
  },'prefab').result;
}
const before=build(define({a:[part('q'),part('a'),part('k')],b:[part('b'),part('t')]},
  {base:{parts:{existing:{}}}}));
assert(before);
for(const after of [
  build(define([part('splitB','b'),part('splitA','b'),part('q'),part('added'),part('z','absent')],{revision:3})),
  build(define([part('new','b'),part('q'),part('child','q'),part('z','existing'),part('d','existing')])),
  build(define([part('k'),part('q'),part('n','t'),part('m','t')],{model:'changed'})),
  build(define(Array.from({length:70},(_,i)=>part('p'+i,'b')))),
  {parts:{b:{}}},{}
]){
  assert(after);
  assert(compare(review,fn=>fn({before,after}),'member review').result);
}
const worldSpec=define([],{kind:'world',sections:{systems:[part('system')],entities:[part('0'),part('_x')]}});
const generated=build(worldSpec);
assert(generated&&!Object.hasOwn(generated,'solids'));
compare(review,fn=>fn({before:{},after:generated,kind:'world'}),'world sections');
for(const raw of [define([part('same'),part('same')]),define([part('q','q')]),define([part('constructor')]),
  define(Array(10001)),define([part('x')],{base:{parts:{x:{}}}}),define([{id:'ok',value:{bad:NaN}}]),
  define([], {kind:'world'}),define([],{base:{constructor:2}}),null,{}])
  compare(prefab,fn=>fn(raw),'invalid generation');
for(const after of [null,{generation:{}},{...before,parts:{}},{...before,generation:{...before.generation,sections:{bad:{}}}}])
  compare(review,fn=>fn({before,after}),'invalid member review');
const modify=pair('graph.operations.model%2Emodifiers.run');
const document=original.KIT.meshTopology.fromIndexed({id:'panel',positions:[0,0,0,1,0,0,0,1,0],indices:[0,1,2]});
const mirror={id:'mirror',kind:'mirror',normal:[1,0,0],flipU:true};
for(const modeling of [false,true])for(const modifiers of [[],[mirror],[{...mirror,viewFrom:[1,2,3]}]]){
  const out=compare(modify,fn=>{
    const calls=[];
    const result=fn({source:document,modifiers,targets:{}},{modeling,recordModeling({stages}){calls.push(stages.map(v=>v.kind));}});
    assert.equal(calls.length,Number(modeling));
    return {result,calls};
  },'modifier diagnostics');
  assert(out.result);
}
compare(modify,fn=>fn({source:document,modifiers:[{...mirror,normal:[0,0,0]}],targets:{}},{}),'bad modifier');
assert(services.has('KIT.meshTopology.evaluateModifiers'));
assert.deepEqual(used,new Set(paths.keys()));
assert.equal(paths.size,54);
for(const key of Object.keys(I).filter(key=>key.startsWith('graph_call__')))
  assert.equal(invoked.get(key),1,'cached call plan '+key);
report();
