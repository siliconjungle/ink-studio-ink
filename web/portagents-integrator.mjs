import {numberValue} from './numeric-values.mjs';

// Retain callback-visible typed arrays across advances. Only publish to
// committed state after integration, reactions and diagnostics succeed.
export function integrator(I,K){
  const W=K.world,{equal}=W.data;
  const record=x=>x!==null&&typeof x==='object'&&!Array.isArray(x);
  const id=x=>typeof x==='string'&&I.id(x);
  const check=(ok,message)=>{if(!ok)throw Error(message);};
  const values=Array.from;
  const write=(out,rows)=>out.set(rows.map(numberValue));
  const finite=Number.isFinite, positive=n=>finite(n)&&n>0;
  const integer=(n,min,max)=>finite(n)&&I.integer(n,min,max);
  const format='ink-studio/integrator-state';
  const methods=['rk4','semi-implicit','adaptive'];
  const vector=(value,size)=>value!=null&&(Array.isArray(value)||ArrayBuffer.isView(value))&&
    value.length===size&&Array.from(value).every(finite);

  function steps(size,derivative,acceleration){
    const make=()=>new Float64Array(size);
    const work=make(), slopes=Array.from({length:4},make), coarse=make(), half=make();
    const force=acceleration&&new Float64Array(size/2);
    function rk4(time,state,dt,end,out,input,stats){
      const times=I.stageTimes(time,end,dt);
      for(const [stage,stageTime] of times.entries()){
        if(stage){
          write(work,I.stage(values(state),dt,stage,values(slopes[stage-1])));
          check(work.every(finite),'RK4 produced non-finite stage state');
        }
        const rate=slopes[stage];
        rate.fill(NaN);
        derivative(stageTime,stage?work:state,rate,input);
        stats.evaluations++;
        check(rate.every(finite),'Integrator derivative must write a finite rate for every component');
      }
      write(out,I.combine(values(state),dt,...slopes.map(row=>values(row))));
      check(out.every(finite),'RK4 produced non-finite state');
    }
    function symplectic(time,state,dt,_end,out,input,stats){
      const n=force.length;
      force.fill(NaN);
      acceleration(time,state.subarray(0,n),state.subarray(n),force,input);
      stats.evaluations++;
      check(force.every(finite),'Integrator acceleration must write a finite value for every component');
      write(out,I.semi(values(state),dt,values(force)));
      check(out.every(finite),'Semi-implicit Euler produced non-finite state');
    }
    function fine(time,state,dt,end,out,input,stats){
      const middle=I.midpoint(time,dt);
      rk4(time,state,I.delta(middle,time),middle,half,input,stats);
      rk4(middle,half,I.delta(end,middle),end,out,input,stats);
    }
    function trial(time,state,dt,end,out,input,stats,tolerances,relative,evidence){
      rk4(time,state,dt,end,coarse,input,stats);
      fine(time,state,dt,end,out,input,stats);
      const result=I.trial(values(state),values(out),values(coarse),tolerances,relative);
      if(evidence)evidence.component=result.component;
      return numberValue(result.error);
    }
    return {rk4,'semi-implicit':symplectic,adaptive:fine,trial};
  }

  function eventDefinitions(raw){
    const seen=new Set();
    check(Array.isArray(raw)&&raw.length<=32,'Use at most 32 integrator event definitions');
    return Array.from(raw,row=>{
      const {id:name,value,direction='either',terminal=false,react}=row??{};
      check(id(name)&&!seen.has(name)&&typeof value==='function'&&['either','rising','falling'].includes(direction)&&
        typeof terminal==='boolean'&&(react===undefined||typeof react==='function'),'Invalid or duplicate integrator event');
      seen.add(name);
      return {id:name,value,direction,terminal,react};
    });
  }

  function create(options={}){
    const {initial,time:initialTime=0,method='rk4',derivative,acceleration,step=1/60,maxStep=step,
      minStep=I.defaultMinimum(Number(step),Number(maxStep)),absoluteTolerance=1e-8,relativeTolerance=1e-6,
      eventStep=maxStep,eventTolerance=1e-9,maxSteps=10000,maxEvents=64}=options;
    const size=initial?.length, adaptive=method==='adaptive', mechanical=method==='semi-implicit';
    const tolerances=typeof absoluteTolerance==='number'&&integer(size,1,4096)?
      Array(size).fill(absoluteTolerance):absoluteTolerance;
    check(methods.includes(method)&&integer(size,1,4096)&&vector(initial,size)&&finite(initialTime)&&
      (mechanical?size%2===0&&typeof acceleration==='function':typeof derivative==='function'),
    'Integrator needs finite initial state and the callback for its method');
    check([step,minStep,maxStep,eventStep,eventTolerance].every(positive)&&minStep<=step&&step<=maxStep&&
      vector(tolerances,size)&&Array.from(tolerances).every(positive)&&finite(relativeTolerance)&&relativeTolerance>=0&&
      integer(maxSteps,1,100000)&&integer(maxEvents,1,256),'Invalid integrator step, tolerance, or work limit');
    const definitions=eventDefinitions(options.events??[]);
    const stepLimit=I.stepCap(maxStep,eventStep,definitions.length>0);
    check(!adaptive||stepLimit>=minStep,'Integrator eventStep must cover the adaptive minimum step');
    const settings=K.procedural.data.freeze({method,step,minStep,maxStep,eventStep,eventTolerance,maxSteps,maxEvents,
      absoluteTolerance:Array.from(tolerances),relativeTolerance,
      events:definitions.map(({id,direction,terminal})=>({id,direction,terminal}))});
    const start=Float64Array.from(initial);
    const buffers=Array.from({length:5},()=>new Float64Array(size));
    const [committed,first,second,rootState,eventState]=buffers;
    const solver=steps(size,derivative,mechanical?acceleration:undefined), replay=solver[method];
    const clock={time:initialTime,nextStep:step};
    let busy=false;
    committed.set(start);
    const diagnostics=options.diagnostics??(options.invariants===undefined?undefined:true);
    const originalReview=diagnostics===undefined?null:W.diagnostics.create(diagnostics);
    let review=originalReview?.fork(), reviewStart=initialTime, maxAcceptedDt=0;
    const invariants=options.invariants??{};
    check(record(invariants)&&Object.keys(invariants).length<=32,'Expected up to 32 named integrator invariants');
    const probes=Object.entries(invariants).map(([name,probe])=>{
      const {measure}=probe??{};
      check(id(name)&&name.length<=80&&record(probe)&&typeof measure==='function',
        'Invalid integrator invariant '+name);
      const expected=probe.expected??measure(initialTime,start.slice());
      check(finite(expected),'Integrator invariant '+name+' needs a finite expected value');
      return {name,measure,expected};
    });
    function inspect(block,time,state){
      if(!block||!probes.length)return;
      const sample=Object.freeze(Array.from(state));
      for(const {name,measure,expected} of probes){
        const actual=measure(time,sample);
        check(finite(actual),'Integrator invariant '+name+' returned a non-finite value');
        const [error,scale]=I.invariant(actual,expected).map(numberValue);
        block.error('invariant.'+name,error,scale,
          {kind:'invariant',name},time,{actual,expected});
      }
    }
    function resetReview(){
      if(originalReview){
        review=originalReview.fork();
        reviewStart=clock.time;
        maxAcceptedDt=0;
      }
    }

    function value(event,time,state,input,stats){
      const result=event.value(time,state,input);
      stats.eventEvaluations++;
      check(finite(result),'Integrator event '+event.id+' must return a finite number');
      return result;
    }

    function locate(event,left,right,state,before,after,input,stats){
      if(after===0)return right;
      let lo=left,hi=right;
      for(let i=0;i<64;i++){
        const {mid,done}=I.bisect(lo,hi,eventTolerance);
        if(done)return hi;
        replay(left,state,I.delta(mid,left),mid,rootState,input,stats);
        stats.eventIterations++;
        const sample=value(event,mid,rootState,input,stats);
        if(sample===0)return mid;
        if(I.sameSide(sample,before))lo=mid;
        else hi=mid;
      }
      check(I.delta(hi,lo)<=eventTolerance,'Integrator could not localize the event within its iteration budget');
      return hi;
    }

    function advance(target,input){
      check(!busy,'Integrator is already advancing');
      check(finite(target)&&I.validTarget(clock.time,target),'Integrator target must be a finite forward time');
      let time=clock.time, nextStep=clock.nextStep, current=first, candidate=second, terminal=null;
      const stats={acceptedSteps:0,rejectedSteps:0,evaluations:0,eventEvaluations:0,eventIterations:0};
      const events=[];
      const block=review?.fork(), evidence=block&&{};
      let acceptedMax=maxAcceptedDt;
      current.set(committed);
      busy=true;
      try {
        let before=time<target?definitions.map(event=>value(event,time,current,input,stats)):[];
        for(let attempts=0;time<target;attempts++){
          check(attempts<maxSteps,'Integrator step budget exceeded');
          const {end,dt,valid}=I.propose(time,target,adaptive?nextStep:step,stepLimit);
          check(valid,'Integrator step is below the time resolution');
          if(adaptive){
            const error=solver.trial(time,current,dt,end,candidate,input,stats,settings.absoluteTolerance,relativeTolerance,evidence);
            const decision=I.adapt(time,end,dt,error,minStep,maxStep);
            nextStep=decision.next;
            if(!decision.accepted){
              check(decision.possible,'Integrator cannot meet tolerance at the minimum step');
              stats.rejectedSteps++;
              continue;
            }
            if(block)block.limit('adaptive-trial-error',error,1,{kind:'component',index:evidence.component},end,{dt});
          }else replay(time,current,dt,end,candidate,input,stats);

          const after=definitions.map(event=>value(event,end,candidate,input,stats));
          const found=[];
          for(const [i,event] of definitions.entries())if(I.crossing(before[i],after[i],event.direction)){
            const at=locate(event,time,end,current,before[i],after[i],input,stats);
            found.push({event,at});
          }
          stats.acceptedSteps++;
          if(!found.length){
            [current,candidate]=[candidate,current];
            if(block){acceptedMax=I.maxDuration(acceptedMax,end,time);inspect(block,end,current);}
            time=end;
            before=after;
            continue;
          }

          const batch=I.due(found.map(row=>row.at),time,end,eventTolerance,events.length,maxEvents);
          const at=batch.at,due=batch.indices.map(i=>found[i]);
          check(batch.valid,'Integrator event budget or time resolution exceeded');
          if(at===end)eventState.set(candidate);
          else replay(time,current,I.delta(at,time),at,eventState,input,stats);
          for(const {event} of due){
            const left=Array.from(eventState);
            event.react?.(at,eventState,input);
            check(eventState.every(finite),'Integrator event reaction produced non-finite state');
            events.push({id:event.id,time:at,before:left,after:Array.from(eventState),terminal:event.terminal});
            if(event.terminal&&terminal===null)terminal=event.id;
          }
          if(block){acceptedMax=I.maxDuration(acceptedMax,at,time);inspect(block,at,eventState);}
          time=at;
          current.set(eventState);
          if(terminal!==null)break;
          before=definitions.map(event=>value(event,time,current,input,stats));
        }
        if(block){review.merge(block);maxAcceptedDt=acceptedMax;}
        committed.set(current);
        Object.assign(clock,{time,nextStep});
      }finally{busy=false;}
      return {time,state:Array.from(committed),terminal,events,stats};
    }

    function snapshot(){
      return {format,version:1,settings,time:clock.time,nextStep:clock.nextStep,state:Array.from(committed)};
    }
    function restore(saved){
      check(!busy,'Integrator is already advancing');
      check(saved?.format===format&&saved.version===1&&record(saved.settings)&&equal(saved.settings,settings)&&
        finite(saved.time)&&finite(saved.nextStep)&&saved.nextStep>=minStep&&saved.nextStep<=maxStep&&vector(saved.state,size),
      'Incompatible integrator snapshot');
      committed.set(saved.state);
      Object.assign(clock,{time:saved.time,nextStep:saved.nextStep});
      resetReview();
    }
    function reset(){
      check(!busy,'Integrator is already advancing');
      committed.set(start);
      Object.assign(clock,{time:initialTime,nextStep:step});
      resetReview();
    }
    return Object.freeze({advance,snapshot,restore,reset,...(review&&{
      diagnostics:()=>review.report({solver:'integrator',method,from:reviewStart,to:clock.time,
        configuredStep:step,stepCap:stepLimit,maxAcceptedDt})
    })});
  }

  return create;
}
