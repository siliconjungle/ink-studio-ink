import {numberValue} from './numeric-values.mjs';

export function flow(I,W){
  const point=p=>Array.isArray(p)&&p.length===3&&p.every(n=>Number.isFinite(n)&&I.coordinate(n));
  function zeros(rows){
    const values=I.zeros(rows.length);
    return rows.map((_,i)=>values[i]);
  }
  const accounts=layout=>layout.accounts.map(({max,type,resource,initial})=>({
    limit:max===null?Infinity:max,integral:type==='integer',resource:resource??0,initial:initial??0
  }));
  const recipe=({inputs,outputs,duration})=>({inputs,outputs,duration});
  const route=({from,to,exact,travel,slots,rate,amount})=>({
    src:from,dst:to,exact:!!exact,travel,slots,rate:rate??-1,amount:amount??0
  });
  const blockers=rows=>rows.map(({account,amount,available,reason})=>({
    account,amount,available:numberValue(available)===Infinity?null:numberValue(available),reason
  }));
  const books=(state,i)=>({produced:state.produced,consumed:state.consumed,complete:state.complete[i]});
  function quoteWork(layout,state,i){
    const {inputs,outputs}=layout.processes[i];
    return blockers(I.quote(accounts(layout),state.stocks,inputs,outputs,state.jobs[i]!==null));
  }
  function refund(rows,stocks,jobs,inputs,i){
    const result=I.refund(rows,stocks,inputs,jobs[i]!==null);
    if(result.clear)jobs[i]=null;
    return {stocks:result.stocks,site:{workers:[],labor:result.labor,reason:result.reason},
      process:{status:result.status,blocked:blockers(result.blocked),batches:result.batches}};
  }
  function retireWork(layout,state,i,tick){
    const {key,inputs}=layout.processes[i],jobs=state.jobs.slice(),process=state.process.slice();
    const result=refund(accounts(layout),state.stocks,jobs,inputs,i);
    process[i]=result.process;
    return {...state,stocks:result.stocks,jobs,process,retiredWorksites:{...state.retiredWorksites,[key]:tick},
      workSites:{...state.workSites,[key]:result.site}};
  }
  function ledger(layout,state){
    const jobs=layout.processes.map(({inputs},i)=>state.jobs[i]===null?[]:inputs);
    const shipments=layout.routes.map(({from},i)=>state.shipments[i].map(({amount})=>({account:from,amount})));
    const rows=I.ledger(layout.resources.length,accounts(layout),state.stocks,jobs,shipments,
      state.produced,state.consumed,state.received,state.sent);
    return Object.fromEntries(layout.resources.map(({key,units},i)=>[key,{units,...rows[i]}]));
  }

  function work(layout,state,i,{workers,arrived,dt,enabled,speed},effect){
    const row=layout.processes[i],{key,work}=row,previous=state.workSites[key];
    if(state.retiredWorksites?.[key])return {state,finished:false,reason:'site-retired',demandChanged:false};
    const rows=accounts(layout),spec=recipe(row);
    const result=I.work(rows,spec,state.stocks,state.jobs[i]??-1,{
      rates:workers.map(worker=>worker.rate),minimum:work.minWorkers,arrived:!!arrived,dt,
      speed:Number(speed),enabled:!!enabled,completed:state.complete[i],goal:work.batches
    });
    // Effect callbacks see the original state. Only publish the draft when
    // the host accepts it. A denied effect keeps the reserved materials.
    const reason=result.effect?effect():result.reason||null,finished=result.effect&&!reason;
    const job=finished||result.job<0?null:result.job;
    const stocks=finished?result.draft:state.jobs[i]===null&&job!==null?result.stocks:state.stocks;
    const summary={workers,labor:result.labor,reason};
    const process={status:finished?'completed':result.status,blocked:blockers(result.blocked),batches:Number(finished)};
    const response={state,finished,reason,demandChanged:reason!==previous.reason};
    if(!finished&&job===state.jobs[i]&&stocks===state.stocks&&W.data.equal(summary,previous)&&
      W.data.equal(process,state.process[i]))return response;
    const jobs=state.jobs.slice(),processes=state.process.slice();
    jobs[i]=job;processes[i]=process;
    const next={...state,stocks,jobs,process:processes,workSites:{...state.workSites,[key]:summary}};
    if(finished){
      const settled=I.finish(rows,books(state,i),spec),complete=state.complete.slice();
      complete[i]=settled.complete;
      Object.assign(next,{complete,produced:settled.produced,consumed:settled.consumed});
    }
    return {...response,state:next};
  }

  function advance(layout,state,ctx,routeCheck){
    const {routes,processes,routeOrder,processOrder,maxBatches}=layout,rows=accounts(layout);
    const {time,dt,input}=ctx,process=[],links=[],jobs=state.jobs.slice(),complete=state.complete.slice();
    const shipments=state.shipments.map(queue=>queue.slice()),credit=state.credit.slice();
    let stocks=state.stocks.slice(),produced=state.produced.slice(),consumed=state.consumed.slice();
    for(const i of routeOrder){
      const queue=shipments[i],result=I.deliver(rows,stocks,route(routes[i]),queue.map(({at,amount})=>({at,amount})),time);
      stocks=result.stocks;
      queue.splice(0,result.count);
      if(result.remainder)queue[0]={...queue[0],amount:result.remainder};
      links[i]={dispatched:0,arrived:result.arrived,status:result.status,reason:result.reason||null};
    }
    for(const i of processOrder){
      const row=processes[i],{key}=row;
      if(row.work){
        if(state.retiredWorksites?.[key]&&jobs[i]!==null){
          const disabled=refund(rows,stocks,jobs,row.inputs,i);
          stocks=disabled.stocks;process[i]=disabled.process;
        }else process[i]=state.process[i];
        continue;
      }
      const result=I.process(rows,recipe(row),stocks,{consumed,produced,complete:complete[i]},jobs[i]??-1,
        dt,Number(input['speed.'+key]),!!input['enable-process.'+key],maxBatches);
      stocks=result.stocks;produced=result.books.produced;consumed=result.books.consumed;
      complete[i]=result.books.complete;jobs[i]=result.job<0?null:result.job;
      process[i]={status:result.status,blocked:blockers(result.blocked),batches:result.batches};
    }
    for(const i of routeOrder){
      const row=routes[i],spec=route(row),queue=shipments[i],report=links[i];
      const plan=I.plan(spec,rows[row.from].integral,credit[i],dt,!!input['enable-link.'+row.key],
        queue.length,report.status,report.reason??'');
      credit[i]=plan.credit;
      if(!plan.check){
        report.status=plan.status;report.reason=plan.reason||null;
        continue;
      }
      const obstruction=routeCheck(row);
      const result=I.dispatch(rows,stocks,spec,plan,report.arrived,time,!!obstruction);
      stocks=result.stocks;
      Object.assign(report,{dispatched:result.dispatched,arrived:result.arrived,status:result.status,reason:result.reason||null});
      if(obstruction)report.obstruction=obstruction;
      if(result.enqueue)queue.push({amount:result.dispatched,departed:time,at:result.at});
    }
    return {...state,stocks,time,complete,jobs,shipments,credit,produced,consumed,process,links};
  }
  return {logisticsFlow:{advance,work,quoteWork,retireWork,ledger,zeros},logisticsLayout:{point,compile:layoutCompiler(I,W,point)}};
}

// Decode authored records and preserve references to host objects and Maps.
function layoutCompiler(I,W,point){
  const check=(ok,message)=>{if(!ok)throw Error(message);};
  const record=x=>x!==null&&typeof x==='object'&&!Array.isArray(x);
  const own=Object.hasOwn;
  const name=key=>I.name(key);
  const range=(n,min,max)=>Number.isFinite(n)&&I.range(n,min,max);
  const integer=(n,min,max)=>Number.isFinite(n)&&I.integer(n,min,max);
  const quantity=(n,type,min)=>Number.isFinite(n)&&I.quantity(n,type==='integer',min);
  const entries=(raw,label,max=128)=>{
    check(record(raw)&&Object.keys(raw).length<=max,'Invalid logistics '+label+' table');
    return Object.keys(raw).sort().map(key=>{
      check(name(key),'Invalid logistics '+label+' ID '+key);
      return [key,raw[key]];
    });
  };
  const index=rows=>new Map(rows.map(({key},i)=>[key,i]));
  const ordered=rows=>I.order(rows.map(row=>row.priority));
  function compile(config){
    const resources=entries(config.resources,'resources').map(([key,row])=>{
      check(record(row),'Invalid logistics resource '+key);
      const {type='number',units,look=[7,8,9,10]}=row;
      check(['integer','number'].includes(type)&&typeof units==='string'&&units.trim().length&&units.length<=48&&
        Array.isArray(look)&&look.length>0&&look.length<=32&&look.every(n=>integer(n,0,255)),'Invalid logistics resource '+key);
      return {key,type,units,look};
    });
    const resourceIndex=index(resources), accounts=[], accountIndex=new Map();
    check(resources.length,'Logistics needs at least one resource');
    const containers=entries(config.containers,'containers').map(([key,row])=>{
      check(record(row)&&(row.position===undefined||point(row.position))&&
        (row.at===undefined||row.position===undefined&&W.worksites.target(row.at)),'Invalid logistics container '+key);
      const specs=entries(row.stocks,'stocks');
      check(specs.length,'Logistics container has no stocks: '+key);
      const stocks=specs.map(([resource,spec])=>{
        const commodity=resources[resourceIndex.get(resource)], pin=key+'.'+resource;
        check(commodity&&record(spec)&&!accountIndex.has(pin),'Unknown or ambiguous logistics stock '+pin);
        const {initial=0,max=null,display}=spec;
        check(Number.isFinite(initial)&&(max===null||Number.isFinite(max))&&
          I.capacity(initial,max??Infinity,commodity.type==='integer'),
          'Invalid initial stock or capacity for '+pin);
        if(display!==undefined)check(record(display)&&(point(display.at)&&display.offset===undefined||
          display.at===undefined&&point(display.offset)&&(row.at!==undefined||row.position!==undefined))&&point(display.half)&&
          display.half.every(n=>range(n,.01,100))&&max>0,'Stock display needs an XYZ origin, positive half sizes and capacity for '+pin);
        const account=accounts.length;
        accountIndex.set(pin,account);
        accounts.push({key:pin,container:key,resource:resourceIndex.get(resource),type:commodity.type,initial,max,display});
        return account;
      });
      return {key,position:row.position,at:row.at??row.position,stocks};
    });
    check(accounts.length>0&&accounts.length<=512,'Logistics needs between 1 and 512 stock accounts');
    const containerIndex=index(containers);
    function account(container,resource,label){
      const found=typeof container==='string'?accountIndex.get(container+'.'+resource):undefined;
      check(found!==undefined&&accounts[found].container===container&&resources[accounts[found].resource].key===resource,
        'Unknown logistics stock for '+label+': '+container+'.'+resource);
      return found;
    }
    function parts(raw,label){
      return entries(raw,label,32).map(([key,amount])=>{
        const resource=resources[resourceIndex.get(key)];
        check(resource&&quantity(amount,resource.type,1e-8),'Invalid recipe quantity '+label+'.'+key);
        return {key,amount};
      });
    }
    const recipes=entries(config.recipes??{},'recipes').map(([key,row])=>{
      check(record(row)&&range(row.duration,1e-5,1e9),'Invalid recipe duration '+key);
      const inputs=parts(row.inputs??{},key+' inputs'), outputs=parts(row.outputs??{},key+' outputs');
      check(inputs.length||outputs.length,'Recipe needs inputs or outputs: '+key);
      return {key,duration:row.duration,inputs,outputs};
    });
    const recipeIndex=index(recipes);
    function enabled(row,label){
      const {enabled=true,priority=0}=row;
      check(typeof enabled==='boolean'&&integer(priority,-10000,10000),
        'Invalid logistics controls for '+label);
      return {enabled,priority};
    }
    function bindings(parts,raw,label){
      check(record(raw)&&Object.keys(raw).length===parts.length,'Recipe stock bindings must match '+label);
      return parts.map(({key,amount})=>{
        check(own(raw,key),'Missing '+label+' stock binding for '+key);
        return {account:account(raw[key],key,label),amount};
      });
    }
    const processes=entries(config.processes??{},'processes').map(([key,row])=>{
      const recipe=record(row)&&recipes[recipeIndex.get(row.recipe)];
      check(recipe&&range(row.speed??1,0,64),'Invalid process recipe or speed for '+key);
      const inputs=bindings(recipe.inputs,row.inputs??{},key+' inputs'), outputs=bindings(recipe.outputs,row.outputs??{},key+' outputs');
      return {key,recipe:recipe.key,duration:recipe.duration,speed:row.speed??1,inputs,outputs,...enabled(row,key),
        ...(row.work!==undefined&&{work:W.worksites.configure(row.work)})};
    });
    const routes=entries(config.links??{},'links').map(([key,row])=>{
      check(record(row)&&typeof row.resource==='string'&&resourceIndex.has(row.resource),'Invalid logistics link resource for '+key);
      const from=account(row.from,row.resource,key), to=account(row.to,row.resource,key);
      const {amount=null,rate=null,travel=0,slots=8,mode='partial',route=null,guides=[]}=row;
      check((amount===null||Number.isFinite(amount))&&(rate===null||Number.isFinite(rate))&&
        Number.isFinite(travel)&&Number.isFinite(slots)&&typeof mode==='string'&&
        I.validRoute(from===to,amount??Infinity,rate??Infinity,accounts[from].type==='integer',travel,slots,mode)&&
        Array.isArray(guides)&&guides.length<=32&&guides.every(point),
        'Invalid quantity, transit time, slots or guides for logistics link '+key);
      const first=containers[containerIndex.get(row.from)].position, last=containers[containerIndex.get(row.to)].position;
      let checkRoute=null;
      if(route!==null){
        check(record(route)&&typeof route.trace==='string'&&route.trace.length>0&&route.trace.length<=193&&
          point(route.at??first)&&point(route.to??last)&&record(route.args??{}),'Invalid logistics route trace for '+key);
        checkRoute={trace:route.trace,at:route.at??first,to:route.to??last,args:route.args??{}};
      }
      return {key,from,to,amount,rate,travel,slots,exact:mode==='exact',checkRoute,
        path:first&&last?[first,...guides,last]:[],...enabled(row,key)};
    });
    const maxBatches=config.maxBatches??32;
    check(integer(maxBatches,1,128),'Invalid logistics batch budget');
    return {resources,accounts,accountIndex,containers,recipes,processes,processIndex:index(processes),
      routes,routeIndex:index(routes),maxBatches,processOrder:ordered(processes),routeOrder:ordered(routes)};
  }
  return compile;
}
