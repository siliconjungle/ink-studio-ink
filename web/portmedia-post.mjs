import {copyJSON} from './portmedia-catalog.mjs';

const check=(v,msg)=>{if(!v)throw new RangeError(msg);};
const base='KIT.procedural.mediaGraph.';
const step=16384;
const block=(values,from,n)=>Array.from(values.subarray?values.subarray(from,from+n):values.slice(from,from+n));
export const postPaths=['postProduction.verify','postProduction.matchRoom','postProduction.reviewPicture',
  'postProduction.relink','foley.plan','operations.audio%2EspotFoley.run'];
export function installPost({kernels,T,load,audio,register,plain,id,int,range}){
  const fields=(x,keys)=>plain(x)&&Object.keys(x).every(k=>keys.includes(k));
  const editorial=key=>load(base+'audioEditorial.'+key);
  const clock=key=>load('KIT.procedural.takeTime.'+key);
  function verify(mix,stems){
    const {samples,sampleRate,channels}=audio(mix),I=kernels();
    check(plain(stems)&&int(Object.keys(stems).length,1,48),'Verify at least one aligned stem');
    const lanes=Object.entries(stems).map(([name,input])=>{
      const stem=audio(input);
      check(stem.channels===channels&&stem.sampleRate===sampleRate&&stem.samples.length===samples.length,
        'Stem clock differs from the print: '+name);
      return stem.samples;
    });
    let state={maxError:0,power:0,worstSample:0};
    for(let i=0;i<samples.length;i+=4096)
      state=I.verify(block(samples,i,4096),lanes.map(x=>block(x,i,4096)),i,channels,state);
    return {frames:samples.length/channels,sampleRate,channels,stems:Object.keys(stems),maxError:state.maxError,
      rmsError:I.rms(state.power,samples.length),worstSample:state.worstSample};
  }
  function analyze(input,span,keep){
    const {samples,sampleRate,channels}=audio(input),I=kernels(),frames=samples.length/channels;
    check(channels<=2&&int(sampleRate,8000,96000)&&fields(span,['fromSample','toSample'])&&
      int(span.fromSample,0,frames-1)&&int(span.toSample,span.fromSample+128,frames)&&
      span.toSample-span.fromSample<=sampleRate*20,'Choose a 128-sample to 20-second quiet room-tone range');
    const length=span.toSample-span.fromSample,size=channels*length;
    const bands=keep?[0,1,2].map(()=>new Float64Array(size)):null;
    let state={low:0,wide:0,bass:0,mid:0,high:0,total:0};
    for(let c=0;c<channels;c++){
      const lane=(i)=>I.pick(block(samples,(span.fromSample+i)*channels,Math.min(step,length-i)*channels),
        Math.min(step,length-i),channels,[c]);
      let mean=0;
      for(let i=0;i<length;i+=step)mean=I.average(lane(i),length,mean);
      for(let i=0;i<length;i+=step){
        const row=I.bands(lane(i),sampleRate,mean,state,i===0,keep);
        state=row.state;
        if(keep)for(const [k,values] of [row.low,row.mid,row.high].entries())
          for(let j=0;j<values.length;j++)bands[k][(i+j)*channels+c]=values[j];
      }
    }
    return {sampleRate,channels,length,size,bands,spectrum:I.powers(state,size)};
  }
  function matchRoom(donor,reference,options){
    check(fields(options,['donor','reference','frames','crossfadeSamples','maxBandDb','maxLevelDb','seed']),
      'Room match needs bounded donor and reference ranges');
    const I=kernels(),source=analyze(donor,options.donor,true),target=analyze(reference,options.reference,false);
    const {sampleRate,channels,length,size,bands,spectrum}=source;
    const {frames,crossfadeSamples=I.overlap(sampleRate,length),maxBandDb=9,maxLevelDb=18,seed=0}=options;
    check(int(frames,1,Math.min(sampleRate*120,8e6/channels))&&int(crossfadeSamples,8,Math.floor(length/3))&&
      range(maxBandDb,0,24)&&range(maxLevelDb,0,36)&&int(seed,0,0xffffffff)&&
      spectrum.all>=1e-12&&target.spectrum.all>=1e-12,'Invalid room length, match limits, or silent reference');
    const shape=I.shape(spectrum,target.spectrum,maxBandDb,length,crossfadeSamples,seed);
    const template=new Float64Array(size),samples=new Float64Array(frames*channels);
    let shaped=0,peak=0,power=0;
    for(let i=0;i<size;i+=step){
      const chunk=I.template(...bands.map(x=>block(x,i,step)),shape.gains,shaped);
      template.set(chunk.samples,i);
      shaped=chunk.power;
    }
    for(let i=0;i<frames;i+=step){
      let dest=i*channels;
      for(const p of I.pieces(i,Math.min(step,frames-i),shape,channels)){
        const row=I.join(block(template,p.offset,p.stop-p.offset),block(template,p.offset+p.tail,p.stop-p.offset),
          p.start,channels,crossfadeSamples,power,peak);
        samples.set(row.samples,dest);
        dest+=row.samples.length;
        power=row.power;
        peak=row.peak;
      }
    }
    const {gain,...levels}=I.levels(spectrum.all,target.spectrum.all,I.mean(power,samples.length),peak,maxLevelDb,I.mean(shaped,size));
    for(let i=0;i<samples.length;i+=step)samples.set(I.scale(block(samples,i,step),gain),i);
    return {value:{sampleRate,channels,samples},report:{frames,sampleRate,channels,seed,crossfadeSamples,donor:options.donor,
      reference:options.reference,crossoversHz:[180,1800],bandGainDb:shape.offsets,...levels}};
  }
  function shots({picture:{shots,fps,startFrame=0},sampleRate}){
    const I=kernels(),take=clock('create')({fps,sampleRate}),starts=I.starts(shots.map(x=>x.frames),startFrame);
    const samples=starts.map(frame=>take.at(frame).firstSample);
    return new Map(shots.map(({id,frames,inFrame=0},i)=>{
      const span=I.shot(starts[i],frames,inFrame,startFrame,samples[i],samples[i+1],samples[0]);
      return [id,{id,start:span.start,frames,inFrame,fromSample:span.from,toSample:span.to}];
    }));
  }
  function reviewPicture(session,assets,revision){
    const result=editorial('reconform')(session,assets,revision),I=kernels();
    const prior=shots(session),next=shots(result.session),attention=[];
    const pack=x=>({start:x?.start??0,frames:x?.frames??0,in_frame:x?.inFrame??0,from:x?.fromSample??0,to:x?.toSample??0});
    const picture=Array.from(new Set([...prior.keys(),...next.keys()]),id=>{
      const before=prior.get(id)??null,after=next.get(id)??null;
      return {id,change:I.change(pack(before),pack(after)),before,after};
    });
    for(const x of result.report.changes){
      const flag=I.attention(!!x.after.issue,x.status==='trimmed',x.afterRange?.fromSample??0,x.afterRange?.toSample??1);
      if(flag===1)attention.push({clip:x.id,reason:x.after.issue,action:'respots-or-remove'});
      if(flag===2)attention.push({clip:x.id,reason:'range-changed',action:'check-handles'});
    }
    for(const x of result.report.collisions)attention.push({clips:x.clips,reason:'new-overlap',action:'audition-overlap'});
    return {...result,report:{...result.report,picture,attention}};
  }
  const token=x=>typeof x==='string'&&int(x.length,1,64)&&x.trim()===x;
  const clockSample=x=>int(x,0,Number.MAX_SAFE_INTEGER)||typeof x==='string'&&/^\d{1,20}$/.test(x)&&BigInt(x)<2n**64n;
  function relink(session,assets,settings){
    const report=editorial('inspect')(session,assets),selected=new Map(report.clips.map(x=>[x.id,x])),I=kernels();
    check(fields(settings,['recordings','links'])&&Array.isArray(settings.recordings)&&settings.recordings.length<=256&&
      Array.isArray(settings.links)&&settings.links.length<=128,'Relink needs a field-recorder catalog and a clip link list');
    const catalog=new Map(),reads=new Map(),seen=new Set(),sources={...assets},generated=new Map(),edits=[],links=[];
    for(const row of settings.recordings){
      check(fields(row,['id','asset','scene','take','kind','channels','timeReference','anchors'])&&id(row.id)&&
        !catalog.has(row.id)&&id(row.asset)&&Object.hasOwn(assets,row.asset)&&token(row.scene)&&token(row.take)&&
        ['boom','lav','adr'].includes(row.kind)&&(row.timeReference===undefined||clockSample(row.timeReference))&&
        plain(row.anchors??{})&&Object.keys(row.anchors??{}).length<=128&&
        Object.entries(row.anchors??{}).every(([k,x])=>id(k)&&int(x,0,32e6)),'Invalid or duplicate field-recorder source');
      if(!reads.has(row.asset))reads.set(row.asset,audio(assets[row.asset]));
      const source=reads.get(row.asset),channels=row.channels??(source.channels===1?[0]:[0,1]);
      check(Array.isArray(channels)&&int(channels.length,1,2)&&new Set(channels).size===channels.length&&
        Array.from(channels).every(c=>int(c,0,source.channels-1))&&(source.channels<=2||row.channels!==undefined),
        'Choose the channel or stereo pair on a polyphonic recorder file');
      const frames=source.samples.length/source.channels;
      check(Object.values(row.anchors??{}).every(x=>x<frames),'Recorder anchor lies outside its source');
      catalog.set(row.id,{...row,channels,source,frames});
    }
    let budget=0;
    for(const link of settings.links){
      check(fields(link,['clip','scene','take','anchor','recorderSample','alternates','prefer','handles'])&&
        id(link.clip)&&selected.has(link.clip)&&!seen.has(link.clip)&&token(link.scene)&&token(link.take)&&
        (link.anchor===undefined||id(link.anchor))&&(link.recorderSample===undefined||clockSample(link.recorderSample))&&
        (link.anchor!==undefined||link.recorderSample!==undefined)&&(link.prefer===undefined||id(link.prefer))&&
        int(link.handles??0,0,session.sampleRate*10)&&Array.isArray(link.alternates??[])&&(link.alternates??[]).length<=12&&
        Array.from(link.alternates??[]).every(k=>catalog.get(k)?.scene===link.scene),
        'A recorder link needs a unique clip, exact scene/take, and source anchor or recorder sample');
      seen.add(link.clip);
      const matches=[...catalog.values()].filter(x=>x.scene===link.scene&&x.take===link.take);
      const candidates=new Set([...matches,...(link.alternates??[]).map(k=>catalog.get(k))]);
      check(candidates.size<=15&&(link.prefer===undefined||candidates.has(catalog.get(link.prefer))),
        'Recorder link has too many matches or an unknown preferred take');
      const current=selected.get(link.clip),alternates=[],issues=[];
      for(const take of candidates){
        const {source,frames,channels}=take,rate=source.sampleRate;
        const reference=take.timeReference??assets[take.asset].bwf?.timeReference;
        let pin=link.anchor!==undefined&&Object.hasOwn(take.anchors??{},link.anchor)?take.anchors[link.anchor]:undefined;
        let alignment='marked';
        if(pin===undefined&&link.recorderSample!==undefined&&clockSample(reference)){
          const exact=BigInt(link.recorderSample)*BigInt(rate)/BigInt(session.sampleRate)-BigInt(reference);
          if(exact>=0n&&exact<BigInt(frames))pin=Number(exact);
          alignment='broadcast-wave';
        }
        if(pin===undefined){issues.push({source:take.id,reason:'missing-sync'});continue;}
        const span=I.trim(pin,frames,rate,session.sampleRate,current.source.first,current.source.last,link.handles??0);
        if(!span.valid){issues.push({source:take.id,reason:'insufficient-media',sourceSample:pin});continue;}
        const direct=channels.length===source.channels&&channels.every((c,i)=>c===i);
        const asset=direct?take.asset:'rec-'+take.id;
        check(id(asset)&&(direct||!Object.hasOwn(assets,asset)),'Recorder channel asset ID collides with the existing bank');
        if(!direct&&!generated.has(asset)){
          budget+=frames*channels.length;
          check(budget<=16e6,'Recorder channel extraction exceeds its PCM budget');
          const samples=new Float64Array(frames*channels.length);
          for(let i=0;i<frames;i+=4096){
            const count=Math.min(frames-i,4096);
            samples.set(I.pick(block(source.samples,i*source.channels,count*source.channels),count,source.channels,channels),i*channels.length);
          }
          sources[asset]={sampleRate:rate,channels:channels.length,samples};
          generated.set(asset,take.asset);
        }
        const trim={asset,sync:{sample:pin},fromSample:span.first,toSample:span.last,handles:{fromSample:span.head,toSample:span.tail}};
        const old=session.clips.find(x=>x.id===link.clip).takes;
        check(!Object.hasOwn(old,take.id)||JSON.stringify(old[take.id])===JSON.stringify(trim),
          'Recorder take ID collides with an existing edit on '+link.clip);
        edits.push({op:'put-take',clip:link.clip,take:take.id,source:trim});
        alternates.push({id:take.id,kind:take.kind,asset,channels,sourceSample:pin,alignment});
      }
      if(!candidates.size)issues.push({reason:'scene-take-not-found'});
      const choice=alternates.some(x=>x.id===link.prefer)?link.prefer:current.take;
      if(choice!==current.take){
        if(current.comp.length)edits.push({op:'comp',clip:link.clip,ranges:[]});
        edits.push({op:'take',clip:link.clip,take:choice});
      }
      links.push({clip:link.clip,scene:link.scene,take:link.take,alternates,issues,selected:choice});
    }
    const {value}=editorial('revise')(session,sources,edits);
    return {value,assets:sources,report:{links,generated:Object.fromEntries(generated)}};
  }
  function plan(source,assets){
    const sides=['close','distant'];
    check(fields(source,['kit','picture','world','sampleRate','map','sourceEdits','bindings','perspective','seed'])&&
      fields(source.kit,['id','materials'])&&id(source.kit.id)&&int(source.sampleRate??48000,8000,96000)&&plain(source.world)&&
      Array.isArray(source.bindings)&&int(source.bindings.length,1,64)&&int(source.seed??0,0,0xffffffff)&&sides.includes(source.perspective??'close'),
      'Expected a Foley kit, picture, committed world ledger, and bindings');
    const {kit,picture,world,map,sourceEdits,seed=0,sampleRate=48000,perspective='close'}=source;
    const doc={format:'ink-studio/audio-editorial',version:1,id:kit.id,picture,world,sampleRate,clips:[],...(map!==undefined&&{map})};
    const info=editorial('inspect')(doc,{}),I=kernels();
    const take=clock('create')({fps:picture.fps,sampleRate}),start=picture.startFrame??0,first=take.at(start).firstSample;
    const origin=clock('position')(take,{frame:start}),musical=load('KIT.procedural.musicTiming.compile')(map);
    function named(value,max,kind){
      check(plain(value),'Expected Foley '+kind);
      check(int(Object.keys(value).length,1,max)&&Object.keys(value).every(id),'Invalid Foley '+kind);
      return Object.entries(value);
    }
    const bank=new Map();
    for(const [material,sounds] of named(kit.materials,64,'materials')){
      const actions=new Map();
      for(const [action,variants] of named(sounds,32,'actions')){
        const pairs=named(variants,8,'performances').sort(([a],[b])=>a<b?-1:1);
        for(const [key,pair] of pairs)check(fields(pair,sides)&&sides.every(x=>id(x+'-'+key)&&plain(pair[x])&&id(pair[x].asset)),
          'Each Foley performance needs a named close and distant take');
        actions.set(action,pairs);
      }
      bank.set(material,actions);
    }
    const rules=new Map(),seen=new Set();
    for(const row of source.bindings){
      check(fields(row,['id','on','material','action','perspective','gain'])&&id(row.id)&&!seen.has(row.id)&&
        fields(row.on,['kind','system','where'])&&id(row.on.kind)&&(row.on.system===undefined||id(row.on.system))&&
        (row.material===undefined||bank.has(row.material))&&(row.action===undefined||id(row.action))&&
        sides.includes(row.perspective??perspective)&&range(row.gain??1,0,4),'Invalid Foley event binding');
      seen.add(row.id);
      if(!rules.has(row.on.kind))rules.set(row.on.kind,[]);
      rules.get(row.on.kind).push(row);
    }
    const aliases=new Map();
    for(const k of Object.keys(world.aliases??{}).sort())if(!aliases.has(world.aliases[k]))aliases.set(world.aliases[k],k);
    const contacts=[],used=new Set(),skipped={};
    for(const e of [...world.events].sort((a,b)=>a.tick-b.tick||(a.id<b.id?-1:1)))for(const rule of rules.get(e.kind)??[]){
      if(rule.on.system!==undefined&&rule.on.system!==e.system||!load('KIT.world.query.condition')(rule.on.where,e))continue;
      const anchor=aliases.get(e.id)??e.id,point=T.div(T.read(e.tick),T.read(world.simulationRate));
      const {frame,timecode}=clock('describe')(take,point),sample=clock('locate')(take,T.add(origin,point)).sample-first;
      if(I.outside(frame,sample,info.pictureFrames,info.frames)){
        skipped['outside-picture']=(skipped['outside-picture']??0)+1;
        continue;
      }
      const spot={kind:'event',event:anchor,eventId:e.id,tick:e.tick,sample,frame,timecode,beat:musical.sample(timecode).beat};
      const material=rule.material??e.material,action=rule.action??e.action,pairs=bank.get(material)?.get(action);
      check(pairs,'Foley binding '+rule.id+' needs a kit action for '+String(material)+' / '+String(action));
      const strength=e.strength??1;
      check(range(strength,0,1),'Foley strength must be in [0,1]');
      const addr=JSON.stringify([rule.id,anchor]),choice=I.contact(Array.from(addr,x=>x.charCodeAt(0)),seed,pairs.length,strength,rule.gain??1);
      const key='foley-'+choice.a.toString(16)+'-'+choice.b.toString(16);
      check(!used.has(key)&&doc.clips.length<512,'Foley exceeds its editable contact budget or has duplicate IDs');
      used.add(key);
      const performance=pairs[choice.index][0],side=rule.perspective??perspective,selected=side+'-'+performance;
      const takes=Object.fromEntries(pairs.flatMap(([name,pair])=>sides.map(mic=>[mic+'-'+name,pair[mic]])));
      doc.clips.push({id:key,track:'foley',spot:{event:anchor},take:selected,takes,gain:choice.gain});
      contacts.push({clip:key,binding:rule.id,event:anchor,eventId:e.id,material,action,performance,perspective:side,take:selected,spot,
        alternates:Object.keys(takes).filter(name=>name!==selected)});
    }
    const value=copyJSON(plain,{...doc,...(sourceEdits!==undefined&&{sourceEdits})});
    editorial('inspect')(value,assets);
    return {value,report:{kit:kit.id,perspective,seed,contacts,skipped}};
  }
  const methods=[verify,matchRoom,reviewPicture,relink,plan,({source,assets})=>plan(source,assets)];
  postPaths.forEach((path,i)=>register(path,methods[i],i>=2));
}
