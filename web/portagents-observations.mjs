// Keep runtime sessions, JSON values, seeded streams and query callbacks on
// the host. Ink schedules the samples and computes the sweep dimensions.
export function observations(I,K){
  const W=K.world,R=W.runtime,{copy,endpoint}=W.data;
  const own=(x,k)=>x!=null&&Object.hasOwn(x,k);
  const record=x=>x!==null&&typeof x==='object'&&!Array.isArray(x);
  const id=x=>typeof x==='string'&&I.id(x);
  const check=(ok,message)=>{if(!ok)throw Error(message);};
  const {freeze}=K.procedural.data;
  const format='ink-studio/observation-sweep', maxRuns=2000, maxSamples=100000;
  const tickOK=tick=>Number.isFinite(tick)&&I.tick(tick,R.maxTick);
  const shape=(value,keys)=>record(value)&&Object.keys(value).every(key=>keys.includes(key));

  function selector(path){
    if(typeof path==='string'){
      const parsed=I.pointer(unitsOf(path));
      check(parsed.valid,'Expected a JSON Pointer or path array');
      path=parsed.parts.map(units=>{
        let key='';
        for(let i=0;i<units.length;i+=8192)key+=String.fromCharCode(...units.slice(i,i+8192));
        return key;
      });
    }
    check(Array.isArray(path)&&path.length>0&&path.length<=64&&path.every(key=>typeof key==='string'?
      I.safe(key):Number.isSafeInteger(key)&&key>=0),'Invalid edit path');
    return path;
  }
  function read(value,path){
    for(const key of path){
      if(!own(value,key))return undefined;
      value=value[key];
    }
    return value;
  }

  function schedule(raw) {
    if(Array.isArray(raw)){
      const ticks=raw.length>0&&raw.length<=maxSamples&&Array.from(raw).every(Number.isFinite)&&I.distinct(raw,R.maxTick);
      check(ticks?.length,'Invalid observation ticks');
      return ticks;
    }
    check(shape(raw,['from','to','every']),'Observations need tick lists or a from/to/every schedule');
    const {from,to,every=1}=raw;
    const ticks=[from,to,every].every(Number.isFinite)&&I.schedule(from,to,every,R.maxTick);
    check(ticks?.length,'Invalid observation tick range or sample budget');
    return ticks;
  }

  function measurements({ticks,observations:definitions}) {
    const defaults=ticks===undefined?null:schedule(ticks);
    check(record(definitions)&&Object.keys(definitions).length>0&&
      Object.keys(definitions).length<=128,'An observation plan needs 1–128 named observations');
    const observations=Object.entries(definitions).map(([name,item])=>{
      check(id(name)&&shape(item,['field','at','args','path','ticks','units'])&&typeof item.field==='string'&&
        item.field.length>0&&(item.args===undefined||record(item.args))&&
        (item.units===undefined||typeof item.units==='string'&&item.units.trim().length>0),'Invalid observation '+name);
      const sampleTicks=item.ticks===undefined?defaults:schedule(item.ticks);
      check(sampleTicks,'No tick schedule for observation '+name);
      const {ticks:ignored,...definition}=item;
      return {id:name,...definition,...(item.path!==undefined&&{path:selector(item.path)}),ticks:sampleTicks};
    });
    check(I.sampleBudget(observations.map(row=>row.ticks.length)),'Observation plan exceeds the sample budget');
    const slots=I.slots(observations.map(row=>row.ticks)).map(({tick,index})=>({tick,observation:observations[index]}));
    function reader(query){
      const units=new Map(observations.map(({id,field,path,units})=>{
        const actual=path===undefined?query.field(field)?.units??null:null;
        check(units===undefined||actual===null||actual===units,'Observation '+id+' units do not match '+field);
        return [id,units??actual];
      }));
      return (query,{tick,observation},dt)=>({...sample(query,observation),
        observation:observation.id,tick,time:I.time(tick,dt),units:units.get(observation.id)});
    }
    return {observations,slots,reader};
  }

  const unitsOf=text=>Array.from({length:text.length},(_,i)=>text.charCodeAt(i));
  function canonical(value) {
    return JSON.stringify(value,(_,item)=>{
      if(!record(item))return item;
      const keys=Object.keys(item);
      const order=I.order(keys.map(unitsOf));
      return Object.fromEntries(order.map(i=>[keys[i],item[keys[i]]]));
    });
  }

  function sampleId(caseId,seed,parameters){
    return I.sampleId(unitsOf(canonical(['ink-sweep-sample-v1',caseId,seed,parameters])));
  }

  const operators=['eq','ne','lt','lte','gt','gte'];
  const numeric=n=>typeof n==='number'?n:NaN;

  function constraintsFor(rows, parameters) {
    const names = new Set(parameters.map(row => row.name));
    check(Array.isArray(rows) && rows.length <= 64, 'A sweep accepts up to 64 constraints');
    return rows.map(row => {
      check(shape(row,['left','op','right']) && names.has(row.left) && operators.includes(row.op) &&
        shape(row.right,['parameter','value']) && (own(row.right,'parameter') !== own(row.right,'value')) &&
        (!own(row.right,'parameter') || names.has(row.right.parameter)),
      'Sweep constraints need named parameters, a supported comparison and a parameter or value');
      const { left, op, right } = row;
      return values => {
        const a = values[left], b = own(right,'parameter') ? values[right.parameter] : right.value;
        return I.compare(op,numeric(a),numeric(b),(op==='eq'||op==='ne')&&W.data.equal(a,b));
      };
    });
  }

  function parameterValues(row, random) {
    if (row.values !== undefined) return row.values;
    const { min, max, steps } = row.range;
    check(shape(row.range,['min','max','steps']) && Number.isFinite(min) && Number.isFinite(max) &&
      I.validRange(min,max) &&
      (steps === undefined ? random : Number.isSafeInteger(steps) && steps >= 2 && steps <= maxRuns),
    'Invalid sweep range for ' + row.name);
    if (steps === undefined) return;
    return I.axis(min,max,steps);
  }

  function combinationsFor(parameters, constraints, sampling, capacity) {
    const random = sampling !== undefined;
    const accepts = row => {
      if (!constraints.length) return true;
      const values = Object.fromEntries(row.map(({ name,value }) => [name,value]));
      return constraints.every(test => test(values));
    };
    const axes = parameters.map(parameter => ({ ...parameter, values: parameterValues(parameter,random) }));
    if (!random) {
      const grid=I.grid(axes.map(axis=>axis.values.length),constraints.length?maxRuns:capacity);
      check(grid.length,'Sweep exceeds the run or constraint search budget');
      const result=grid.map(indices=>indices.map((index,i)=>{
        const {values,...axis}=axes[i];
        return {...axis,value:values[index]};
      })).filter(accepts);
      check(result.length && result.length <= capacity, 'Sweep has no eligible runs or exceeds the run budget');
      return result;
    }
    check(shape(sampling,['count','seed']) && parameters.length && Number.isSafeInteger(sampling.seed) &&
      Number.isSafeInteger(sampling.count) && sampling.count > 0 && sampling.count <= capacity,
    'Random sweep needs a safe seed and a sample count within the run budget');
    const rng = K.random.create(sampling.seed);
    const draw = axes.map(axis => {
      const stream = rng.stream('sweep',axis.name);
      return index => {
        const sample = stream.at(index);
        const values = axis.values;
        const choice=I.draw(sample,values?.length??0,axis.range?.min??0,axis.range?.max??0);
        const value=values?values[choice]:choice;
        return { ...axis,value };
      };
    });
    const rows = [], seen = new Set();
    const attempts = I.attempts(sampling.count);
    for (let attempt = 0; attempt < attempts && rows.length < sampling.count; attempt++) {
      const row = draw.map(sample => sample(attempt));
      if (!accepts(row)) continue;
      const key = canonical(row.map(entry => entry.value));
      if (seen.has(key)) continue;
      seen.add(key);
      rows.push(row);
    }
    check(rows.length === sampling.count, 'Random sweep could not fill its distinct sample count inside the search budget');
    return rows;
  }

  function matrix(input,{scene=false,limit=maxRuns}={}) {
    const {seeds,parameters:bindings={},cases=[{id:'base'}],constraints=[],sampling,runBudget=limit}=copy(input);
    check(Number.isSafeInteger(limit)&&limit>0&&limit<=maxRuns&&Number.isSafeInteger(runBudget)&&runBudget>0&&runBudget<=limit,
      'Invalid sweep run budget');
    check(seeds===undefined||Array.isArray(seeds)&&seeds.length>0&&seeds.length<=maxRuns&&
      seeds.every(Number.isSafeInteger)&&new Set(seeds).size===seeds.length,'Sweep seeds need distinct safe integers');

    check(record(bindings)&&Object.keys(bindings).length<=16,'Invalid sweep parameter bindings');
    const parameters=Object.entries(bindings).map(([name,item])=>{
      const binding=scene?shape(item,['path','values','range']):
        shape(item,['path','port','tick','values','range'])&&(item.path===undefined)!==(item.port===undefined)&&
        (item.tick===undefined||item.port!==undefined&&tickOK(item.tick)&&item.tick>0);
      check(id(name)&&binding&&(own(item,'values')!==own(item,'range'))&&
        (own(item,'values') ? Array.isArray(item.values)&&item.values.length>0&&item.values.length<=maxRuns : record(item.range)),
        'Invalid sweep parameter '+name);
      if(item.port!==undefined)endpoint(item.port);
      const path=item.path===undefined&&scene?[name]:item.path;
      return {name,...item,...(path!==undefined&&{path:selector(path).map(String)})};
    });
    check(new Set(parameters.map(item=>item.port??JSON.stringify(item.path))).size===parameters.length,
      'Sweep parameters need distinct paths or ports');
    const caseShape=scene?['id','controls']:['id','edits','actions'];
    check(Array.isArray(cases)&&cases.length>0&&cases.length<=maxRuns&&cases.every(row=>
      shape(row,caseShape)&&id(row.id)&&(scene?record(row.controls??{}):
        Array.isArray(row.edits??[])&&Array.isArray(row.actions??[])))&&
      new Set(cases.map(row=>row.id)).size===cases.length,'Sweep cases need distinct IDs and valid case settings');
    const repeats=seeds?.length??1;
    const combinations=combinationsFor(parameters,constraintsFor(constraints,parameters),sampling,I.capacity(runBudget,cases.length,repeats));
    const runCount=I.runCount(combinations.length,cases.length,repeats);
    const groups=cases.flatMap(row=>combinations.map((entries,index)=>({
      id:parameters.length?row.id+':'+(index+1):row.id, case:row.id,
      parameters:Object.fromEntries(entries.map(({name,value})=>[name,value])),
      edits:[...(row.edits??[]),...entries.filter(entry=>entry.path).map(({path,value})=>({op:'set',path,value}))],
      actions:row.actions??[], ports:entries.filter(entry=>entry.port!==undefined),
      ...(scene&&{controls:row.controls??{}})
    })));
    return {seeds,groups,runCount};
  }

  function prepare(input,{visual=false,limit=maxRuns}={}) {
    check(shape(input,['ticks','observations','seeds','parameters','cases','actions','constraints','sampling','runBudget']),'Invalid observation sweep plan');
    const spec=copy(input), {actions=[]}=spec;
    const {observations,slots,reader}=visual&&spec.observations===undefined
      ? {observations:[],slots:[],reader:null}:measurements(spec);
    check(Array.isArray(actions),'Sweep actions need a command list');
    const {seeds,groups,runCount}=matrix(spec,{limit});
    check(I.within(slots.length,runCount,0),'Observation sweep exceeds the sample budget');
    const definitions=freeze(observations);
    return Object.freeze({observations:definitions,runCount,run(source,options){
      return execute(source,{seeds,actions,slots,groups,observations:definitions,reader},options);
    }});
  }

  function sample(query,observation) {
    const {field,at,args,path}=observation, result=query.probe(field,at,args);
    if(result.status!=='ok')return result;
    const value=path===undefined?result.value:read(result.value,path);
    return value===undefined?{status:'missing',reason:'Observation value is unavailable'}:{...result,value};
  }

  function summarize(slots,runs) {
    return slots.map(({tick,observation},index)=>{
      const readings=runs.map(run=>run.samples[index]), available=readings.filter(row=>row.status==='ok');
      const units=new Set(available.map(row=>row.units));
      const numbers=available.filter(row=>Number.isFinite(row.value)).map(row=>row.value);
      const numeric=units.size<=1&&numbers.length?I.summary(numbers):null;
      return {observation:observation.id,tick,time:readings[0].time,count:readings.length,available:available.length,
        units:units.size===1?[...units][0]:null,...(units.size>1&&{mixedUnits:true}),numeric};
    });
  }

  function execute(source,plan,{runtime={},actions=[],capture}={}) {
    check(record(runtime)&&Array.isArray(actions)&&
      (capture===undefined||typeof capture?.frame==='function'),'Invalid observation runtime, actions or frames');
    const captureTicks=new Set(capture===undefined?[]:schedule(capture.ticks));
    const slots=new Map();
    for(const slot of plan.slots){
      if(!slots.has(slot.tick))slots.set(slot.tick,[]);
      slots.get(slot.tick).push(slot);
    }
    const ticks=I.distinct([...slots.keys(),...captureTicks],R.maxTick);
    check(ticks.length,'A sweep needs observations or captured frames');
    check(I.within(plan.slots.length,I.runCount(plan.groups.length,1,plan.seeds?.length??1),captureTicks.size),
      'Sweep exceeds the combined observation and capture budget');
    const checkpoint=source?.format===R.runFormat?source.end:source?.format===R.checkpointFormat?source:undefined;
    check(source?.format!==R.runFormat||source.version===1&&checkpoint?.format===R.checkpointFormat,
      'Invalid recording endpoint for observation sweep');
    const world=checkpoint?.world??W.manifest(source), fromTick=checkpoint?.tick??0;
    check(ticks[0]>=fromTick,'Observation tick precedes the starting checkpoint');
    if(checkpoint)check(plan.groups.every(row=>!row.edits.length)&&
      (plan.seeds===undefined||plan.seeds.length===1&&plan.seeds[0]===world.seed),
    'Checkpoint observations can vary scheduled inputs and actions only');
    const runs=[], groups=[];
    for(const group of plan.groups){
      const authored=group.edits.length?W.manifest(W.apply(world,group.edits).world):world;
      const groupRuns=[];
      for(const seed of plan.seeds??[authored.seed]){
        const id=group.id+'@'+seed, stableId=sampleId(group.case,seed,group.parameters);
        try {
          const run=R.create(seed===authored.seed?authored:{...authored,seed},{...runtime,checkpoint});
          run.schedule([...actions,...plan.actions,...group.actions,...group.ports.map(({port,value,tick})=>
            ({tick:tick??fromTick+1,action:'world/input',args:{port,value}}))]);
          const measurements=[], {dt}=run.view().world;
          let currentTick=fromTick, query=run.query();
          const readObservation=plan.reader?.(query);
          for(const tick of ticks){
            if(currentTick!==tick){
              run.advance(tick);
              query=run.query();
              currentTick=tick;
            }
            for(const slot of slots.get(tick)??[])measurements.push(readObservation(query,slot,dt));
            if(captureTicks.has(tick))capture.frame(run.view(),query,{
              id,sampleId:stableId,case:group.case,parameters:copy(group.parameters),seed,tick,dt
            });
          }
          const result={id,sampleId:stableId,group:group.id,seed,fromTick,toTick:currentTick,dt,samples:measurements};
          runs.push(result);
          groupRuns.push(result);
        }catch(error){throw Error('Sweep run '+id+': '+error.message,{cause:error});}
      }
      groups.push({id:group.id,case:group.case,parameters:group.parameters,runs:groupRuns.map(row=>row.id),
        summary:summarize(plan.slots,groupRuns)});
    }
    return freeze({format,version:1,world:world.id,observations:plan.observations,runs,groups});
  }

  function condition(rule,value){
    if(rule===undefined)return true;
    check(record(rule),'Expected a condition');
    if(own(rule,'all')||own(rule,'any')){
      const list=rule.all??rule.any;
      check(Array.isArray(list)&&list.length<=128,'Invalid logical condition');
      return I.logical(own(rule,'all'),list.map(item=>condition(item,value)));
    }
    if(own(rule,'not'))return !condition(rule.not,value);
    check(shape(rule,['path','op','value']),'Unknown condition property');
    const actual=rule.path===undefined?value:read(value,selector(rule.path));
    const expected=rule.value,op=rule.op??'eq';
    if(op==='exists')return actual!==undefined;
    if(op==='in')return Array.isArray(expected)&&expected.some(item=>W.data.equal(actual,item));
    check(operators.includes(op),'Unknown condition operator '+rule.op);
    return I.compare(op,numeric(actual),numeric(expected),(op==='eq'||op==='ne')&&W.data.equal(actual,expected));
  }
  function queries(value){
    check(value===undefined||record(value)&&Object.keys(value).length<=128,'Invalid world graph port sampling options');
    return Object.entries(value??{}).map(([name,spec])=>{
      check(shape(spec,['field','at','args','select','when'])&&I.queryValid(name,
        typeof spec.field==='string'?spec.field.length:0,spec.args!==undefined,record(spec.args)),
        'Invalid world graph query '+name);
      const {field,at,args,select,when}=spec;
      condition(when,undefined);
      return [name,{field,at,args,when,path:select===undefined?undefined:selector(select)}];
    });
  }
  function sampleQuery(query,{field,at,args,path,when}){
    const row=query.probe(field,at,args);
    if(row.status!=='ok')return row;
    const allowed=condition(when,row.value);
    const value=allowed&&path!==undefined?read(row.value,path):row.value;
    const reason=I.availability(allowed,path!==undefined,value!==undefined);
    if(reason)return {status:'missing',reason};
    return path===undefined?row:{...row,value};
  }
  function frameOf(view,query,queries,{events=[],eventFrom=I.eventFrom(view.tick)}={}){
    const samples=Object.fromEntries(queries.map(([name,probe])=>[name,sampleQuery(query,probe)]));
    const lineage=view.eventStream?.lineage??[];
    const branch=lineage[I.branch(view.tick,lineage.map(row=>row.fromTick))-1]?.branch??'main';
    const {id:world,seed,dt,takeClock}=view.world;
    return freeze({format:'ink-studio/world-graph-frame',version:1,world,branch,seed,dt,tick:view.tick,eventFrom,events,samples,
      ...(takeClock?.simulationRate!==undefined&&{simulationRate:takeClock.simulationRate})});
  }
  return {observations:{prepare,measurements,matrix,schedule,sampleId,run:(source,spec,options)=>prepare(spec).run(source,options)},
    graphPorts:{queries,frameOf}};
}
