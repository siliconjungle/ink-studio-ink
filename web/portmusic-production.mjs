import {mediaTimecode} from './portmedia-time.mjs';

const block=1024;
const check=(ok,msg)=>{if(!ok)throw new RangeError(msg);};
const finite=(x,a,b)=>Number.isFinite(x)&&x>=a&&x<=b;
const record=v=>v&&[Object.prototype,null].includes(Object.getPrototypeOf(v));
const slice=(v,start,end)=>Array.from(v.subarray(start,end));
const shape=(row,value)=>({from:row?.fadeFrom??row?.startTime??0,to:row?.fadeTo??row?.endTime??0,
  fade:row?.fadeSeconds??0,value});
const buffer=(sampleRate,samples)=>({sampleRate,channels:2,samples});

export function installProduction(I,provide,load){
  const T=mediaTimecode(I);
  const music=k=>load('KIT.procedural.music'+k);
  function open(musicScore,name,rate,{end=musicScore.end,withEcho=false,layer=1}={}){
    const track=musicScore.tracks[name],local=musicScore.cue?.perTrack[name],desk=track.mix;
    const d=I.desk(desk.gain,musicScore.gain,layer,desk.pan,desk.send,desk.lowpass,desk.highpass,rate,
      desk.duck?.depth??0,desk.duck?.release??0);
    const automate=()=>music('Gestures.automate')(track.gestures,
      {gain:0,pan:desk.pan,cutoff:desk.lowpass,echo:track.echo?.send??0},rate);
    const tape=()=>music('Gestures.tapeEcho')(track.echo,rate);
    let automation=automate(),echo=withEcho?tape():null;
    let cut,room,level,eq,depth,hit;
    function reset(){
      const cursor=music('CueMap.cursor');
      cut=cursor(local?.cuts??[]);
      room=cursor(local?.room??[]);
      level=cursor(local?.level??[]);
      eq=music('CueMap.equalizer')(local?.eq??[],rate);
      depth=cursor(local?.depth??[]);
      hit=0;
    }
    reset();
    let filters=I.clear();
    const state={cutting:false,depthRow:null,farL:0,farR:0,farCutoff:1};
    const anchors=desk.duck&&musicScore.events[desk.duck.from].filter(n=>n.time<end);
    const strip={
      roomAutomation:!!(room||depth),echoAutomation:!!(track.echo&&automation),
      snapshot:()=>({state:{...filters,...state},eq:eq?.snapshot(),automation:automation?.snapshot()}),
      restore(snapshot){
        const {lowL,lowR,highL,highR,...rest}=snapshot.state;
        filters={lowL,lowR,highL,highR};
        Object.assign(state,rest);
        eq?.restore(snapshot.eq);
        automation?.restore(snapshot.automation);
      },
      resetClock(){reset();automation=automate();state.depthRow=null;},
      tick(l,r,i,out,time=I.time(i,rate),liveAnchor=undefined){
        if(cut?.(time)){
          if(!state.cutting){
            state.cutting=true;
            filters=I.clear();
            eq?.reset();
            state.depthRow=null;
            if(withEcho)echo=tape();
          }
          out[0]=out[1]=out[2]=out[3]=0;
          return;
        }
        state.cutting=false;
        const settings=automation?.(time),ride=level?.(time);
        let anchor=liveAnchor,clock=I.time(i,rate);
        if(liveAnchor===undefined&&anchors?.length){
          while(hit+1<anchors.length&&anchors[hit+1].time<=time)hit++;
          anchor=anchors[hit];clock=time;
        }
        const step=I.tick(d,filters,l,r,time,shape(ride,ride?.gainDb??0),
          {gain:settings?.gain??0,pan:settings?.pan??0,cutoff:settings?.cutoff??0,active:!!settings},
          {active:!!anchor,time:anchor?.time??0,velocity:anchor?.velocity??0,clock});
        filters=step.filters;
        const shaped=eq?.tick(step.l,step.r,i,time);
        const space=depth?.(time),filter=space?.cutoffHz!==undefined,init=filter&&state.depthRow!==space.startTime;
        const stage=I.space(rate,shaped?.[0]??step.l,shaped?.[1]??step.r,state.farL,state.farR,state.farCutoff,
          time,shape(space,space?.cutoffHz??0),!!space,filter,init);
        if(init)state.depthRow=space.startTime;
        state.farL=stage.farL;state.farR=stage.farR;state.farCutoff=stage.farCutoff;
        const amount=settings?.echo??track.echo?.send??0;
        const wet=echo?.(i,stage.l,stage.r,amount),span=room?.(time);
        const result=I.output(d,stage,time,{active:!!span,from:span?.startTime??0,to:span?.endTime??0,
          a:span?.send[0]??0,b:span?.send[1]??0},wet?.[0]??0,wet?.[1]??0,!!echo,space?.send!==undefined,space?.send??0);
        out[0]=result.l;out[1]=result.r;out[2]=result.send;out[3]=amount;
      }
    };
    // Strip callbacks are needed only on automated lanes. Process plain
    // stereo lanes in one Ink call per block with continuous filter memory.
    function process(data,first,last){
      if(!cut&&!room&&!level&&!eq&&!depth&&!automation&&!echo&&!anchors?.length){
        const result=I.process(d,filters,slice(data,2*first,2*last));
        filters=result.filters;
        return result.samples;
      }
      const rows=[],out=[0,0,0,0];
      for(let i=first;i<last;i++){
        strip.tick(data[i*2],data[i*2+1],i,out);
        rows.push(...out);
      }
      return rows;
    }
    return {strip,process};
  }
  function scoreStrip(score,name,rate,options={}){return open(score,name,rate,options).strip;}
  function renderCompiled(score,options={},sessionSource=false,performanceEnd,observeVoice){
    check(record(options)&&Object.keys(options).every(k=>['start','end','sampleRate','stems','tail','layers'].includes(k)),
      'Invalid production render options');
    const {start:beginPoint=0,end:endPoint=score.end,sampleRate:rate=48000,stems=false,tail=0,layers={}}=options;
    const start=T.seconds(T.read(beginPoint)),end=T.seconds(T.read(endPoint));
    check(finite(start,0,score.end)&&finite(end,start,score.end)&&end>start&&Number.isSafeInteger(rate)&&
      finite(rate,8000,96000)&&typeof stems==='boolean'&&finite(tail,0,8),'Invalid production export range');
    const sample=t=>T.index(T.roundDown(T.mul(T.read(t),[BigInt(rate),1n])));
    const begin=sample(beginPoint),stop=sample(tail?end+tail:endPoint),names=Object.keys(score.tracks);
    const gateEnd=performanceEnd??end;
    check(record(layers)&&Object.entries(layers).every(([name,gain])=>names.includes(name)&&finite(gain,0,1)),
      'Invalid production layer levels');
    const plan=I.plan(begin,stop,names.length,!!sessionSource,stems);
    check(plan.valid,'Production exceeds its sample budget');
    const n=plan.size,buffers={},mix=sessionSource?null:new Float32Array(n*2),feed=sessionSource?null:new Float32Array(stop*2);
    const data=new Float32Array(stop*2),instruments={};
    const fade=tail?0:score.arrangement.score.endFade??.09;
    const onset=e=>e.start??e.time;
    const prepare=music('Production.prepareVoice');
    for(const name of names){
      const track=score.tracks[name],tails=score.cue?.perTrack[name]?.tail;
      data.fill(0);
      const events=track.performance?score.events[name].slice().sort((a,b)=>onset(a)-onset(b)):score.events[name];
      if(track.external){
        const external=music('Clap.render')(score,track.external,events,{end,gateEnd,stop,sampleRate:rate,tails});
        data.set(external.pcm);instruments[name]=external.info;
      }else for(const note of events){
        if(onset(note)>=end)break;
        const voice=prepare(track,note,gateEnd,rate,tails);
        if(voice.first>=stop)break;
        if(observeVoice&&note.velocity&&track.mix.gain&&layers[name]!==0){
          const region=I.region(begin,stop,voice.first,voice.last);
          if(region.active)observeVoice(region.first,region.last,voice.asset);
        }
        voice.write(data,0,stop);
      }
      const {strip,process}=open(score,name,rate,{end,withEcho:!sessionSource,layer:layers[name]??1});
      const dry=stems?new Float32Array(2*n):null;
      const roomLevel=sessionSource&&strip.roomAutomation?new Float32Array(n):null;
      const echoLevel=sessionSource&&strip.echoAutomation?new Float32Array(n):null;
      for(let i=0;i<stop;){
        const last=Math.min(i+block,i<begin?begin:stop);
        const active=!sessionSource&&i>=begin;
        const offset=2*(i-begin);
        const row=I.lane(process(data,i,last),active?slice(mix,offset,2*(last-begin)):[],
          sessionSource?[]:slice(feed,2*i,2*last),i,rate,score.end,fade,!!sessionSource);
        if(sessionSource){
          if(!dry)throw new TypeError("Cannot set properties of null (setting '0')");
          if(i<n){
            dry.set(row.dry.slice(0,2*(n-i)),2*i);
            roomLevel?.set(row.room.slice(0,n-i),i);echoLevel?.set(row.echo.slice(0,n-i),i);
          }
        }else{
          feed.set(row.feed,2*i);
          if(active){mix.set(row.mix,offset);dry?.set(row.dry,offset);}
        }
        i=last;
      }
      if(sessionSource)return {dry:buffer(rate,dry),roomLevel,echoLevel};
      if(dry)buffers[name]=buffer(rate,dry);
    }
    const wet=stems?new Float32Array(n*2):null;
    const {size,decay,gain,damping}=score.room,room=I.room(size,decay,gain,damping,rate);
    const cut=music('CueMap.cursor')(score.cue?.roomCuts??[]);
    let state={left:0,right:0,history:0},metrics={peak:0,clipped:0,power:0};
    for(let i=0;i<stop;){
      const last=Math.min(i+block,i<begin?begin:stop);
      const taps=room.taps.filter(t=>last>t.samples).map(t=>{
        const first=Math.max(0,i-t.samples);
        return {...t,pad:Math.max(0,t.samples-i),values:slice(feed,2*first,2*(last-t.samples))};
      });
      const cuts=Array.from({length:last-i},(_,j)=>!!cut?.(I.time(i+j,rate)));
      const result=I.wet(taps,room.smooth,state,cuts);
      state=result.state;
      if(i>=begin){
        const from=2*(i-begin),to=2*(last-begin);
        const out=I.finish(slice(mix,from,to),result.samples,i,rate,score.end,fade);
        mix.set(out.mix,from);wet?.set(out.room,from);
        if(stems&&fade)for(const key of names){
          const samples=buffers[key].samples;
          samples.set(I.fade_stem(slice(samples,from,to),out.fades),from);
        }
        metrics=I.meters(slice(mix,from,to),metrics);
      }
      i=last;
    }
    if(wet)buffers.room=buffer(rate,wet);
    const {peak,clipped,power}=metrics;
    return {value:buffer(rate,mix),stems:buffers,report:{sampleRate:rate,firstSample:begin,endSample:stop,peak,
      rms:I.rms(power,n),clipped,...(Object.keys(instruments).length&&{instruments})}};
  }
  function render(source,assets,options,host){
    return renderCompiled(music('Production.compile')(source,assets,host),options);
  }
  function renderSessionSource(score,lane,sampleRate){
    return renderCompiled({...score,tracks:{[lane]:score.tracks[lane]}},{sampleRate,stems:true},true);
  }
  function mapGroove(source,map,assets){
    const clone=load('KIT.procedural.data.clone');
    const production={...source,grooveMap:clone(map)},compile=music('Production.compile');
    const after=compile(production,assets),{grooveMap,...plain}=source,before=compile(plain,assets);
    const tracks=Object.fromEntries(Object.entries(after.events).map(([name,notes])=>{
      const groups=new Map();
      function pack(rows,key){
        for(const e of rows){
          const id=JSON.stringify([e.beat,e.midi,e.voice??0]);
          if(!groups.has(id))groups.set(id,{before:[],after:[]});
          groups.get(id)[key].push({time:e.time,velocity:e.velocity,gate:e.gate});
        }
      }
      pack(before.events[name],'before');pack(notes,'after');
      const stats=I.groove([...groups.values()],before.events[name].length,notes.length);
      return [name,{notes:notes.length,...stats,maxShiftSeconds:Number(stats.maxShiftSeconds.toFixed(9))}];
    }));
    return {production:load('KIT.procedural.data.freeze')(clone(production)),report:{
      id:map.template?.id??after.ensemble.id,anchors:map.anchors??[],links:map.links??[],tracks,
      ...(after.ensemble&&{ensemble:after.ensemble})}};
  }
  for(const base of ['KIT.music.production','KIT.procedural.musicProduction'])
    for(const [key,fn] of Object.entries({scoreStrip,renderCompiled,render,renderSessionSource,mapGroove}))
      provide(base+'.'+key,fn,{partial:true});
}
