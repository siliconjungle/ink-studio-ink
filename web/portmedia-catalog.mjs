const attributes=['id','label','material','articulation','pitch','tags','license'];
const entryFields=[...attributes,'sampleRate','channels','frames','duration','source','asset','print'];
const kinds=['file','mic','world','instrument','stem','bus','graph'];
const variants=['dry','wet'],traceKeys=['target','chain','inputs','assets'];
const text=v=>typeof v==='string'&&v.trim().length>0&&v.length<=512;
const fold=v=>v===undefined?'':v.normalize('NFKC').trim().toLowerCase();
const words=value=>value.normalize('NFKD').toLowerCase().replace(/\p{M}/gu,'').match(/[\p{L}\p{N}]+/gu)??[];
const units=s=>Array.from({length:s.length},(_,i)=>s.charCodeAt(i));
const defined=row=>Object.fromEntries(Object.entries(row).filter(([,v])=>v!==undefined));
const type=(ok,message)=>{if(!ok)throw new TypeError(message);};
const printErrors=['','Paired prints need the same sample rate and an explicit end when tap lengths differ',
  'Audio print range is outside a selected tap','Audio print exceeds its PCM budget'];

// Provenance is copied as strict finite JSON before freezing. Preserve
// unsafe-key rejection and source paths even for deeply nested traces.
export function copyJSON(plain,value,path='$'){
  if(value===null||typeof value==='string'||typeof value==='boolean'||Number.isFinite(value))return value;
  if(Array.isArray(value))return Array.from(value,(v,i)=>copyJSON(plain,v,path+'['+i+']'));
  if(!plain(value))throw new Error(path+': expected finite JSON data');
  const out={};
  for(const k of Object.keys(value)){
    if(['__proto__','prototype','constructor'].includes(k))throw new Error(path+': unsafe key '+k);
    out[k]=copyJSON(plain,value[k],path+'.'+k);
  }
  return out;
}

export function installCatalog({kernels,fields,only,plain,id,int,hash,audio,midi,normalize,freeze,initial,check}){
  function pitchOf(value){
    if(typeof value==='string')return midi(value);
    check(Number.isFinite(value)&&value>=0&&value<=127,'Sample pitch needs a MIDI note name or number');
    return value;
  }
  function entry(raw){
    type(fields(raw,entryFields)&&id(raw.id)&&text(raw.label)&&[raw.material,raw.articulation].every(v=>v===undefined||text(v))&&
      int(raw.sampleRate,1,768000)&&int(raw.channels,1,64)&&int(raw.frames,1,32e6/raw.channels)&&
      raw.duration===kernels().duration(raw.frames,raw.sampleRate)&&(raw.asset===undefined||hash(raw.asset)),
      'Invalid audio sample catalog entry');
    const {source,tags=[],license={id:'unknown'}}=raw;
    type(Array.isArray(tags)&&tags.length<=32&&Array.from(tags).every(text)&&only(license,'license')&&text(license.id)&&
      [license.credit,license.url].every(v=>v===undefined||text(v)),'Invalid audio sample tags or license');
    type(only(source,'provenance')&&kinds.includes(source.kind)&&text(source.name)&&
      (source.reference===undefined||text(source.reference))&&source.sampleRate===raw.sampleRate&&
      int(source.firstSample,0,Number.MAX_SAFE_INTEGER-raw.frames)&&source.endSample===source.firstSample+raw.frames&&
      (source.gain===undefined||Number.isFinite(source.gain)&&source.gain>0&&source.gain<=1),
      'A sample needs a named source and a matching absolute sample range');
    const {pitch,print,...rest}=raw;
    return freeze({...defined(rest),...(pitch!==undefined&&{pitch:pitchOf(pitch)}),
      ...(print!==undefined&&{print:metadata(print,raw)}),tags:[...new Set(tags)],license:defined(license),
      source:defined({...source,...(source.recipe!==undefined&&{recipe:normalize(source.recipe)})})});
  }
  function describe(input,metadata,source){
    const {sampleRate,channels,samples}=audio(input),frames=samples.length/channels;
    type(fields(metadata,attributes),'Invalid audio sample metadata');
    return entry({...metadata,sampleRate,channels,frames,duration:kernels().duration(frames,sampleRate),source});
  }
  function capture(input,options){
    type(only(options,'capture'),'Sample capture needs metadata, a source and an optional frame range');
    const {sampleRate,channels,samples}=audio(input),frames=samples.length/channels;
    const {firstSample=0,endSample=frames,source}=options;
    check(int(firstSample,0,frames-1)&&int(endSample,firstSample+1,frames)&&only(source,'provenance'),
      'Capture range is outside the audio or has an invalid source');
    const base=source.firstSample??0;
    check(int(base,0,Number.MAX_SAFE_INTEGER-frames)&&(source.endSample===undefined||source.endSample===base+frames)&&
      (source.sampleRate===undefined||source.sampleRate===sampleRate),'Capture source does not match the input audio');
    const crop=kernels().crop(firstSample,endSample,channels,base);
    const value={sampleRate,channels,samples:samples.slice(crop.first,crop.end)};
    return {value,entry:describe(value,options.sample,{...source,sampleRate,firstSample:crop.absoluteFirst,endSample:crop.absoluteEnd})};
  }
  function listing(row){
    const {material,articulation,source,license}=row;
    const keywords=[material,articulation,source.name,source.kind,source.reference,license.id,license.credit,...row.tags];
    return {title:units(words(row.label).join(' ')),id:units(row.id),
      terms:words([row.label,row.id,...keywords.filter(Boolean)].join(' ')).map(units),
      fields:[material,articulation,source.kind,source.name,license.id].map(fold),duration:row.duration,pitch:row.pitch??-1};
  }
  function create(rows){
    check(Array.isArray(rows)&&rows.length<=16384,'Invalid audio sample catalog size');
    const entries=Array.from(rows,entry),index=new Map(entries.map(row=>[row.id,row]));
    check(index.size===entries.length,'Sample catalog IDs must be unique');
    let listings;
    return Object.freeze({get:key=>index.get(key)??null,search(options={}){
      type(only(options,'filters'),'Invalid sample catalog filters');
      const {query='',material,articulation,pitch,cents=0,minDuration=0,maxDuration=Infinity,
        sourceKind,sourceName,license,offset=0,limit=24}=options;
      check(typeof query==='string'&&query.length<=512&&[material,articulation,sourceName,license].every(v=>v===undefined||text(v))&&
        (sourceKind===undefined||kinds.includes(sourceKind))&&Number.isFinite(cents)&&cents>=0&&cents<=1200&&
        Number.isFinite(minDuration)&&minDuration>=0&&typeof maxDuration==='number'&&maxDuration>=minDuration,
        'Invalid sample catalog filter values');
      const note=pitch===undefined?-1:pitchOf(pitch);
      if(!int(offset,0,Number.MAX_SAFE_INTEGER)||!int(limit,1,128))throw new Error('Asset search needs text filters and a bounded page');
      const tokens=[...new Set(words(query))];
      listings??=entries.map(listing);
      const result=kernels().search(listings,{tokens:tokens.map(units),phrase:units(tokens.join(' ')),
        fields:[material,articulation,sourceKind,sourceName,license].map(fold),pitch:note,cents,low:minDuration,high:maxDuration,offset,limit});
      return freeze({total:result.total,items:result.items.map(i=>entries[i])});
    }});
  }

  function document({id,sampleRate,channels,frames,asset},markers){
    return initial({id,sampleRate,channels,frames,...(asset!==undefined&&{asset})},markers);
  }
  function metadata(raw,entry){
    check(fields(raw,['version','take','seed','time','projectHash','markers',...traceKeys])&&raw.version===1&&
      variants.includes(raw.take)&&Number.isSafeInteger(raw.seed)&&Number.isFinite(raw.time)&&
      (raw.projectHash===undefined||hash(raw.projectHash))&&(raw.chain===undefined||Array.isArray(raw.chain)&&raw.chain.length<=2000)&&
      ['target','inputs','assets'].every(key=>raw[key]===undefined||plain(raw[key])),'Invalid audio print provenance');
    const result=copyJSON(plain,raw);
    check(JSON.stringify(result).length<=2e6,'Audio print provenance exceeds its JSON budget');
    return freeze({...result,markers:document(entry,result.markers).markers});
  }
  function prepare(sources,settings,defaults={seed:0,time:0}){
    check(fields(sources,variants)&&Object.keys(sources).length&&only(settings,'prepare')&&plain(settings.sample)&&
      id(settings.sample.id)&&typeof settings.sample.label==='string'&&settings.sample.label.trim(),
      'Expected audio print takes and sample metadata');
    const {sample,range={},markers=[],source,traces={},projectHash,seed=defaults.seed,time=defaults.time}=settings;
    check(only(range,'range')&&fields(traces,variants)&&Object.entries(traces).every(([take,trace])=>
      Object.hasOwn(sources,take)&&fields(trace,traceKeys))&&only(source??{},'reference'),'Invalid audio print range or graph references');
    const names=variants.filter(name=>Object.hasOwn(sources,name));
    const takes=names.map(name=>audio(sources[name]));
    const taps=takes.map(({sampleRate,channels,samples})=>({rate:sampleRate,channels,frames:samples.length/channels}));
    const {firstSample=0,endSample=taps[0].frames}=range,I=kernels(),sampleRate=taps[0].rate;
    const issue=I.taps(taps,Number.isSafeInteger(firstSample)?firstSample:NaN,
      Number.isSafeInteger(endSample)?endSample:NaN,range.endSample!==undefined);
    check(!issue,printErrors[issue]);
    check(Array.isArray(markers)&&markers.length<=4096,'Invalid audio print markers');
    const positions=I.local_marks(Array.from(markers,row=>{
      check(plain(row)&&int(row.at,firstSample,endSample-1),'Audio print marker is outside its source window');
      return row.at;
    }),firstSample);
    const local=positions.map((at,i)=>({...markers[i],at}));
    const entries={},values={};
    for(const [i,name] of names.entries()){
      const trace=traces[name]??{},tap=trace.target?.output??trace.target?.node??name;
      const info=names.length===1?sample:{...sample,id:sample.id+'-'+name,label:sample.label+' ('+name+')'};
      const captured=capture(takes[i],{sample:info,source:{kind:'graph',name:tap,...source},firstSample,endSample});
      entries[name]=entry({...captured.entry,print:{version:1,take:name,seed,time,...(projectHash!==undefined&&{projectHash}),
        ...trace,markers:local}});
      values[name]=captured.value;
    }
    return {audio:values,entries,report:{sampleRate,firstSample,endSample,seed,time,takes:names}};
  }
  return {sampleCatalog:{capture,describe,entry,create},audioPrint:{prepare,metadata,edit:entry=>document(entry,entry.print.markers)}};
}
