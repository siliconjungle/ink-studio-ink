import assert from 'node:assert/strict';

export function checkStorage({original,methods,tested,near,compare}){
  for(const path of ['/one/two','/a~1b/~0/~01','/é/🐟','/a~','/x~2','//','/constructor','a/b',
    ['a',0],['b',-1],[],Array(65).fill('x'),null])compare('data.selector',path);
  const source={entities:{x:{ports:{out:'sub/signal',empty:null}}}};
  for(const value of ['x/out','x/empty','system/in','broken','a/b/c','__proto__/x','x/',null]){
    compare('data.endpoint',value);
    compare('data.portOf',source,value);
  }
  for(const value of [undefined,null,false,NaN,[1,{x:Infinity}],{a:[1,2,{b:'ok'}]},new Date(0),
    Object.create(null),{a:{constructor:true}},[1,,2]]){
    compare('data.copy',value);
    for(const other of [null,{},[],value,{a:[1,2,{b:'ok'}]}])compare('data.equal',value,other);
  }
  for(const book of [null,{active:{}},{paused:[1]},{paused:[],queue:[1]},{paused:[],queue:[]}])compare('agentOrders.runnable',book);
  const base=original.KIT.world.agentStorage;
  const fn=name=>{
    const path='KIT.world.agentStorage.'+name;
    tested.add(path);
    return methods.get(path);
  };
  const test=(name,...args)=>compare('agentStorage.'+name,...args);
  function row(i){
    return {id:'a'+(200-i),position:[i,2,3],velocity:[i%2,0,0],mode:i%3?'rest':'walk',goal:[i,2,3],
      task:i%2?'haul':null,extra:{n:i}};
  }
  const empty=base.empty;
  assert.equal(fn('edit')(empty).finish(),empty);
  test('count',empty);
  test('order',empty);
  test('find',empty,'missing');
  let before=base.edit(empty),after=fn('edit')(empty);
  for(let i=0;i<130;i++)near(before.add(row(i)),after.add(row(i)));
  let roster=after.finish();
  near(before.finish(),roster,'packed');
  assert.equal(test('count',roster),130);
  const order=test('order',roster);
  assert.equal(order,fn('order')(roster));
  for(const name of ['a200','a72','a71',null,'absent']){
    const slot=test('find',roster,name);
    test('select',roster,name);
    if(slot){test('read',roster,slot);test('atRest',roster,slot)}
  }
  test('atRest',roster,{p:0,i:2});
  const projection=test('rows',roster);
  assert.equal(fn('rows')(roster),projection);
  const state={roster,groups:[{id:'x',velocity:[1,2,3]}]};
  const view=test('view',state);
  assert.equal(view.agents,projection);
  assert(Object.isFrozen(view));
  assert.equal(test('view',null),null);
  assert.equal(test('get',state),roster);
  const old={agents:{b:row(3),a:row(4)}};
  const migrated=test('get',old);
  assert.equal(fn('get')(old),migrated);
  test('get',{agents:{}});
  test('legacyState',state,old);
  assert.equal(test('legacyState',state,state),state);
  test('legacyState',{format:'ink-studio/aggregate-state',data:state},{format:'ink-studio/aggregate-state',data:old});
  const slot={p:0,i:5},agent=base.read(roster,slot);
  before=base.edit(roster);after=fn('edit')(roster);
  for(const draft of [before,after])draft.update(slot,agent,{...agent,position:[1,1,1]});
  const changed=after.finish();
  near(before.finish(),changed);
  assert.equal(fn('order')(changed),order);
  assert.equal(changed.pages[1],roster.pages[1]);
  assert.equal(changed.pages[0].details,roster.pages[0].details);
  assert.notEqual(changed.pages[0].positions,roster.pages[0].positions);
  before=base.edit(changed);after=fn('edit')(changed);
  for(const draft of [before,after]){
    draft.remove(slot);
    draft.remove({p:1,i:0});
    draft.add({...row(132),generation:501,task:'new'});
  }
  roster=after.finish();
  near(before.finish(),roster);
  const callbacks=[[],[]];
  const names=base.validate(roster,150,(...args)=>callbacks[0].push(args));
  const actual=fn('validate')(roster,150,(...args)=>callbacks[1].push(args));
  near([...names],[...actual]);
  near(callbacks[0],callbacks[1]);
  for(const patch of [{serial:-1},{taskNames:['a','a']},{pages:[{}]},{pages:[{...roster.pages[0],positions:[]}]},
    {pages:[{...roster.pages[0],tasks:Array(128).fill(-1)}]}])
    test('validate',{...roster,...patch},150,()=>{});
  test('validate',roster,128,()=>{});
  test('validate',roster,129,()=>{});
  for(const patch of [{ids:Array(128).fill('duplicate')},{generations:Array(128).fill(1)},
    {details:Array(128).fill({task:1})},{velocities:Array(384).fill(Infinity)}]){
    test('validate',{...roster,pages:[{...roster.pages[0],...patch}]},128,()=>{});
  }
  const untouched=fn('edit')(roster);
  const existing=base.read(roster,{p:0,i:0});
  untouched.update({p:0,i:0},existing,{...existing,extra:{...existing.extra}});
  assert.equal(untouched.finish(),roster);
  assert.throws(()=>fn('edit')({...empty,serial:Number.MAX_SAFE_INTEGER}).add(row(1)),/generation limit/);
}
