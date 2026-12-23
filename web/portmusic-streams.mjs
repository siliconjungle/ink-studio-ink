import {musicalTime,sampleIndex} from './portmusic-time.mjs';
import {numberValue as num} from './numeric-values.mjs';
const check=(ok,msg)=>{if(!ok)throw new RangeError(msg);};
const finite=(x,a,b)=>Number.isFinite(x)&&x>=a&&x<=b;
const integer=(x,a,b)=>Number.isSafeInteger(x)&&finite(x,a,b);
const key=(source,index)=>source.name+'/'+index;
function validPage(data,count,channels){
  return data instanceof Float32Array&&data.length===count*channels&&data.every(Number.isFinite);
}
export function installStreams(I,provide,load){
  const take=musicalTime(load);
  function open(rate,raw={},readPage,pageSize=2048,maxPages=64){
    const get=k=>load('KIT.procedural.musicInstruments.'+k),record=get('record'),fields=get('fields'),id=get('id');
    check(record(raw)&&Object.keys(raw).length<=128&&integer(pageSize,256,16384)&&integer(maxPages,2,256)&&
      (!Object.keys(raw).length||typeof readPage==='function'),'Live PCM streams need a page reader and a bounded page cache');
    const streams=new Map(Object.entries(raw).map(([name,meta])=>{
      check(id(name)&&fields(meta,['frames','sampleRate','channels','gain','pan','send','priority','foreground'])&&
        meta.sampleRate===rate&&integer(meta.frames,1,rate*3600)&&integer(meta.channels,1,2)&&finite(meta.gain??0,-60,12)&&
        finite(meta.pan??0,-1,1)&&finite(meta.send??0,0,1)&&integer(meta.priority??0,-100,100)&&typeof(meta.foreground??false)==='boolean',
        'Invalid live PCM stream '+name+' (use the engine sample rate)');
      return [name,{...meta,name,...I.pan(meta.gain??0,meta.pan??0),send:meta.send??0,priority:meta.priority??0,
        foreground:meta.foreground??false}];
    }));
    const pages=new Map(),ramp=I.ramp(rate);
    let touched=0,reads=0,failures=0,evicted=0;
    function profile(){
      const rows=[...pages.values()];
      return {pages:pages.size,ready:rows.filter(r=>r.samples).length,pending:rows.filter(r=>r.inflight).length,
        maxPages,pageSize,reads,failures,evicted};
    }
    function prefetch(windows){
      const selected=new Map();
      function add(source,index){
        if(selected.size<maxPages)selected.set(key(source,index),{source,index});
      }
      for(const {source,first,active} of windows){
        if(active&&first<source.frames)add(source,I.active(first,source.frames,pageSize));
      }
      for(const {source,first,frames,loop} of windows){
        if(selected.size===maxPages)break;
        for(const r of I.requests(first,frames,loop?.end??source.frames,loop?.start??0,!!loop,pageSize)){
          for(const index of I.indices(r.first,r.stop,pageSize,maxPages)){
            add(source,index);
            if(selected.size===maxPages)break;
          }
        }
      }
      const jobs=[];
      for(const [name,{source,index}] of selected){
        let page=pages.get(name);
        if(!page){
          if(pages.size===maxPages){
            const entries=[...pages];
            const victim=I.discard(entries.map(([k,p])=>({used:p.used,selected:selected.has(k),pending:!!p.inflight})));
            if(!entries[victim])continue;
            pages.delete(entries[victim][0]);evicted++;
          }
          page={used:++touched};
          pages.set(name,page);
          const {first,size}=I.read(index,pageSize,source.frames);
          reads++;
          page.inflight=Promise.resolve().then(()=>readPage(source.name,first,size)).then(data=>{
            check(validPage(data,size,source.channels),'Live PCM reader returned an invalid page');
            page.samples=new Float32Array(data);
          }).catch(()=>{failures++;pages.delete(name);}).finally(()=>{page.inflight=null;});
        }
        page.used=++touched;
        if(page.inflight)jobs.push(page.inflight);
      }
      return Promise.all(jobs).then(profile);
    }
    function reader(source,start,frames,loop,origin){
      let state={gap:false,gain:loop?ramp:0};
      const name=source.name;
      return (at,out)=>{
        const c=I.cursor(at,origin,start,frames,loop,pageSize,source.channels);
        const data=pages.get(key(source,c.index))?.samples;
        const next=!!pages.get(key(source,c.next))?.samples;
        const result=I.step(state,c,ramp,!!data,next,source,data?+data[c.left]:0,data?+data[c.right]:0);
        state=result.state;
        out[0]=num(result.left);out[1]=num(result.right);
        return result.event?{name,frame:c.frame,...(result.event===2&&{recovered:true})}:null;
      };
    }
    function voice(source,first){
      return {first,last:I.end(first,source.frames),read:reader(source,0,source.frames,false,first)};
    }
    function stemGroups(raw={}){
      check(record(raw)&&Object.keys(raw).length<=16,'Live score accepts up to 16 stem groups');
      const names=new Set();
      return Object.entries(raw).map(([name,group])=>{
        check(id(name)&&fields(group,['frames','phaseFrames','parts'])&&integer(group.frames,1,rate*3600)&&
          (group.phaseFrames===undefined||integer(group.phaseFrames,0,group.frames-1))&&record(group.parts)&&
          integer(Object.keys(group.parts).length,1,64),'Invalid live stem group '+name);
        const {frames,phaseFrames=0}=group;
        const parts=Object.entries(group.parts).map(([part,row])=>{
          check(id(part)&&!names.has(part)&&names.size<64&&fields(row,['stream','startFrame']),
            'Live stem parts need unique names (up to 64 parts)');
          const source=streams.get(row.stream),{startFrame:start=0}=row;
          check(source&&integer(start,0,source.frames-frames),'Live stem '+part+' needs a stream containing the full loop range');
          names.add(part);
          return {part,source,start,end:I.end(start,frames),read:reader(source,start,frames,true,0)};
        });
        return {name,frames,phaseFrames,parts,position:frame=>I.position(frame,phaseFrames,frames)};
      });
    }
    function prefetchStems(groups,frame,ahead,windows){
      for(const group of groups){
        const position=group.position(frame);
        for(const {source,start,end} of group.parts)
          windows.push({source,first:I.end(start,position),frames:I.end(ahead,ramp),active:true,loop:{start,end}});
      }
    }
    return {streams,prefetch,voice,profile,stemGroups,prefetchStems};
  }

  async function mix(value,scheduled,options,settings,gain,events){
    const {sampleRate,samples}=value,frames=samples.length/2;
    const pcm=open(sampleRate,options.streams,options.readPage,options.pageSize,options.maxPages);
    const groups=pcm.stemGroups(options.stemGroups),evidence=new Map();
    const cues=scheduled.cueDecisions.filter(r=>r.status==='played'&&pcm.streams.has(r.resource));
    if(!cues.length&&!groups.length)return evidence;
    const room=load('KIT.procedural.musicProduction.makeSessionRoom')(
      scheduled.performerSpec?.room??scheduled.compiled[scheduled.segments[settings.entry].source].room,sampleRate);
    const send=new Float32Array(samples.length),ramp=I.ramp(sampleRate),buffers=new Map(),block=2048;
    let allocated=0,work=0;
    async function read(source,first,count){
      const k=key(source,first),length=count*source.channels,cached=buffers.get(k);
      if(cached?.length>=length)return cached;
      check((allocated+=length)<=16e6,'Audio comparison exceeds its offline PCM cache budget');
      const data=new Float32Array(length);
      for(let at=0;at<count;at+=16384){
        const size=Math.min(16384,count-at),page=await options.readPage(source.name,first+at,size);
        check(validPage(page,size,source.channels),'Offline PCM reader returned an invalid page for '+source.name);
        data.set(page,at*source.channels);
      }
      buffers.set(k,data);
      return data;
    }
    function add(source,data,first,count,level,group,atGain){
      for(let i=I.skip(first);i<count;){
        const position=group?group.position(i):i;
        const size=Math.min(count-i,block,group?group.frames-position:count);
        const input=data.subarray(position*source.channels,(position+size)*source.channels);
        const levels=new Float64Array(size);
        if(atGain)for(let j=0;j<size;j++)levels[j]=atGain(i+j)??1;
        else levels.fill(level);
        const start=2*(first+i),stop=start+2*size;
        const bus={samples:samples.subarray(start,stop),send:send.subarray(start,stop)};
        const result=I.mix(bus,source,input,levels,i,ramp,!group);
        samples.set(result.samples,start);send.set(result.send,start);
        i+=size;
      }
    }
    const sample=sampleIndex(take(),sampleRate);
    for(const row of cues){
      const source=pcm.streams.get(row.resource),first=sample(row.time),strength=events[row.eventIndex].intent.data?.strength;
      const level=finite(strength,0,1)?strength:1,count=I.available(frames,first,source.frames);
      if(!level||count<=0){evidence.set(row.eventIndex,{status:level?'outside-window':'silent'});continue;}
      check((work+=count)<=48e6,'Audio comparison exceeds its offline PCM mixing budget');
      add(source,await read(source,0,count),first,count,level);
      evidence.set(row.eventIndex,{status:'played',sample:first,variants:[{resource:source.name,segment:null,
        source:null,assets:[source.name],sample:first}]});
    }
    for(const group of groups)for(const {part,source,start} of group.parts){
      check((work+=frames)<=48e6,'Audio comparison exceeds its offline PCM mixing budget');
      add(source,await read(source,start,group.frames),0,frames,1,group,gain.read(part));
    }
    for(let at=0;at<samples.length;at+=block){
      const dry=samples.subarray(at,at+block),wet=new Float64Array(dry.length);
      for(let j=0;j<dry.length;j+=2){
        const pair=room(send[at+j],send[at+j+1],false);
        wet[j]=pair[0];wet[j+1]=pair[1];
      }
      samples.set(I.room(dry,wet),at);
    }
    return evidence;
  }
  provide('KIT.procedural.musicLiveStreams.open',open,{partial:true});
  provide('KIT.procedural.musicComparisonPCM.mix',mix,{partial:true});
}
