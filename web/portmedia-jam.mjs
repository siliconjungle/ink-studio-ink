import {rackAPI} from './portmedia-rack.mjs';
import {copyJSON} from './portmedia-catalog.mjs';

const check=(v,message)=>{if(!v)throw new RangeError(message);};
const names=['audioRack.state','audioRack.render','audioRack.audition','resamplingJam.validate','resamplingJam.inspect',
  'resamplingJam.branch','resamplingJam.render','resamplingJam.audition'];
const ops=['audio.renderRack','audio.auditionRack','music.branchResamplingJam','music.renderResamplingJam','music.auditionResamplingJam'];
export const jamPaths=[...names,...ops.map(x=>'operations.'+x.replace('.','%2E')+'.run')];
export function installJam({kernels,load,T,plain,int,range,id,register}){
  const service=name=>load('KIT.procedural.mediaGraph.'+name);
  const rack=rackAPI({kernels,service,T,plain,id,int,range});
  const fields=(row,keys)=>plain(row)&&Object.keys(row).every(k=>keys.includes(k));
  const valid=x=>id(x)&&x===x.toLowerCase();
  const speed=x=>range(x,.25,4);
  const durationError='A jam performance can last up to 90 seconds';
  function project(source){
    check(fields(source,['format','version','id','kit','performance','racks','branches'])&&source.format==='ink-studio/resampling-jam'&&
      source.version===1&&valid(source.id)&&plain(source.kit)&&plain(source.racks??{})&&Object.keys(source.racks??{}).length<=16&&
      Object.keys(source.racks??{}).every(valid)&&Array.isArray(source.branches??[])&&(source.branches??[]).length<=64,
      'Invalid resampling jam project');
    const performance=service('padPattern.validate')(source.performance),rate=performance.options.sampleRate??48000;
    check(performance.options.duration===undefined||kernels().permitted(T.seconds(T.read(performance.options.duration))),durationError);
    const racks=source.racks??{},branches=source.branches??[],states=new Map(),keys=[null,undefined,...Object.keys(racks)];
    for(const definition of Object.values(racks))rack.state(definition);
    states.set('source',{id:'source',from:null,rack:null,speed:1,state:null});
    for(const row of branches){
      check(fields(row,['id','from','rack','speed','macros','bypass','label'])&&valid(row.id)&&!states.has(row.id)&&
        states.has(row.from??'source')&&(row.rack==null||valid(row.rack)&&Object.hasOwn(racks,row.rack))&&
        (row.speed===undefined||speed(row.speed))&&(row.bypass===undefined||typeof row.bypass==='boolean')&&
        (row.macros===undefined||plain(row.macros))&&(row.label===undefined||typeof row.label==='string'&&row.label.trim()&&row.label.length<=80),
        'A jam branch needs a unique ID, an earlier parent and valid playback or rack overrides');
      const from=row.from??'source',parent=states.get(from);
      const plan=kernels().inherit({speed:parent.speed,rack:keys.indexOf(parent.rack),bypass:parent.state?.bypass??false},
        {speed:row.speed??0,rack:keys.indexOf(row.rack),bypass:[undefined,false,true].indexOf(row.bypass),macros:row.macros!==undefined});
      check(!plan.invalid,'Choose a rack before setting its macros or bypass');
      const key=keys[plan.rack];
      const state=key===null?null:rack.state(racks[key],{bypass:plan.bypass,macros:{...(plan.reuse&&parent.state.macros),...row.macros}});
      states.set(row.id,{id:row.id,from,rack:key,speed:plan.speed,state,...(row.label&&{label:row.label})});
    }
    const value=copyJSON(plain,{...source,performance,racks,branches});
    check(JSON.stringify(value).length<=4e6,'Jam project exceeds its JSON budget');
    return {value,states,rate};
  }
  function branch(source,request){
    const {value}=project(source);
    check(fields(request,['branches','sweep'])&&(request.branches===undefined||Array.isArray(request.branches)&&request.branches.length<=64),
      'Supply named jam branches or a macro sweep');
    const additions=[...(request.branches??[])],s=request.sweep;
    if(s!==undefined){
      const current=project({...value,branches:[...value.branches,...additions]});
      check(fields(s,['from','prefix','axes'])&&current.states.has(s.from??'source')&&valid(s.prefix)&&
        Array.isArray(s.axes)&&int(s.axes.length,1,3),'A jam sweep needs a parent, prefix and one to three axes');
      const from=s.from??'source',state=current.states.get(from).state,keys=[''],seen=new Set();
      const axes=Array.from(s.axes,axis=>{
        const key=axis?.control,macro=typeof key==='string'&&key.startsWith('macros.')&&key.slice(7),tune=key==='speed';
        check(fields(axis,['control','values'])&&!seen.has(key)&&(tune||macro&&state&&Object.hasOwn(state.macros,macro))&&
          Array.isArray(axis.values)&&int(axis.values.length,2,8)&&Array.from(axis.values).every(tune?speed:x=>range(x,0,1))&&
          new Set(axis.values).size===axis.values.length,'Invalid, repeated or unavailable jam sweep control');
        seen.add(key);
        return {key:tune?0:keys.push(macro)-1,values:axis.values};
      });
      const sweep=kernels().sweep(axes,current.value.branches.length);
      check(sweep.length,'Jam sweep exceeds its branch budget');
      for(const {index,speed,knobs} of sweep){
        const macros=Object.fromEntries(knobs.map(x=>[keys[x.key],x.value]));
        additions.push({id:s.prefix+'-'+String(index).padStart(2,'0'),from,...(speed&&{speed}),...(knobs.length&&{macros})});
      }
    }
    check(additions.length,'Add at least one jam branch');
    const result=project({...value,branches:[...value.branches,...additions]});
    return {value:result.value,added:additions.map(x=>result.states.get(x.id))};
  }
  function player({value,states,rate},assets,span={}){
    check(plain(assets),'A jam needs named PCM assets');
    const {kit,performance:{events,options}}=value;
    const render=service('sampleKit.render');
    const baseline=render(kit,assets,events,{...options,stems:false});
    const frames=baseline.value.samples.length/baseline.value.channels;
    check(kernels().valid_duration(frames,rate),durationError);
    const clock=baseline.report.events.map(({id,pad,at,noteOff})=>({id,pad,at,...(noteOff!==undefined&&{noteOff})}));
    const cache=new Map([[1,baseline.value]]);
    check(fields(span,['firstSample','endSample']),'Invalid jam sample range');
    const {firstSample=0,endSample=frames}=span;
    check(int(firstSample,0,frames-1)&&int(endSample,firstSample+1,frames),'Jam range is outside its phrase clock');
    function crop(pcm){
      const bounds=kernels().crop(firstSample,endSample,pcm.channels);
      return {...pcm,samples:pcm.samples.subarray(...bounds)};
    }
    function play(key){
      const row=states.get(key);
      check(row,'Unknown jam branch '+key);
      if(!cache.has(row.speed)){
        const tune=kernels().transpose(row.speed,events.map(e=>e.play?.tune??0));
        if(tune.issue)throw new RangeError('Jam speed and authored tuning exceed the playable cents range on '+events[tune.issue-1].id);
        const pitched=events.map((e,i)=>({...e,play:{...e.play,tune:tune.values[i]}}));
        cache.set(row.speed,render(kit,assets,pitched,{...options,stems:false,duration:{numerator:frames,denominator:rate}}).value);
      }
      const dry=cache.get(row.speed);
      if(!kernels().wet(row.rack!==null,row.state?.bypass??false))return {dry,value:dry,branch:row};
      const wet=rack.render(value.racks[row.rack],{...assets,main:dry},row.state,
        {sampleRate:rate,map:options.map,end:{samples:frames},tail:'cut',meter:false});
      return {dry,value:wet.value,branch:row,rack:wet.report};
    }
    return {play,crop,frames,clock,firstSample,endSample};
  }
  function render(source,assets,options={}){
    check(fields(options,['branch','range']),'Invalid jam render options');
    const model=project(source),p=player(model,assets,options.range);
    const take=p.play(options.branch??'source');
    return {value:p.crop(take.value),dry:p.crop(take.dry),report:{frames:p.frames,sampleRate:model.rate,
      firstSample:p.firstSample,endSample:p.endSample,branch:take.branch,events:p.clock,...(take.rack!==undefined&&{rack:take.rack})}};
  }
  function audition(source,assets,options={}){
    check(fields(options,['branches','range','levels'])&&Array.isArray(options.branches)&&int(options.branches.length,1,32)&&
      new Set(options.branches).size===options.branches.length&&fields(options.levels??{},['targetRmsDb','peakDb','gapSeconds','maxGainDb']),
      'Invalid jam audition options');
    const model=project(source);
    check(options.branches.every(k=>model.states.has(k)),'A jam audition needs existing branch IDs');
    const p=player(model,assets,options.range);
    check(kernels().valid_audition(p.firstSample,p.endSample,model.rate,p.frames,options.branches.length),
      'Jam audition exceeds its render budget. Shorten the phrase or audition fewer branches');
    const branches=[],clips=options.branches.map(id=>{
      const take=p.play(id),cut=p.crop(take.value);
      branches.push(take.branch);
      return {id,value:{...cut,samples:cut.samples.slice()}};
    });
    const {value,report}=service('gestureBank.audition')(clips,{...options.levels,sampleRate:model.rate});
    return {value,report:{...report,frames:p.frames,firstSample:p.firstSample,endSample:p.endSample,branches,events:p.clock}};
  }
  const implementations=[rack.state,rack.render,rack.audition,x=>project(x).value,x=>[...project(x).states.values()],branch,render,audition,
    ({source,sources,state,options})=>rack.render(source,sources,state,options),
    ({source,sources,state,options})=>rack.audition(source,sources,state,options),
    ({source,request})=>branch(source,request),({source,assets,options})=>render(source,assets,options),
    ({source,assets,options})=>audition(source,assets,options)];
  jamPaths.forEach((path,i)=>register(path,implementations[i],path!=='audioRack.state'));
}
