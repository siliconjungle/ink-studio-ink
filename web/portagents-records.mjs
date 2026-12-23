export function records(I,load){
  const check=(ok,message)=>{if(!ok)throw Error(message);};
  const record=x=>x!==null&&typeof x==='object'&&!Array.isArray(x);
  const own=(x,k)=>x!=null&&Object.hasOwn(x,k);
  const id=x=>typeof x==='string'&&I.id(x);
  const num=x=>typeof x==='number'?x:NaN;
  const units=text=>Array.from({length:text.length},(_,i)=>text.charCodeAt(i));
  const freeze=value=>load('KIT.procedural.data.freeze')(load('KIT.world.data.copy')(value));
  const validRecord=x=>record(x)&&[Object.prototype,null].includes(Object.getPrototypeOf(x));
  // tagFrame exposes its WeakMap as the return value of set. Keep the same
  // registry as frames published by Studio's built-in world source.
  let origins;
  function port(scalar){
    const fields=scalar?['query','range','missing','fallback']:['query','missing','fallback'];
    return function instantiate(){
      let settings,spec,held,prior;
      const run=({source,options},{time,take,sequence})=>{
        if(settings!==options){
          const {query,range=[0,1],missing='fallback',fallback=scalar?0:{}}=options;
          check(record(options)&&Object.keys(options).every(k=>fields.includes(k))&&id(query)&&
            typeof missing==='string'&&I.policy(missing)&&(scalar?I.fraction(num(fallback)):validRecord(fallback))&&
            (!scalar||Array.isArray(range)&&range.length===2&&I.range(num(range[0]),num(range[1]))),
          'Invalid '+(scalar?'bounded scalar':'world record')+' port settings');
          spec={query,range,missing,fallback:freeze(fallback)};
          settings=options;
          held=prior=undefined;
        }
        origins??=load('KIT.world.graphPorts.tagFrame')({},null);
        const identity=source&&(origins.get(source)??JSON.stringify([source.world,source.branch,source.seed]));
        if(prior&&!I.retain({sequence:sequence===prior.sequence,cut:!!take?.cut,time:num(time),previousTime:num(prior.time),
          source:!!source,changed:prior.identity!==undefined&&identity!==prior.identity,
          tick:num(source?.tick),previousTick:num(prior.tick)}))held=undefined;
        prior={sequence,time,identity:identity??prior?.identity,tick:source?.tick??prior?.tick};
        const sample=own(source?.samples,spec.query)?source.samples[spec.query]:undefined;
        const raw=sample?.value,ok=sample?.status==='ok';
        const report={query:spec.query,tick:source?.tick??null};
        const {status,value:normalized,clamped}=I.publish(scalar,ok,scalar?Number.isFinite(raw):ok&&validRecord(raw),
          scalar?num(raw):0,spec.range[0],spec.range[1],spec.missing,!!held);
        if(status==='live'){
          const value=scalar?normalized:freeze(raw);
          held={value,tick:source.tick};
          return {value,report:{...report,status,...(scalar&&{raw,range:spec.range,clamped})}};
        }
        const reason=I.reason(!!source,!!sample,ok)||(sample.reason??sample.status);
        if(status==='error')throw Error('World graph query '+spec.query+': '+reason);
        if(status==='held')return {value:held.value,report:{...report,status,reason,fromTick:held.tick}};
        return {value:spec.fallback,report:{...report,status,reason}};
      };
      run.clear=()=>{settings=spec=held=prior=undefined;};
      return run;
    };
  }

  const cached=new WeakMap();
  function catalog(world){
    const packs=world.assetPacks;
    const action=I.cache(!!packs?.length,cached.has(packs));
    if(!action)return;
    if(action===2)cached.set(packs,load('KIT.authoring.assetPacks.create')({packs}));
    return cached.get(packs);
  }
  function requireAsset(catalog,id){
    const entry=catalog?.getMaterial(id);
    check(entry,'Unknown physical material '+id);
    return entry;
  }
  function profile(entry,wetness=0){
    return load('KIT.authoring.physicalMaterials.profile')(entry,wetness);
  }
  function forBody(catalog,world,body){
    const entity=own(world.entities,body.entity)?world.entities[body.entity]:null;
    const id=body.materialAsset??entity?.materialAsset;
    if(id===undefined)return null;
    const source=I.body(body.materialAsset!=null,entity?.materialAsset!==undefined,id===entity?.materialAsset,
      body.materialWetness!=null,entity?.materialWetness!=null);
    const wetness=source===1?body.materialWetness:source===2?entity.materialWetness:0;
    return profile(requireAsset(catalog,id),wetness);
  }
  function validateEntity(catalog,entity){
    if(entity.materialAsset!==undefined)requireAsset(catalog,entity.materialAsset);
    check(I.material(entity.materialAsset!==undefined,entity.materialWetness!==undefined,num(entity.materialWetness)),
      'Entity material wetness needs a material asset and a fraction from 0 to 1');
  }
  function probe(query,field,point){
    const read=field&&query?.probe(field,point);
    return I.available(typeof read?.status==='string'?read.status:'')?read.value:null;
  }
  function checkSurface(query,field){
    check(I.surface(field!==undefined,field!==undefined&&query.field(field)?.materialProfile===true),
      'Expected a physical surface field '+field);
  }

  const historyKey='history';
  function generate(source,rules) {
    check(Array.isArray(rules)&&rules.length<=256,'Expected a bounded history rule list');
    const history=source.history??{};
    const initial=history.past??[];
    const events=[], identifiers=new Set(initial.map(event=>event.id)), changed=[];
    let world=source;
    for(const rule of rules){
      const {count=1,chance=1,start=-100,interval=1}=rule;
      check(record(rule)&&id(rule.id)&&I.rule(num(count),num(chance),num(start),num(interval))&&
        record(rule.event)&&id(rule.event.kind)&&Array.isArray(rule.edits??[]),'Invalid history generation rule');
      const seed=source.seed===undefined?2166136261:Number(source.seed);
      const keys=Array.from({length:count},(_,i)=>rule.id+'.'+i);
      const draws=I.draws(keys.map(units),seed,start,interval,chance);
      for(const [i,index] of keys.entries()){
        check(!identifiers.has(index),'Duplicate generated event '+index);
        identifiers.add(index);
        if(!draws[i].selected||!load('KIT.world.query.condition')(rule.when,world))continue;
        const bindings={index:i,id:index,tick:draws[i].tick};
        function resolve(value,path){
          if(typeof value==='string')return value.replace(/\{(index|id|tick)\}/g,(_,k)=>String(bindings[k]));
          if(Array.isArray(value))return value.map((v,j)=>resolve(v,path+'/'+j));
          if(!record(value))return value;
          if(own(value,'$choose')){
            check(Object.keys(value).length===1&&Array.isArray(value.$choose)&&value.$choose.length>0,'A history choice needs options');
            const j=I.choice(units(index+path),seed,value.$choose.length);
            return resolve(value.$choose[j],path+'/'+j);
          }
          return Object.fromEntries(Object.entries(value).map(([k,v])=>[k,resolve(v,path+'/'+k)]));
        }
        const event={...resolve(rule.event,'event'),id:index,tick:bindings.tick,system:'world'};
        check(events.length<10000,'Generated history budget exceeded');
        const edits=resolve(rule.edits??[],'edits');
        const applied=load('KIT.world.apply')(world,edits);
        world=applied.world;
        changed.push(...applied.paths);
        events.push(event);
      }
    }
    const sorted=[...initial,...events].sort((a,b)=>I.before(a.tick,b.tick)||a.id.localeCompare(b.id));
    const result=load('KIT.world.apply')(world,[{op:'set',path:[historyKey],value:{...world.history,past:sorted}}]);
    return {world:result.world,paths:[...changed,...result.paths],events};
  }
  function trail(source, name, trace, args = {}) {
    check(typeof name==='string'&&I.trail(name,own(source.entities,name),trace?.status==='ok',num(trace?.points?.length)),
      'A new path needs an ID and a completed trail trace');
    check(I.width(num(args.width??.35)),'An editable path needs positive width');
    return load('KIT.world.apply')(source,[{op:'set',path:['entities',name],value:{
      kind:'path',position:trace.points[0],points:trace.points,
      material:args.material??'earth',width:args.width??.35
    }}]);
  }

  return {port,history:{generate,trail},materials:{catalog,profile,forBody,validateEntity,probe,checkSurface}};
}
