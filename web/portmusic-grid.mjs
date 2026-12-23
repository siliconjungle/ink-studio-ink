import {numberValue as num} from './numeric-values.mjs';

export function installGrid(I,provide){
  const register=(group,methods)=>{
    for(const [key,fn] of Object.entries(methods))provide('KIT.procedural.music'+group+'.'+key,fn);
  };
  function subtract({from,to},blocks){
    return I.subtract(from,to,Array.from(blocks,row=>({from:row.from,to:row.to})));
  }
  const inEdit=(ctx,beat)=>ctx.windows.some(row=>I.inside(beat,row.from,row.to));
  register('ArrangementLocks',{subtract,inEdit});

  function sample(points,time){
    if(time<=points[0][0])return points[0][1];
    return num(I.sample(points.map(p=>p[0]),points.map(p=>p[1]),time));
  }
  function phraseAt(all,beat){
    const row=all[I.phrase(all.map(r=>r.raw.from),beat)-1];
    return row&&I.sounding(beat,row.raw.to)?row:null;
  }
  register('PhrasePerformance',{sample,at:phraseAt});

  function at(row,frame){
    if(!row)return 1;
    if(frame>=row.endFrame)return row.target;
    return num(I.gain(+row.from,+row.target,+row.startFrame,+row.endFrame,frame));
  }
  function curves(initial,factors){
    const parts=new Map();
    function lane(part,factor=null){
      if(!parts.has(part))parts.set(part,new Map());
      const lanes=parts.get(part);
      if(!lanes.has(factor))lanes.set(factor,[]);
      return lanes.get(factor);
    }
    function append(part,factor,row){lane(part,factor).push(row);}
    function seed(part,factor,target){append(part,factor,{from:target,target,startFrame:0,endFrame:0});}
    for(const [part,v] of Object.entries(initial))seed(part,null,v);
    for(const [part,group] of Object.entries(factors))
      for(const [factor,v] of Object.entries(group))seed(part,factor,v);
    function start(part,factor,target,startFrame,endFrame){
      const row={from:at(lane(part,factor).at(-1),startFrame),target,startFrame,endFrame};
      append(part,factor,row);
      return row;
    }
    function read(part){
      const lanes=parts.get(part);
      if(!lanes)return;
      // Readers capture the current set of lanes, but see later appends to each lane.
      const readers=Array.from(lanes.values(),rows=>{
        let i=0;
        return frame=>{
          while(i>0&&rows[i].startFrame>frame)i--;
          while(i+1<rows.length&&rows[i+1].startFrame<=frame)i++;
          return rows[i]?.startFrame<=frame?at(rows[i],frame):1;
        };
      });
      return frame=>readers.reduce((gain,read)=>num(I.multiply(gain,read(frame))),1);
    }
    return {append,start,read};
  }
  register('LayerGain',{at,curves});

  function tailLimit(rows,release,end){
    if(end<=release)return null;
    for(const row of rows){
      if(row.endTime<=release)continue;
      if(row.startTime>=end)break;
      const stop=num(I.stop(release,row.startTime,row.seconds));
      if(stop<end)return {stop,fade:row.fadeSeconds};
    }
    return null;
  }
  register('CueMap',{tailLimit});
  function grooveAt(profile,beat){
    const {timing,accent}=I.groove(beat,profile.step,profile.timing.length,profile.accents.length);
    return {delay:num(I.delay(profile.offset,+profile.timing[num(timing)])),accent:profile.accents[num(accent)]};
  }
  const onset=note=>note.start??note.time;
  function applyChokes(tracks,events){
    const groups=new Map();
    for(const [name,track] of Object.entries(tracks)){
      const group=track.mix.choke;
      if(!group)continue;
      if(!groups.has(group))groups.set(group,[]);
      groups.get(group).push(...events[name]);
    }
    for(const rows of groups.values()){
      rows.sort((a,b)=>onset(a)-onset(b));
      let next=Infinity;
      for(let i=rows.length-2;i>=0;i--){
        next=num(I.next_choke(onset(rows[i]),onset(rows[i+1]),next));
        if(next!==Infinity)rows[i].choke=num(I.choke(rows[i].choke??next,next));
      }
    }
  }
  function prepareVoice(track,note,gateEnd,sampleRate,tails){
    const start=onset(note);
    const gate=I.gate(start,note.time,note.gate,gateEnd,sampleRate,note.clipEnd!==undefined,note.start!==undefined);
    const first=num(gate.first),held=num(gate.duration);
    const cropped=note.performance?.release&&gate.cropped;
    const sound=track.play.prepare(cropped?{...note,suppressRelease:true}:note,sampleRate,held);
    const {attackFade=0,releaseLimit=Infinity}=note.play??{};
    let shortened,endTime,last,releaseFade;
    function bounds(duration,noteGate,notatedEnd){
      const b=I.bounds(start,duration,note.choke??Infinity,noteGate,releaseLimit);
      const limited=num(b.limited);
      shortened=tails?.length?tailLimit(tails,notatedEnd,limited):null;
      endTime=shortened?.stop??limited;
      releaseFade=num(I.release_fade(num(b.natural),limited,endTime,releaseLimit));
      last=num(I.end_frame(endTime,sampleRate));
    }
    bounds(sound.duration,held,note.time+note.gate);
    function extend(until){
      const end=num(I.seconds(until,sampleRate));
      if(I.past(end,note.choke??Infinity,note.clipEnd??Infinity))return null;
      const nextGate=num(I.extend(end,note.start===undefined?note.time:start));
      const duration=sound.extendGate(nextGate);
      if(duration===null)return null;
      bounds(duration,nextGate,end);
      return last;
    }
    const gain=note.renderGain??1,entry=note.renderFade;
    function read(at,out){
      if(at<first||at>=last){out[0]=out[1]=0;return;}
      const kind=shortened?2:note.choke!==endTime?0:note.chokeFade?2:1;
      const f=I.frame(at,first,sampleRate,start,endTime,{kind,span:shortened?.fade??note.chokeFade??0,
        gain,entry:!!entry,at:entry?.at??0,duration:entry?.duration??0,attack:attackFade,release:releaseFade});
      const channel=c=>num(I.render(sound.signal(num(f.t),num(f.index),c),f));
      out[0]=channel(0);
      out[1]=sound.stereo?channel(1):out[0];
    }
    return {first,last,asset:sound.asset,read,
      ...(sound.extendGate&&!note.performance?.release&&!tails?.length&&{extend}),
      write(data,from,to){
        const out=[0,0];
        for(let at=first;at<Math.min(last,to);at++){
          read(at,out);
          data[2*(at-from)]+=out[0];
          data[2*(at-from)+1]+=out[1];
        }
      }};
  }
  const production={grooveAt,applyChokes,prepareVoice};
  register('Production',production);
  for(const [name,fn] of Object.entries(production))provide('KIT.music.production.'+name,fn);
}
