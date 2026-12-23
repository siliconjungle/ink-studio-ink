import {copyJSON} from './portmedia-catalog.mjs';
const check=(ok,msg)=>{if(!ok)throw new RangeError(msg);};
const prefix='KIT.procedural.mediaGraph.audioEditorial.';
export const editorialPaths=['audioEditorial.render','audioEditorial.revise','audioEditorial.reconform',
  'operations.audio%2ErenderEditorial.run','operations.audio%2EreviseEditorial.run','operations.audio%2EreconformEditorial.run'];
export function installEditorial({kernels,load,register,id,int,plain,range}){
  const fields=(x,keys)=>plain(x)&&Object.keys(x).every(k=>keys.includes(k));
  const inspect=(session,assets)=>load(prefix+'inspect')(session,assets);
  const clone=x=>copyJSON(plain,x);
  const specs={
    'remove-clip':[[],'Invalid clip removal'],
    spot:[['spot'],'Invalid spotting edit'],
    nudge:[['offsetSamples'],'Invalid clip sample offset',x=>int(x.offsetSamples,-1e9,1e9)],
    take:[['take'],'Invalid take selection',x=>id(x.take)],
    fades:[['fades'],'Invalid fade edit'],
    comp:[['ranges'],'Invalid comp edit',x=>Array.isArray(x.ranges)],
    'put-take':[['take','source'],'Alternate edit needs a named take and source',x=>id(x.take)&&plain(x.source)],
    trim:[['take','fromSample','toSample'],'Invalid take trim',x=>x.fromSample!==undefined||x.toSample!==undefined],
    handles:[['take','handles'],'Invalid take handles',x=>plain(x.handles)],
    'slip-head':[['take','slip'],'Invalid head slip edit',x=>x.slip===null||plain(x.slip)],
    transpose:[['take','semitones'],'Invalid take transposition',x=>range(x.semitones,-24,24)],
    'stretch-tail':[['take','tail'],'Invalid tail stretch edit',x=>x.tail===null||plain(x.tail)]
  };
  function revise(session,assets,changes){
    inspect(session,assets);
    check(Array.isArray(changes)&&changes.length<=512,'Expected a bounded editorial edit list');
    const next=clone(session),clips=new Map(next.clips.map(x=>[x.id,x]));
    for(const row of changes){
      const op=typeof row?.op==='string'?row.op:'';
      const cmd=kernels().command(op,row?.offsetSamples===0||row?.semitones===0,row?.slip===null||row?.tail===null);
      if(cmd.action==='add-clip'){
        check(fields(row,['op','clip'])&&plain(row.clip)&&id(row.clip.id)&&!clips.has(row.clip.id),'New editorial clip needs a unique ID');
        clips.set(row.clip.id,clone(row.clip));
        continue;
      }
      const clip=clips.get(row?.clip);
      check(clip,'Unknown editorial clip');
      if(cmd.action==='unknown')throw new RangeError('Unknown editorial edit '+row.op);
      const key=row.take??clip.take;
      if(cmd.take)check(id(key)&&Object.hasOwn(clip.takes,key),'Unknown editorial take');
      const [keys,message,test]=specs[op];
      check(fields(row,['op','clip',...keys])&&(!test||test(row)),message);
      const dest=cmd.take?clip.takes[key]:clip;
      if(cmd.action==='remove-clip')clips.delete(row.clip);
      else if(cmd.action==='put-take')clip.takes[row.take]=clone(row.source);
      else if(cmd.action==='trim'){
        if(row.fromSample!==undefined)dest.fromSample=row.fromSample;
        if(row.toSample!==undefined)dest.toSample=row.toSample;
      }else if(cmd.erase)delete dest[cmd.field];
      else dest[cmd.field]=row[cmd.source];
    }
    const value=clone({...next,clips:[...clips.values()]});
    return {value,report:inspect(value,assets)};
  }
  function mix(session,assets,plan,frames,options={}){
    const I=kernels(),tracks=new Set(plan.clips.map(x=>x.track));
    const placed=plan.clips.filter(x=>!x.spot.issue);
    check(options.allowUnresolved||placed.length===plan.clips.length,'Resolve the missing editorial spots or preview with allowUnresolved');
    const length=I.pcm(frames,options.stems?tracks.size:0);
    check(length,'Editorial render exceeds its PCM budget');
    const original=new Map(session.clips.map(x=>[x.id,x]));
    const reads=[];
    for(const x of placed){
      reads.push({rate:x.source.sourceRate,slip:!!x.source.slip?.samples,frames:x.range.toSample-x.range.fromSample});
      for(const pick of x.comp){
        const take=original.get(x.id).takes[pick.take];
        reads.push({rate:assets[take.asset].sampleRate,slip:!!take.slip?.samples,frames:pick.toOffset-pick.fromOffset});
      }
    }
    check(I.stream_ok(reads,session.sampleRate),'Editorial render exceeds its resampling budget');
    const document={...session,clips:placed.map(x=>original.get(x.id))};
    function write(track){
      const samples=new Float64Array(length);
      if(track===undefined?placed.length:placed.some(row=>row.track===track)){
        const reader=load(prefix+'prepare')(document,assets,track);
        reader.write(samples,0,frames);
      }
      return {samples,sampleRate:session.sampleRate,channels:2};
    }
    return {value:write(),stems:options.stems?Object.fromEntries([...tracks].map(track=>[track,write(track)])):{}};
  }
  function meter(rows){
    const I=kernels();
    let peak=0;
    for(const {samples} of rows)for(let i=0;i<samples.length;i+=32768){
      const data=Array.from(samples.subarray(i,i+32768));
      check(data.every(Number.isFinite),'Editorial resampling produced invalid PCM');
      peak=I.peak(data,peak);
    }
    const headroom=I.headroom(peak);
    if(headroom<1)for(const {samples} of rows)for(let i=0;i<samples.length;i+=32768)
      samples.set(I.normalize(Array.from(samples.subarray(i,i+32768)),headroom),i);
    return {peak,headroom};
  }
  function render(session,assets,options={}){
    check(fields(options,['stems','allowUnresolved'])&&[options.stems,options.allowUnresolved].every(v=>v===undefined||typeof v==='boolean'),
      'Invalid editorial render options');
    const plan=inspect(session,assets),{value,stems}=mix(session,assets,plan,plan.frames,options);
    return {value,stems,report:{...plan,...meter([value,...Object.values(stems)])}};
  }
  function reconform(session,assets,revision){
    check(fields(revision,['picture','world','map','clockMap'])&&Object.keys(revision).length>0,
      'Give the revised picture, world ledger, tempo map, or clock map');
    const updated=clone({...session,...revision}),before=inspect(session,assets),after=inspect(updated,assets);
    const frames=kernels().pair_frames(before.frames,after.frames);
    check(frames,'Reconform pair exceeds its combined PCM budget');
    const tracks=[...new Set(before.clips.map(row=>row.track))];
    const pack=x=>({track:tracks.indexOf(x.track),missing:!!x.spot.issue,sample:x.spot.sample??0,frame:x.spot.frame??0,
      start:x.range?.fromSample??0,end:x.range?.toSample??0});
    const delta=kernels().compare(before.clips.map(pack),after.clips.map(pack));
    const changes=delta.changes.map(({status,shift,valid},i)=>{
      const a=before.clips[i],b=after.clips[i];
      return {id:b.id,status,shiftSamples:valid?shift:null,before:a.spot,after:b.spot,
        ...(a.range&&{beforeRange:a.range}),...(b.range&&{afterRange:b.range})};
    });
    const collisions=delta.collisions.map(({a,b,start,end})=>({clips:[after.clips[a].id,after.clips[b].id].sort(),
      track:after.clips[a].track,fromSample:start,toSample:end}));
    const left=mix(session,assets,before,frames,{allowUnresolved:true}).value;
    const right=mix(updated,assets,after,frames,{allowUnresolved:true}).value;
    return {value:right,before:left,session:updated,report:{before,after,frames,changes,collisions,...meter([left,right])}};
  }
  const methods=[render,revise,reconform,({source,assets,options})=>render(source,assets,options),
    ({source,assets,edits})=>revise(source,assets,edits),({source,assets,revision})=>reconform(source,assets,revision)];
  editorialPaths.forEach((path,i)=>register(path,methods[i],true));
}
