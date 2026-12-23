const names=['instrumentLibrary','instrumentPresets','renderProduction','renderLockedArrangement'];
const path=name=>'operations.music%2E'+name+'.run';
export const productionPaths=names.map(path);
const check=(x,message)=>{if(!x)throw new RangeError(message);};
export function installProduction({ink,register,load,plain,id,range,T}){
  function execute(key,slots){
    const {steps,field}=ink('portmedia_dispatch')[key]();
    for(const step of steps){
      const item=load(step.path);
      slots.push(step.invoke?item(...step.args.map(i=>slots[i])):item);
    }
    return field?{[field]:slots.at(-1)}:slots.at(-1);
  }
  for(const name of names.slice(0,2))register(path(name),()=>execute(name,[undefined]),true);
  register(path('renderProduction'),({source,assets,options})=>execute('renderProduction',[undefined,source,assets,options]),true);
  const production=key=>load('KIT.procedural.musicProduction.'+key);
  const sample=(value,rate)=>T.index(T.roundDown(T.mul(T.read(value),[BigInt(rate),1n])));
  function render(edit,assets={},options={}){
    check(plain(edit)&&Object.keys(edit).every(k=>['format','version','id','source','production','range','locks','fade'].includes(k))&&
      edit.format==='ink-studio/locked-arrangement'&&edit.version===1&&id(edit.id),'Expected a saved locked arrangement edit');
    const base=production('compile')(edit.source,assets);
    const locks=load('KIT.procedural.musicArrangementLocks');
    const ctx=locks.context(edit.source,base,edit),next=locks.validate(ctx,edit.production,assets);
    const {sampleRate:rate=48000,stems=false,layers}=options;
    check(layers===undefined||plain(layers)&&Object.entries(layers).every(([name,level])=>Object.hasOwn(next.tracks,name)&&range(level,0,1)),
      'Use known arranged track levels');
    const originalLayers=layers&&Object.fromEntries(Object.entries(layers).filter(([name])=>Object.hasOwn(base.tracks,name)));
    const print=production('renderCompiled'),original=print(base,{...options,layers:originalLayers});
    const {firstSample:first,endSample:last}=original.report,{samples}=original.value,tracks=original.stems;
    const I=ink('portmedia_locked');
    const windows=ctx.windows.map(({start,end})=>({first:sample(start,rate),last:sample(end,rate),start,end}));
    const plan=I.plan(windows,first,last,Number(options.start??0),Number(options.end??next.end),samples.length/2,ctx.fade,rate);
    if(stems)for(const key of Object.keys(next.tracks))if(!Object.hasOwn(tracks,key))
      tracks[key]={sampleRate:rate,channels:2,samples:new Float32Array(samples.length)};
    const spans=[];
    for(const row of plan.rows){
      const window=windows[row.index];
      spans.push({from:window.first,to:window.last,start:window.start,end:window.end});
      if(!row.active)continue;
      const replacement=print(next,{start:row.start,end:row.end,sampleRate:rate,stems,layers},false,options.end??next.end);
      const pairs=[[samples,replacement.value.samples]];
      for(const [name,pcm] of Object.entries(tracks))if(ctx.locks.tracks[name]!=='all')
        pairs.push([pcm.samples,replacement.stems[name]?.samples]);
      for(let at=row.left;at<row.right;){
        const {i,j,size,weights}=I.block(row,window,first,replacement.report.firstSample,at);
        for(const [a,b] of pairs){
          const data=Array.from(a.subarray(i,i+2*size));
          const other=b?Array.from({length:data.length},(_,index)=>b[j+index]??0):[];
          a.set(I.blend(data,other,weights),i);
        }
        at+=size;
      }
    }
    const {peak,rms}=production('meters')(original.value);
    let clipped=0;
    for(let i=0;i<samples.length;i+=16384)clipped+=I.clipped(Array.from(samples.subarray(i,i+16384)));
    return {...original,report:{...original.report,peak,rms,clipped,edit:{id:edit.id,range:ctx.range,locks:ctx.locks,
      spans,replacementSamples:plan.changed,preservedSamples:plan.preserved}}};
  }
  register(path('renderLockedArrangement'),({source,assets,options})=>render(source,assets,options),true);
}
