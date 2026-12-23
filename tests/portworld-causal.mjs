import assert from 'node:assert/strict';
export function checkCausal({original,methods,tested,near,compare}){
  const test=(name,...args)=>compare('causality.'+name,...args);
  for(const value of [false,true,undefined,null,{},[],{bad:1},{limit:0},{limit:1.5},{limit:20000,inspection:true},
    {limit:20001},{inspection:0}])test('policy',value);
  for(const key of [null,1,'omitted','c.0.0','c.01.0','c.1.00','c.1.2','c.1.3.4','c.8.0','c.12345678.1234567',
    'c.123456789.1','c.2.12345678','c.1.x','c.1.','c..0'])for(const tick of [0,7,1e8])test('savedReference',key,tick);
  const ports={inputs:{'s/x':{type:'number',default:0},'s/manual':{type:'event',default:[]},'s/y':{type:'number',default:1}},
    outputs:{'s/out':{type:'number',default:0},'s/sum':{type:'number',default:1}}};
  const incoming=new Map([['s/x',{from:'s/out',to:'s/x',delay:2}],['s/y',{from:'s/sum',to:'s/y',sample:'sum',delay:1}]]);
  const systems={s:{}},values={'s/out':1,'s/sum':1},world={id:'w',entities:{alias:{ports:{pin:'s/out'}}}};
  const path='KIT.world.causality.begin';
  tested.add(path);
  function run(begin,initial,policy){
    const draft=begin(initial,1,ports,incoming,policy);
    const cmd=draft.command('s',{id:'one',action:'go',args:{v:2}});
    draft.action('s',cmd);
    draft.manual('s/manual',cmd,true);
    const observed=[draft.held('s/manual'),draft.held('s/x',incoming.get('s/x')),draft.delayedRefs('s/y')];
    const scope=draft.scope('s',{x:0},{x:{parents:observed[1],source:'s/out',delay:2,latencyTicks:2}},
      {probe:(field,at,args)=>({field,at,args})},{substep:1,queryTime:.1});
    assert(Object.isFrozen(scope.api));
    observed.push(scope.api.previous('out'),scope.api.input('x'),scope.api.input('x'),scope.emitParents());
    const reading=scope.api.read('heat',[1,2,3],{n:3});
    const choice=scope.api.record('decision',{entity:'a'},{inputs:['x'],outputs:['out'],causes:[reading.cause]});
    draft.output('s','out',1,scope,1);
    draft.output('s','sum',2,scope,1);
    draft.publish('s/sum',2);
    observed.push(draft.publication('s/out'),draft.held('s/x',{from:'s/out'},true));
    draft.completePhase();
    draft.ran('s');
    const ref=draft.event({id:'1.1',system:'s',kind:'impact'},[choice,cmd,choice],{substep:1},'event');
    observed.push(draft.eventReference('1.1'));
    draft.collect('s/x',[ref,ref,cmd]);
    observed.push(draft.consume('s/x',true),draft.consume('s/x'),draft.consume('s/x'));
    if(policy.inspection)draft.balance({balance:1},{name:'s/bank',resource:'oil',units:'kg',balance:2},ref,1);
    return {observed,reading,final:draft.finish()};
  }
  for(const policy of [{limit:2},{limit:100,inspection:true}]){
    const initial=test('initial',ports,incoming,values,policy);
    test('validate',initial,0,ports,incoming,systems,policy);
    const expected=run(original.KIT.world.causality.begin,initial,policy),actual=run(methods.get(path),initial,policy);
    near(expected,actual,'causal tick');
    const state=actual.final;
    test('validate',state,1,ports,incoming,systems,policy);
    for(const patch of [{dropped:-1},{nodes:[{...state.nodes[0],parents:['c.2.0']}]},{outputs:{}},{delays:{}}])
      test('validate',{...state,...patch},1,ports,incoming,systems,policy);
    for(const args of [{id:'c.1.0'},{kind:'decision'},{event:'1.1'},{beatId:'ink:beat:w/main/1.1'},
      {beatId:'ink:public-beat:w/main/1.1'},{port:'alias/pin'},{port:'s/x',direction:'input'},
      {kind:'impact',maxDepth:0},{kind:'impact',limit:1},{kind:'bad'},{id:'x',event:'y'},{}])
      test('trace',state,world,1,args);
    test('trace',state,world,1,{kind:'decision'},'a');
    for(const roots of [[],['omitted','gone','gone'],[state.nodes.at(-1).id,state.nodes.at(-1).id]]){
      for(const [depth,limit] of [[0,1],[2,1],[10,50]])test('walk',state,roots,depth,limit,{world:'w'});
    }
    const draft=methods.get(path)(initial,1,ports,incoming,policy);
    assert.throws(()=>draft.event({system:'s',kind:'bad'},['c.1.2']),/forward causal/);
  }
  const cycle={nodes:[{id:'x',parents:['y','y','z']},{id:'y',parents:['x','z','omitted']}],dropped:3};
  test('walk',cycle,['x','x'],3,8);
  test('walk',cycle,['x'],0,1);
  const many=Array.from({length:68},(_,i)=>'c.0.'+i);
  const compareFan=begin=>{
    const draft=begin({nodes:[],dropped:0},1,{inputs:{},outputs:{}},new Map(),{limit:5});
    draft.collect('x',['omitted',...many]);
    return draft.consume('x');
  };
  near(compareFan(original.KIT.world.causality.begin),compareFan(methods.get(path)));
}
