const clipFormat='ink-studio/critique-reference',decisionFormat='ink-studio/critique-decision';
const id=x=>typeof x==='string'&&/^[a-z][a-z0-9_-]{0,47}$/i.test(x)&&!['constructor','prototype','__proto__'].includes(x);
const record=x=>x&&[Object.prototype,null].includes(Object.getPrototypeOf(x));
const fields=(x,keys)=>record(x)&&Object.keys(x).every(k=>keys.includes(k));
const integer=(v,a,b)=>Number.isSafeInteger(v)&&v>=a&&v<=b;
const check=(ok,message)=>{if(!ok)throw new RangeError(message);};
const units=s=>Array.from({length:s.length},(_,i)=>s.charCodeAt(i));
// Unicode normalization, word classes and collation use the same host
// locale and Unicode version as Studio. Ink handles matching and ranking.
const words=s=>s.normalize('NFKC').toLowerCase().match(/[\p{L}\p{N}]+/gu)??[];
const normalized=s=>words(s).join(' ');
const block=4096;

export function installReferences(I,provide){
  function prose(value,max){
    if(typeof value!=='string'||!(value.length<=max))return false;
    const {first,end}=I.trim(units(value));
    return first<end;
  }
  function tags(value){
    check(Array.isArray(value)&&value.length<=16&&Array.from(value).every(s=>prose(s,80)&&words(s).length)&&
      I.distinct(value.map(normalized)),'Use up to sixteen distinct descriptive tags');
    return value.map(s=>{
      const {first,end}=I.trim(units(s));
      return s.slice(first,end);
    });
  }
  function hash(samples,transform,excerpt){
    let h=2166136261,buffer=[];
    for(const sample of samples){
      buffer.push(+transform(sample));
      if(buffer.length===block){h=I.fingerprint(buffer,h,excerpt);buffer=[];}
    }
    if(buffer.length)h=I.fingerprint(buffer,h,excerpt);
    return h.toString(36);
  }
  const identity=x=>x;
  function audioHash(samples,transform=identity){return hash(samples,transform,false);}
  const excerptHash=samples=>hash(samples,identity,true);
  function audio(input){
    const {samples,sampleRate,channels}=input??{};
    const message='Expected bounded interleaved normalized audio';
    check(integer(sampleRate,1,768000)&&integer(channels,1,64)&&
      (Array.isArray(samples)||ArrayBuffer.isView(samples)&&typeof samples.length==='number')&&
      samples.length<=32000000&&samples.length%channels===0,message);
    for(let i=0;i<samples.length;i+=block){
      const values=Array.from(samples.slice(i,i+block));
      check(values.every(Number.isFinite)&&I.normalized(values),message);
    }
    return {sampleRate,channels,samples};
  }
  function assetSignature(assets){
    return Object.keys(assets).sort().map(name=>{
      const {samples,sampleRate,channels}=audio(assets[name]);
      return [name,sampleRate,channels,samples.length,audioHash(samples)];
    });
  }
  function tag(input,settings){
    const source=audio(input),{sampleRate,channels,samples}=source,frames=I.frames(samples.length,channels);
    check(fields(settings,['id','title','source','note','tags','firstSample','endSample'])&&id(settings.id)&&
      prose(settings.title,160)&&prose(settings.source,500)&&prose(settings.note,1500)&&channels<=2&&integer(sampleRate,8000,96000),
      'Describe what to listen for in a short mono or stereo reference');
    const labels=tags(settings.tags??[]),first=settings.firstSample??0,end=settings.endSample??frames;
    check(integer(first,0,frames-1)&&integer(end,first+1,frames)&&I.short(first,end,sampleRate),
      'Choose an exact reference range of up to thirty seconds');
    const {from,to}=I.indices(first,end,channels),slice=samples.slice(from,to);
    const reference={format:clipFormat,version:1,id:settings.id,title:settings.title,source:settings.source,note:settings.note,
      sourceAudioHash:audioHash(slice),tags:labels,range:I.range(first,end,sampleRate,channels)};
    return {reference,value:{...source,samples:slice}};
  }
  function search(entries,options={}){
    check(Array.isArray(entries)&&entries.length<=512&&fields(options,['text','tags','kind','limit'])&&
      (options.text===undefined||prose(options.text,160))&&(options.kind===undefined||['clip','decision'].includes(options.kind))&&
      integer(options.limit??12,1,64),'Invalid listening reference search');
    const query={kind:options.kind??'',words:words(options.text??''),required:tags(options.tags??[]).map(normalized)};
    const seen=new Set();
    const rows=Array.from(entries,entry=>{
      check(record(entry)&&[clipFormat,decisionFormat].includes(entry.format)&&entry.version===1&&id(entry.id)&&
        !seen.has(entry.id)&&prose(entry.title,160),'Reference needs a unique ID, kind and title');
      seen.add(entry.id);
      const labels=tags(entry.tags??[]),kind=entry.format===clipFormat?'clip':'decision';
      const note=kind==='clip'?entry.note:entry.reason;
      check(prose(note,2000),'Reference needs its listening note or decision reason');
      const doc={kind,tags:labels.map(normalized),labels:labels.flatMap(words),title:words(entry.title),note:words(note)};
      return {entry,doc};
    }).sort((a,b)=>a.entry.id.localeCompare(b.entry.id));
    return I.search(rows.map(r=>r.doc),query,options.limit??12).map(({index,score})=>{
      const {entry,doc}=rows[index];
      return {id:entry.id,kind:doc.kind,score,entry};
    });
  }
  for(const [name,fn] of Object.entries({tag,search,tags,prose,audioHash,excerptHash,assetSignature}))
    provide('KIT.procedural.musicCritiqueReferences.'+name,fn);
  for(const base of ['KIT.music.production.critique','KIT.procedural.musicProduction.critique']){
    provide(base+'.tagReference',tag);
    provide(base+'.findReferences',search);
  }
}
