import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portworld/physics.mjs';
import {installPhysics} from '../web/portworld-physics.mjs';

const {near:compare,report,number}=suite('portworld-physics');
const near=(expected,actual,name)=>compare(expected,actual,name,0);
const methods=new Map(),tested=new Set(),partial=new Set();
const lookup=path=>path.split('.').reduce((obj,key)=>obj[key],original);
installPhysics({ink:name=>{assert.equal(name,'portworld_physics');return I},original:lookup,load:lookup,
  provide(path,fn,options={}){
    assert(!methods.has(path));
    assert.equal(typeof lookup(path),'function');
    methods.set(path,fn);
    if(options.partial)partial.add(path);
  }});
function pair(name){
  const path='KIT.world.'+name;
  tested.add(path);
  return [lookup(path),methods.get(path)];
}
function test(name,...args){
  const [before,after]=pair(name);
  let expected;
  try{expected=before(...args)}catch(error){
    assert.throws(()=>after(...args),{name:error.name,message:error.message});
    return;
  }
  const actual=after(...args);
  near(expected,actual,name);
  return actual;
}
const air=(...args)=>test('airTransport.airflow',...args);
const move=(...args)=>test('airTransport.transport',...args);
air(0,[],[]);
air(2,[],[]);
move([],[],[],[],[],[],[],[],0);
move([],[],[],[],[],[{decay:1}],[[]],[[]],.1);
for(const n of [1,2,4,7]){
  const rooms=Array.from({length:n},(_,i)=>({volume:1+i*.1}));
  const openings=rooms.map((_,i)=>({from:i,to:i+1,conductance:.01+Math.abs(number()),mixing:.2}));
  openings.push({from:n,to:0,conductance:.2,mixing:0});
  const tracers=[{decay:.1},{decay:0},{decay:1}],exterior=[[.2,0,1]];
  const stock=tracers.map((_,j)=>j===2?Float32Array.from(rooms,()=>number()):rooms.map(()=>number()));
  const emissions=tracers.map(()=>rooms.map(()=>number(.02)));
  for(const closed of [false,true]){
    const settings=openings.map((_,i)=>({open:closed&&i%2===0?0:1,drive:number(.4)}));
    const {flow}=air(n,openings,settings);
    for(const dt of [-.1,-0,.001,1,1e3])move(rooms,exterior,openings,settings,flow,tracers,stock,emissions,dt);
  }
}
for(const Type of [Int8Array,Uint8Array,Uint8ClampedArray,Int16Array,Uint16Array,Int32Array,Uint32Array,Float32Array,Float64Array]){
  const rooms=[{volume:2},{volume:3},{volume:1}];
  move(rooms,[[1.25]],[{from:3,to:0,mixing:.5}],[{open:1}],[.25],[{decay:.1}],
    [new Type([0,-1,123])],[[2.5,-2.7,4294967200]],.5);
}
air(2,[{from:0,to:1,conductance:0}],[{open:1,drive:1}]);
air(1,[{from:0,to:1,conductance:1e308}],[{open:2,drive:1e308}]);
air(3,[{from:0,to:1,conductance:1},{from:1,to:0,conductance:2}],[{open:1,drive:1e-12},{open:1,drive:-1}]);
for(const volume of [0,1e-320,1e308])move([{volume}],[],[],[],[],[{decay:1}],[[1e308]],[[1e308]],1);
for(const options of [null,false,{extra:true},{nearLimit:0},{maxFindings:65},{tolerances:{x:{relative:2}}}])
  test('diagnostics.create',options);
for(const options of [true,{}, {maxFindings:2,tolerances:{flux:{absolute:0,relative:0}}}]){
  const [before,after]=pair('diagnostics.create').map(fn=>fn(options));
  assert(Object.isFrozen(after));
  const apply=(name,...args)=>{
    before[name](...args);
    after[name](...args);
    near(before.report(),after.report(),name);
  };
  apply('limit','work',9,10,{row:1});
  apply('limit','work',9.5,10,{row:1});
  apply('limit','work',9.1,10,{row:1});
  apply('error','flux',-2,4,{row:0},.1,{amount:3});
  apply('error','flux',-0,0,{row:1});
  apply('residual','res',-2,0,{row:2});
  apply('residual','res',-3,0,{row:3});
  apply('failure','overflow',{row:4});
  apply('limit','zero',0,0,{row:5});
  apply('error','overflow',Number.MAX_VALUE,Number.MAX_VALUE,{row:1});
  const forks=[before,after].map(api=>api.fork());
  for(const fork of forks)fork.error('flux',4,1,{row:5});
  before.merge(forks[0]);after.merge(forks[1]);
  near(before.report({step:1}),after.report({step:1}),'merge');
  for(const args of [['limit','work',-1,0,{}],['error','flux',Infinity,2,{}],['residual','x',2,-1,{}],
    ['failure','bad id',{}],['failure','bad',{},NaN]]){
    const [key,...values]=args;
    let expected;
    try{before[key](...values)}catch(error){expected=error.message}
    if(expected)assert.throws(()=>after[key](...values),{message:expected});
    else after[key](...values);
  }
}
for(const links of [{},{a:{ratio:1,residual:.1,units:'kg'},b:{ratio:2,residual:1,units:'K'}},{c:{ratio:-1}}]){
  for(const status of ['ready','converged','limit'])test('diagnostics.coupling',
    {links,status,committed:true,iterations:Object.keys(links).length},{},{time:1});
}
for(const matrix of [[[1,0],[0,1]],[[1,2],[2,4]],[[1,3],[1,9]]])
  test('diagnostics.solve',original.KIT.world.directSolvers.dense(matrix,[1,-2],{relativeTolerance:0}));
for(const converged of [true,false])test('diagnostics.solve',{method:'root',status:'limit',root:0,converged,bracket:[0,1],
  value:2,reason:'steps',residual:2,work:{steps:3}});
for(const input of [0,-3,.25,Number.MAX_VALUE,Infinity])test('diagnostics.remap',
  {source:{id:'left'},target:{id:'right'},ledger:{x:{input,moved:2,escaped:-1,initialized:.5,output:0,units:'m'}}});
test('diagnostics.remap',{source:{},target:{},ledger:{}});
const link=(from,to,count=2,bounds=null)=>({from,to,stencil:{axes:'xz',radius:2,count},bounds});
const chain=Array.from({length:13},(_,i)=>link('x'+i,'x'+(i+1),1));
for(const links of [[],[link('x','y')],[link('a','b',4,{min:[-2,0,0],max:[5,3,4]}),link('b','c')],
  [link('a','b'),link('b','a')],chain,chain.slice().reverse(),[link('a','b',4096),link('b','c')]]){
  const systems=[{spatialCouplings:q=>{assert.equal(q,'query');return links}}];
  const [old,now]=pair('fieldCoupling.relays');
  let expected;
  try{expected=old(systems,'query')}catch(e){assert.throws(()=>now(systems,'query'),{message:e.message});continue}
  const actual=now(systems,'query');
  assert.equal(expected.length,actual.length);
  expected.forEach(({area,...rest},i)=>{
    const {area:current,...value}=actual[i];
    near(rest,value,'relay');
    for(const bounds of [null,{axes:'xz',min:[-1,-2],max:[2,3]},{axes:'xyz',min:[10,0,1],max:[20,2,4]},
      {axes:'xy',min:[-Infinity,0],max:[Infinity,1]}])near(area(bounds),current(bounds),'relay area');
  });
}
for(const raw of [undefined,{factor:4,strength:0,frequency:.1,flow:2,maxCells:1},{extra:true},null,{factor:2.5},
  {strength:Infinity},{factor:1},{flow:-1},{maxCells:260001}])test('atmosphere.options',raw);
const fields={density:{background:0,units:'concentration'},temperature:{background:285,units:'K'},
  fuel:{background:0,units:'concentration'},vapor:{background:0,units:'concentration'},velocity:{background:[0,0,0],units:'world/s'}};
const grid={origin:[-1,0,0],spacing:[.5,.5,.5],size:[3,2,2]};
for(const empty of [true,false]){
  const {document}=original.KIT.procedural.sparseVolume.bake({grid,brickSize:2,fields},(name,p,i)=>{
    if(empty||i===2)return fields[name].background;
    return {density:i*.1,temperature:285+i-4,fuel:.2,vapor:.04,velocity:[-.5,.1*i,1]}[name];
  });
  for(const factor of [2,3,4]){
    const value=test('atmosphere.upRes',document,{factor},{seed:-45,time:1.25});
    assert(value);
  }
  test('atmosphere.upRes',document,{strength:0},{seed:0});
  test('atmosphere.upRes',document,{maxCells:1});
  test('atmosphere.upRes',document,{}, {time:-1});
}
for(const raw of [undefined,{},null,{bad:true},{metersPerWorld:1e-5,speedOfSound:2e4},{speedOfSound:-1},{metersPerWorld:Infinity}])
  test('audioPropagation.medium',raw);
for(const raw of [undefined,false,{},true,{maxDelay:31},{dopplerScale:NaN},{delayScale:0,maxShiftCents:0}])
  test('audioPropagation.settings',raw);
const configs=[{}, {maxShiftCents:2400,delayScale:2,dopplerScale:1.1,maxDelay:2}].map(raw=>test('audioPropagation.settings',raw));
const engines=pair('audioPropagation.compile');
for(const config of configs)for(const receiving of [true,false])for(const route of [undefined,{seconds:0},
  {first:[1,2,3],last:[-2,0,3],seconds:3}])for(const speed of [1,343]){
  for(const velocity of [[0,0,0],[-1,2,3],[1e4,0,0]]){
    const rows=engines.map(fn=>fn(speed,config,[0,1,0],[4,0,-2],{sourceVelocity:velocity,
      listenerVelocity:[1,-1,0],emissionLag:.25,route,receiving}));
    const [{delayAt:before,...a},{delayAt:after,...b}]=rows;
    near(a.cents,b.cents,'cents '+JSON.stringify({speed,velocity,receiving,route,config}));
    near(a,b,'Doppler');
    for(const t of [-1,0,1,100])near(before(t),after(t),'delayAt');
  }
}
for(const config of configs){
  const sessions=pair('audioPropagation.session').map(fn=>fn(343));
  const reading=engines[0](343,config,[0,0,0],[10,1,0]);
  for(const t of [0,.1,.1,.5,2,-1,0]){
    const observations=sessions.map(s=>{
      s.observe(t);
      const v=s.velocity('source',[t,2*t,3*t]);
      assert.equal(s.velocity('source',[0,0,0]),v);
      assert.equal(s.velocity('source',[1,0,0],v),v);
      return [v,s.clock('note',.3,1,1+t,reading,config)];
    });
    near(...observations,'session');
  }
}
const waterParams={width:8,height:4,dx:.5,dz:.25,maxDepth:4,origin:[0,0],system:'pond',rain:0,drain:0,friction:.01,
  index:(x,z)=>x<0?-1:Math.floor(x)+8*Math.floor(z),sensors:{edge:[0,0],far:[7,3]}};
test('aggregateWater',{model:'blocks',factor:3},waterParams);
for(const factor of [2,4]){
  const [a,b]=pair('aggregateWater').map(fn=>fn({model:'blocks',factor},waterParams));
  near(a.describe(),b.describe());
  near(a.quantities,b.quantities);
  for(const depth of [0,.00000001,.4,4]){
    const state={fluid:{time:0,startVolume:4*depth,added:0,drained:0,moved:0,
      bed:Array.from({length:32},(_,i)=>i<4?0:number(5)),depth:Array(32).fill(depth),
      mx:Array(32).fill(-depth*.2),mz:Array(32).fill(depth*.3)}};
    const left=a.reduce(state),right=b.reduce(state);
    near(left,right,'reduction');
    near(a.measure(state,false),b.measure(state,false));
    near(a.measure(left,true),b.measure(right,true));
    near(a.expand(left),b.expand(right),'expansion');
    near(a.output(left),b.output(right),'sensors');
    for(const key of Object.keys(a.fields))for(const point of [null,[0,0,0],[7,0,3],[-1,0,2]]){
      const options={target:{point},args:{explain:true}};
      near(a.fields[key]({...options,state:left}),b.fields[key]({...options,state:right}),key);
    }
    if(depth===.4){
      a.validate(left);b.validate(right);
      near(a.step(left,{dt:.01}),b.step(right,{dt:.01}),'water step');
    }
  }
}
const logisticsLayout={
  resources:[{key:'grain',units:'kg',type:'integer'},{key:'oil',units:'l',type:'number'}],
  accounts:[{key:'mill',resource:0,initial:12},{key:'baker',resource:0,initial:1},{key:'silo',resource:1,initial:2}],
  processes:[{key:'bread',inputs:[{account:1,amount:2}],outputs:[],duration:2}],processOrder:[0],maxBatches:2,
  routes:[{key:'road',from:0,to:1,checkRoute:true,amount:2,rate:null,slots:3,travel:1}],routeOrder:[0]
};
const logisticsParams={layout:logisticsLayout,accounts:{mill:{read:s=>s.stocks[0],write:(s,n)=>({...s,stocks:[n,...s.stocks.slice(1)]})}},
  validateDetail:s=>assert.equal(s.process.length,1),stocks:ctx=>ctx.state.stocks,stockBodies:(state,q)=>[state.stocks,q]};
test('aggregateLogistics',{model:'unknown'},logisticsParams);
const ledgers=pair('aggregateLogistics').map(fn=>fn({model:'ledger'},logisticsParams));
for(const reason of [null,'route-closed']){
  const state={stocks:[4,3,1],jobs:[2],shipments:[[{amount:4,at:2}]],process:[{status:'blocked',batches:1,blocked:[]}],
    links:[{status:'idle',reason,dispatched:1,arrived:2}],complete:[1],credit:[0],
    produced:[0,0],consumed:[0,1],received:[0,0],sent:[0,0]};
  const observations=ledgers.map(api=>{
    const aggregate=api.reduce(state);
    api.validate(aggregate);
    assert.throws(()=>api.validate({...aggregate,closed:[]}),/Invalid aggregate/);
    return [api.quantities,aggregate,api.expand(aggregate),api.measure(state,false),api.measure(aggregate,true),api.output(aggregate),
      api.describe(aggregate),api.fields.ledger({state:aggregate}),api.fields.stocks({state:aggregate}),
      api.fields['stock-bodies']({state:aggregate,query:1}),api.accounts.mill.read(aggregate),api.accounts.mill.write(aggregate,5),
      api.step(aggregate,{time:1,dt:.1,input:{'speed.bread':1,'enable-link.road':!!reason}})];
  });
  near(...observations,'logistics');
}
const asset={format:'ink-studio/boundary-set',version:1,id:'tank',revision:1,rules:{
  pressure:{kind:'fixed-value',signal:3},flux:{kind:'flux',basis:'total',signal:-2},
  source:{kind:'disturbance',signal:{kind:'pulse',at:0,duration:1,amplitude:2}},
  end:{kind:'sealed'},stop:{kind:'impedance',value:0},absorb:{kind:'absorbing'},
  wall:{kind:'moving-wall',motion:{keys:[{time:0,value:.1},{time:1,value:.5}]},geometry:{
    seat:{points:[[0,0,0],[1,0,0],[0,0,1]],triangles:[[0,1,2]],normal:[0,2,0]},
    moving:[[0,1,0],[1,1,0],[0,1,1]],referenceVolume:3}}
}};
test('boundaryConditions.bound',{asset,revision:2},[]);
test('boundaryConditions.prepare',{...asset,rules:{}});
test('boundaryConditions.prepare',{...asset,rules:{broken:{kind:'impedance',value:-1}}});
for(const method of ['prepare','bound']){
  const programs=pair('boundaryConditions.'+method).map(fn=>method==='prepare'?fn(asset):fn({asset,revision:1,tag:'x'},['tag']));
  const outputs=programs.map(program=>{
    const layout={cells:[{center:[0,0,0],measure:1},{center:[0,1,0],measure:2}],regions:['top','bottom','side','left'],
      faces:[{region:'top',area:2},{region:'top',area:1},{region:'left',area:1}]};
    const grid=program.grid({boundaries:{top:'flux',bottom:'pressure',side:'end',left:'wall'},
      disturbances:{a:{rule:'source',scale:-2},b:{rule:'source',distribution:'density',target:{min:[0,0,0],max:[1,0,1]}}}},layout);
    const wave=program.waves({ends:{a:'end',b:'stop',c:'absorb'},drives:{p:{node:'n',rule:'pressure'},f:{port:'p',rule:'flux'},
      w:{node:'wall',rule:'wall'}}});
    assert.throws(()=>program.level('end'),/no drive/);
    assert.throws(()=>program.level('missing'),/Unknown boundary/);
    assert.throws(()=>program.wall('source'),/not a moving wall/);
    assert.throws(()=>program.wall('wall').rate(0,0),/positive interval/);
    return [program.identity,program.level('flux'),program.sample(),program.sample(.25,.1),program.wall('wall').at(.2),
      grid.boundary(0,0),grid.boundary(.1,.2),grid.source(.1,.2),program.grid({},layout).source(0,0),
      wave.terminations,wave.sources,wave.work,Object.values(wave.defaults).map(fn=>fn(.1,.2))];
  });
  near(...outputs,'boundary '+method);
}
assert.equal(tested.size,methods.size);
console.log('Compared physics paths',tested.size,'partial',partial.size);
report();
