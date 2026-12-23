import {numberValue as num} from './numeric-values.mjs';

export function diagnostics(I,{check,id,record,fields,nonnegative,copy}){
  const format='ink-studio/simulation-diagnostics',finite=Number.isFinite;
  const rank=({severity,weight,value})=>({severity,weight,value});
  function create(options={}){
    if(options===true)options={};
    check(fields(options,['absoluteTolerance','relativeTolerance','nearLimit','tolerances','maxFindings']),'Invalid diagnostic options');
    const {absoluteTolerance=1e-12,relativeTolerance=1e-8,nearLimit=.9,tolerances={},maxFindings=8}=options;
    check(nonnegative(absoluteTolerance)&&nonnegative(relativeTolerance)&&relativeTolerance<=1&&
      finite(nearLimit)&&nearLimit>0&&nearLimit<=1&&record(tolerances)&&Object.keys(tolerances).length<=64&&
      Number.isSafeInteger(maxFindings)&&maxFindings>=1&&maxFindings<=64,'Invalid diagnostic thresholds');
    const limits=new Map(Object.entries(tolerances).map(([code,row])=>{
      check(id(code)&&fields(row,['absolute','relative'])&&nonnegative(row.absolute??absoluteTolerance)&&
        nonnegative(row.relative??relativeTolerance)&&(row.relative??relativeTolerance)<=1,'Invalid diagnostic tolerance '+code);
      return [code,{absolute:row.absolute??absoluteTolerance,relative:row.relative??relativeTolerance}];
    }));
    const normalized={absoluteTolerance,relativeTolerance,nearLimit,maxFindings,tolerances:Object.fromEntries(limits)};
    const metrics=new Map(),findings=[];
    let first=null;
    function add(code,value,threshold,severity,location,time,details){
      const previous=metrics.get(code),tail=findings.at(-1);
      const decision=I.decide(severity,value,threshold,previous?[rank(previous)]:[],tail?[rank(tail)]:[],
        findings.length>=maxFindings,!!first);
      if(decision.skip)return;
      check(id(code)&&(!decision.replace||metrics.has(code)||metrics.size<64)&&(time===undefined||finite(time)),
        'Invalid diagnostic metric, time, or metric budget exceeded');
      const weight=num(decision.weight);
      const row={code,severity,value,threshold,ratio:finite(weight)?weight:null,location:copy(location),
        ...(time!==undefined&&{time}),...(details!==undefined&&{details:copy(details)})};
      if(!first&&severity!=='pass')first=row;
      const ranked={...row,weight};
      if(decision.replace)metrics.set(code,ranked);
      if(!decision.retain)return;
      const key=code+':'+JSON.stringify(location),old=findings.findIndex(item=>item.key===key);
      if(old>=0){
        if(!I.outranks(rank(ranked),rank(findings[old])))return;
        findings.splice(old,1);
      }
      const index=I.insert_at(rank(ranked),findings.map(rank));
      findings.splice(index,0,{...ranked,key});
      if(findings.length>maxFindings)findings.pop();
    }
    function error(code,value,scale,location,time,details){
      check(finite(value)&&nonnegative(scale),'Invalid diagnostic measurement '+code);
      const override=limits.get(code);
      const bound=num(I.threshold(override?.absolute??absoluteTolerance,override?.relative??relativeTolerance,scale));
      add(code,value,bound,I.classify(value,bound,false,nearLimit),location,time,details);
    }
    function limit(code,value,bound,location,time,details){
      check(nonnegative(value)&&nonnegative(bound),'Invalid diagnostic limit '+code);
      add(code,value,bound,I.classify(value,bound,true,nearLimit),location,time,details);
    }
    function residual(code,value,bound,location,time,details){
      check(finite(value)&&nonnegative(bound),'Invalid diagnostic residual '+code);
      add(code,value,bound,I.classify(value,bound,false,nearLimit),location,time,details);
    }
    function failure(code,location,time,details){add(code,1,0,'error',location,time,details)}
    function report(context={}){
      const evidence=Array.from(metrics.values(),({weight,...row})=>row);
      const status=I.status(evidence.map(row=>row.severity),!!first);
      return copy({format,version:1,status,context,firstFinding:first,metrics:evidence,
        findings:findings.map(({weight,key,...row})=>row)});
    }
    function merge(other){
      const {firstFinding,findings,metrics}=other.report();
      const insert=({code,value,threshold,severity,location,time,details})=>add(code,value,threshold,severity,location,time,details);
      if(firstFinding)insert(firstFinding);
      findings.forEach(insert);
      metrics.forEach(insert);
    }
    return Object.freeze({limit,error,residual,failure,report,merge,fork:()=>create(normalized)});
  }
  function coupling(state,options={},context={}){
    const review=create(options);
    check(record(state)&&record(state.links)&&['ready','disabled','converged','limit'].includes(state.status)&&
      Number.isSafeInteger(state.iterations)&&state.iterations>=0&&typeof state.committed==='boolean',
      'Expected a world transfer coupling report');
    const links=Object.entries(state.links);
    check(I.coupling(['converged','limit'].includes(state.status),state.iterations,links.length),'Invalid coupling review state');
    for(const [link,row] of links){
      check(id(link)&&record(row)&&nonnegative(row.ratio)&&nonnegative(row.residual)&&typeof row.units==='string',
        'Invalid coupling diagnostic '+link);
      review.residual('coupling-residual',row.ratio,1,{kind:'connection',link},context.time,
        {residual:row.residual,units:row.units,committed:state.committed});
    }
    return review.report({...context,solver:'transfer-coupling',iterations:state.iterations,status:state.status});
  }
  function solve(result,options={}){
    const review=create(options),{method,status,converged,residual,work}=result;
    const location=residual?.row!==undefined?{kind:'row',row:residual.row}:
      method==='root'?{kind:'bracket',interval:result.bracket}:{kind:'system',method};
    if(method==='root'){
      if(!converged)review.failure('root-solve',location,undefined,{status,root:result.root,value:result.value});
    }else{
      if(residual!==null)review.residual('linear-residual',residual.signed??residual.absolute,residual.threshold,location,undefined,
        {absolute:residual.absolute,relative:residual.relative});
      if(!converged)review.failure('linear-solve',status==='singular'?{kind:'pivot',column:work.steps}:location,undefined,{status});
    }
    return review.report({solver:method,status,work,...(method==='root'&&{root:result.root,residual,reason:result.reason})});
  }
  function remap(result,options={}){
    const review=create(options);
    for(const [channel,{input,moved,escaped,initialized,output,units}] of Object.entries(result.ledger)){
      const balance=I.remap(input,moved,escaped,initialized,output);
      review.error('remap-source-balance',num(balance.source),num(balance.sourceScale),
        {kind:'channel',channel,domain:result.source.id},undefined,{unit:units,input,moved,escaped});
      review.error('remap-target-balance',num(balance.target),num(balance.targetScale),
        {kind:'channel',channel,domain:result.target.id},undefined,{unit:units,input,output,escaped,initialized});
    }
    return review.report({solver:'state-remap',source:result.source,target:result.target});
  }
  return {create,coupling,solve,remap};
}
