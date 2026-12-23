// Each workload has separate state for each implementation. Check its
// output stream before timing. Cold loading and setup stay outside samples.
import {performance} from 'node:perf_hooks';
import {fileURLToPath,pathToFileURL} from 'node:url';
import {readdirSync} from 'node:fs';
import {resolve} from 'node:path';
import {createRequire} from 'node:module';
import {execFileSync} from 'node:child_process';

export function measure(label,setup,before,after,{minSamples=64,rounds=11,tolerance=1e-9}={}){
  if(!Number.isSafeInteger(minSamples)||minSamples<1||!Number.isSafeInteger(rounds)||rounds<3||
    !Number.isFinite(tolerance)||tolerance<0)throw Error('Invalid sampling parameters for '+label);
  const reference=setup(before),candidate=setup(after);
  const check=(a,b,i)=>{
    if(!Number.isFinite(a)||!Number.isFinite(b)||Math.abs(a-b)>tolerance*Math.max(1,Math.abs(a)))
      throw Error(label+' diverged at '+i+' ('+a+' vs '+b+')');
  };
  const warmup=Math.max(8,minSamples);
  for(let i=0;i<warmup;i++)check(reference(i),candidate(i),i);
  const observations=[[],[]],implementations=[reference,candidate];
  let checksum=0;
  const sums=[0,0];
  for(let round=0;round<rounds;round++){
    const begin=warmup+round*minSamples,end=begin+minSamples;
    for(let side=0;side<2;side++){
      const index=side^(round&1),fn=implementations[index];
      let sum=0;
      const start=performance.now();
      for(let i=begin;i<end;i++)sum+=fn(i);
      const elapsed=(performance.now()-start)*1e6/minSamples;
      observations[index].push(elapsed);
      sums[index]=sum;
    }
    check(sums[0]/minSamples,sums[1]/minSamples,end);
    checksum+=sums[1];
  }
  const summarize=series=>{
    const sorted=series.slice().sort((a,b)=>a-b);
    const percentile=q=>sorted[Math.max(0,Math.ceil(sorted.length*q)-1)];
    return {medianNs:percentile(.5),p95Ns:percentile(.95)};
  };
  const [javascript,ink]=observations.map(summarize);
  if(javascript.medianNs<=0||ink.medianNs<=0)throw Error(label+' is below timer resolution');
  return {label,rounds,callsPerRound:minSamples,warmup,checksum,javascript,ink,
    relativeTime:ink.medianNs/javascript.medianNs};
}

export async function workloads(){
  const definitions=new Map();
  const add=(label,setup,options={})=>{
    if(typeof label!=='string'||!label||typeof setup!=='function'||definitions.has(label))
      throw Error('Missing or duplicate benchmark '+label);
    definitions.set(label,{setup,options});
  };
  const dir=new URL('../bench/',import.meta.url);
  for(const name of readdirSync(dir).sort()){
    if(!/^[a-z0-9_-]+[.]mjs$/.test(name))continue;
    const module=await import(new URL(name,dir));
    module.workloads(add);
  }
  return definitions;
}

async function main(args){
  const definitions=await workloads();
  if(!args.length||args[0]==='--list'){
    for(const label of definitions.keys())console.log(label);
    return;
  }
  if(args[0]==='--all'){
    // Reclaim each case's compiler runtime before opening the next one.
    for(const label of definitions.keys())
      execFileSync(process.execPath,[...process.execArgv,fileURLToPath(import.meta.url),'--case',label],{stdio:'inherit'});
    return;
  }
  if(args[0]!=='--case'||args.length!==2||!definitions.has(args[1]))
    throw Error('Use --list, --all or --case followed by the exact workload name');
  const label=args[1],{setup,options}=definitions.get(label);
  const require=createRequire(import.meta.url);
  const source=require(process.env.INK_STUDIO_JS?resolve(process.env.INK_STUDIO_JS):'ink-studio');
  const {createStudio}=await import('../build/studio.mjs');
  const {studio}=createStudio(source);
  console.log(JSON.stringify({...measure(label,setup,source.load(),studio.load(),options),
    node:process.version,platform:process.platform,arch:process.arch}));
}
if(process.argv[1]&&import.meta.url===pathToFileURL(resolve(process.argv[1])).href)
  await main(process.argv.slice(2));
