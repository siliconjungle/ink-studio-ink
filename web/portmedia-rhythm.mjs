import {rhythmOperations,palettes} from './portmedia-rhythm-ops.mjs';
import {copyJSON} from './portmedia-catalog.mjs';
import {grooveAPI} from './portmedia-groove.mjs';
import {projectionAPI} from './portmedia-projection.mjs';
import {compositionAPI} from './portmedia-composition.mjs';

const units=s=>Array.from({length:s.length},(_,i)=>s.charCodeAt(i));
const check=(ok,message)=>{if(!ok)throw new RangeError(message);};
const onlyKeys=(row,keys)=>Object.keys(row).every(k=>keys.includes(k));
const triggers=['pad','note','velocity','articulation','play'];
const eventFields=['id','time','duration','until',...triggers];
const integer=n=>[BigInt(n),1n];
const zero=integer(0);
const unique=rows=>check(new Set(rows.map(r=>r.id)).size===rows.length,'Pad IDs must be unique');
function list(rows,max,name){
  check(Array.isArray(rows)&&rows.length<=max,'Invalid '+name+' list');
  return rows;
}
function symbols(){
  const map=new Map(),names=[undefined];
  return {names,key(value){
    if(value===undefined)return 0;
    if(!map.has(value)){map.set(value,names.length);names.push(value);}
    return map.get(value);
  }};
}
export function installRhythm({kernels,load,original,register,plain,id,int,range,T,midi,stepsFor,bank,events,audio}){
  const fields=(row,keys)=>plain(row)&&onlyKeys(row,keys);
  const service=path=>(load??original)('KIT.procedural.'+path);
  const compile=map=>service('musicTiming.compile')(map);
  const freeze=value=>original('KIT.procedural.data.freeze')(value);
  const publish=value=>freeze(copyJSON(plain,value));
  const encode=([n,d])=>d===1n?T.index(n):{numerator:T.index(n),denominator:T.index(d)};
  function rational(raw,lo,hi,label){
    const value=T.read(raw);
    check(range(T.seconds(value),lo,hi),'Invalid '+label);
    return value;
  }
  function trigger(row){
    check((row.pad===undefined?row.note!==undefined:id(row.pad))&&(row.articulation===undefined||id(row.articulation))&&
      (row.velocity===undefined||range(row.velocity,0,1)),'Invalid pad trigger');
    if(row.note!==undefined)midi(row.note);
    const {play:p={}}=row;
    const ok=(key,test)=>p[key]===undefined||test(p[key]);
    check(fields(p,['sample','layer','startSample','tune','filter','gate','pan','sends'])&&ok('sample',id)&&ok('layer',id)&&
      (p.layer===undefined||p.sample!==undefined)&&ok('startSample',n=>int(n,0,32e6))&&ok('tune',n=>range(n,-4800,4800))&&
      ok('gate',v=>v===true)&&ok('pan',n=>range(n,-1,1))&&ok('filter',f=>fields(f,['type','hz'])&&
      ['lowpass','highpass'].includes(f.type)&&range(f.hz,20,24000))&&ok('sends',o=>plain(o)&&Object.keys(o).length<=12&&
      Object.entries(o).every(([k,x])=>id(k)&&range(x,0,1))),'Invalid per-hit sample, offset, tuning, filter, gate, pan or send');
    return p;
  }
  function performance(rows,options={}){
    check(fields(options,['sampleRate','duration','stems','map'])&&(options.sampleRate===undefined||int(options.sampleRate,8000,96000))&&
      (options.stems===undefined||typeof options.stems==='boolean'),'Invalid pad render options');
    if(options.duration!==undefined)check(T.compare(rational(options.duration,0,3600,'performance duration'),zero)>0,
      'Performance duration must be positive');
    const clock=compile(options.map);
    const point=x=>plain(x)&&['beat','bar','phrase'].some(k=>Object.hasOwn(x,k))?clock.resolve(x):T.read(x);
    const items=Array.from(list(rows,24576,'pad event'),row=>{
      check(fields(row,eventFields)&&id(row.id)&&(row.duration===undefined||row.until===undefined),
        'Editable pad events need a unique ID, a time and at most one gate endpoint');
      const play=trigger(row),start=point(row.time);
      check(range(T.seconds(start),0,3600),'Pad event is outside the time range');
      const end=row.until!==undefined?point(row.until):row.duration!==undefined?T.add(start,T.read(row.duration)):null;
      if(end)check(T.compare(end,start)>0&&range(T.seconds(T.sub(end,start)),0,120),'Invalid pad event gate');
      else check(!play.gate,'A per-hit gate needs a duration or until');
      return {row,start};
    });
    unique(items.map(x=>x.row));
    items.sort((a,b)=>T.compare(a.start,b.start));
    return publish({events:items.map(x=>x.row),options});
  }
  function validate(source){
    check(fields(source,['events','options']),'Expected an editable pad performance');
    return performance(source.events,source.options);
  }
  function capture(input,routes,options={}){
    const keys=['duration',...triggers];
    check(plain(routes)&&Object.keys(routes).length<=64&&Object.entries(routes).every(([k,x])=>id(k)&&fields(x,keys)&&trigger(x)),
      'Pad capture needs named input channel routes');
    const tape=events.recording(input),table=symbols();
    const selected=kernels().capture(tape.events.map(x=>({pulse:x.kind==='pulse',route:Object.hasOwn(routes,x.channel)?table.key(x.channel):0,
      enabled:x.value!==false})));
    return performance(selected.map(i=>{
      const {channel,value,timecode,time}=tape.events[i],route=routes[channel];
      const controls=value===true?{}:typeof value==='number'?{velocity:value}:value;
      check(fields(controls,keys)&&controls.pad===undefined,'A pad pulse needs velocity, true or a record of hit controls');
      return {id:'pulse-'+i,...route,...controls,time:timecode??time,
        ...(route.play||controls.play?{play:{...route.play,...controls.play}}:{})};
    }),options);
  }
  function edit(source,edits){
    const base=validate(source),table=symbols(),rows=[];
    const initial=base.events.map(row=>{const key=table.key(row.id);rows[key]=row;return key;});
    const actions=Array.from(list(edits,8192,'pad edit'),op=>{
      if(op?.op==='add')return {id:table.key(op.event?.id),action:1,valid:fields(op,['op','event'])&&id(op.event?.id)};
      const key=id(op?.id)?table.key(op.id):0;
      if(op?.op==='delete')return {id:key,action:2,valid:fields(op,['op','id'])};
      const valid=op?.op==='set'&&fields(op,['op','id','changes'])&&fields(op.changes,eventFields.slice(1));
      return {id:key,action:valid&&op.changes.play!=null&&!plain(op.changes.play)?4:3,valid};
    });
    const result=kernels().edit(initial,actions,table.names.length);
    check(!result.issue,['','Invalid pad event to add','Unknown pad event to edit','Invalid pad edit','Per-hit changes need a record'][result.issue]);
    // Materialize open record fields only after the complete transition
    // sequence and final order have been accepted by Ink.
    for(const {key,op:i,replace} of result.writes){
      const op=edits[i];
      if(replace)rows[key]=op.event;
      else{
        const row={...rows[key]};
        for(const [k,v] of Object.entries(op.changes)){
          if(v===null)delete row[k];
          else if(k==='play'){
            row.play={...row.play,...v};
            for(const name of Object.keys(v))if(v[name]===null)delete row.play[name];
          }else row[k]=v;
        }
        rows[key]=row;
      }
    }
    return performance(result.rows.map(i=>rows[i]),base.options);
  }
  function perform(source,settings={}){
    check(fields(source,['id','length','seed','steps','fills'])&&id(source.id)&&
      fields(settings,['cycles','startBeat','seed','fills','render']),'Invalid pad pattern or run settings');
    const {cycles=1,startBeat=0,seed=source.seed??0,fills:placements=[],render={}}=settings;
    check(int(cycles,1,512)&&int(seed,-2147483648,2147483647),'Invalid pad cycle count or seed');
    const length=rational(source.length,0,64,'pattern length'),origin=rational(startBeat,0,32768,'pattern start beat');
    check(T.compare(length,zero)>0,'Pattern length must be positive');
    const authored=[],points=[];
    const rank=t=>{points.push(t);return t;};
    function steps(rows,from,to,main=false){
      return Array.from(list(rows,1024,'pad step'),row=>{
        check(fields(row,['id','beat','gate','offset','when','roll',...triggers])&&id(row.id)&&row.id.length<=32,
          'A pattern step needs a short ID and a beat');
        const {id:name,beat,gate,offset=0,when={},roll={},...hit}=row;
        const play=trigger(hit),at=rational(beat,0,64,'step beat'),lag=rational(offset,-.25,.25,'step offset');
        const span=gate===undefined?null:rational(gate,0,64,'gate in beats');
        check(span?T.compare(span,zero)>0:!play.gate,'A pattern gate must cover a positive beat range');
        check(fields(roll,['count','spacing','velocity','tune']),'Invalid pad roll');
        const {count=1,spacing=.125,velocity=[1,1],tune=[0,0]}=roll;
        const pair=(v,a,b)=>Array.isArray(v)&&v.length===2&&Array.from(v).every(x=>range(x,a,b));
        check(int(count,1,32)&&pair(velocity,0,2)&&pair(tune,-4800,4800),'Invalid pad roll subdivision or ramp');
        const step=rational(spacing,0,16,'roll spacing');
        check(T.compare(step,zero)>0,'Roll spacing must be positive');
        const last=T.add(at,T.mul(step,integer(count-1)));
        check(T.compare(at,from)>=0&&T.compare(last,to)<0,'Pad step or roll exceeds its pattern or fill window');
        check(fields(when,['every','phase','chance','fill']),'Invalid pad condition');
        const {every=1,phase=0,chance=1,fill}=when;
        check(int(every,1,512)&&int(phase,0,every-1)&&range(chance,0,1)&&(fill===undefined||typeof fill==='boolean'),
          'Invalid pad cycle, chance or fill condition');
        const index=authored.push({id:name,lag,span,hit,at,step})-1;
        // Only main steps can be suppressed by a replacement fill.
        const local=main?Array.from({length:count},(_,i)=>rank(T.add(at,T.mul(step,integer(i))))):null;
        return {index,suffix:units(','+JSON.stringify(name)+']'),every,phase,chance,fill:fill===undefined?0:fill?2:1,
          ranks:local,count,velocity:hit.velocity??.8,tune:play.tune??0,v0:velocity[0],v1:velocity[1],t0:tune[0],t1:tune[1]};
      });
    }
    const main=steps(source.steps,zero,length,true);
    const fills=Array.from(list(source.fills??[],64,'pad fill'),row=>{
      check(fields(row,['id','from','to','mode','steps'])&&id(row.id)&&['replace','add'].includes(row.mode??'replace'),'Invalid pad fill');
      const from=rank(rational(row.from,0,64,'fill start')),to=rank(rational(row.to,0,64,'fill end'));
      check(T.compare(from,to)<0&&T.compare(to,length)<=0,'Fill window must be inside the pattern');
      return {id:row.id,from,to,replace:(row.mode??'replace')==='replace',steps:steps(row.steps,from,to)};
    });
    unique(fills);unique(authored);
    const byCycle=new Map(),ids=new Map(fills.map((x,i)=>[x.id,i+1]));
    for(const x of list(placements,cycles,'fill placement')){
      check(fields(x,['cycle','id'])&&int(x.cycle,0,cycles-1)&&ids.has(x.id)&&!byCycle.has(x.cycle),
        'Choose one known fill per pattern cycle');
      byCycle.set(x.cycle,ids.get(x.id));
    }
    // Intern exact rational positions in clock order, including equal
    // fractions. Ink decides whether each roll subdivision falls in a fill.
    points.sort(T.compare);
    const ranks=new Map();
    let order=0;
    for(let i=0;i<points.length;i++){
      if(i&&T.compare(points[i],points[i-1]))order++;
      ranks.set(points[i],order);
    }
    const pack=({ranks:local,count,...x})=>({...x,ranks:local?local.map(p=>ranks.get(p)):new Array(count).fill(0)});
    const windows=[{first:0,last:0,replace:false,steps:[]},...fills.map(x=>({first:ranks.get(x.from),last:ranks.get(x.to),
      replace:x.replace,steps:x.steps.map(pack)}))];
    const runs=Array.from({length:cycles},(_,index)=>({index,fill:byCycle.get(index)??0,
      prefix:units(JSON.stringify([seed,source.id,index]).slice(0,-1))}));
    const result=kernels().program(main.map(pack),windows,runs);
    check(!result.issue,result.issue===1?'Pad program exceeds its decision budget':'Pad program exceeds its event budget');
    const trace=new Map();
    const rows=result.hits.map(({step,cycle,sub,fill,tune,velocity})=>{
      const {id:name,lag,span,hit,at,step:spacing}=authored[step],uid='p'+cycle+'-'+name+'-'+sub;
      const beat=T.add(T.add(origin,T.mul(length,integer(cycle))),T.add(at,T.mul(spacing,integer(sub))));
      const time={beat:encode(beat),...(T.compare(lag,zero)!==0&&{offset:encode(lag)})};
      const play={...hit.play,...(tune!==100000&&{tune}),...(span&&{gate:true})};
      trace.set(uid,{id:uid,cycle,step:name,sub,...(fill&&{fill:fills[fill-1].id})});
      return {id:uid,...hit,time,...(velocity>=0&&{velocity}),...(Object.keys(play).length&&{play}),
        ...(span&&{until:{...time,beat:encode(T.add(beat,span))}})};
    });
    const value=performance(rows,render);
    return {value,events:value.events,report:{id:source.id,seed,cycles,events:value.events.map(row=>trace.get(row.id))}};
  }

  function route(tracks,routes){
    check(plain(tracks),'Expected performed note tracks');
    check(plain(routes),'Expected named kit track routes');
    const entries=Object.entries(routes);
    check(int(entries.length,1,64)&&entries.every(([k])=>id(k)),'Invalid kit track routes names or count');
    const {key,names}=symbols();
    let count=0;
    const packed=entries.map(([name,route])=>{
      const rows=Object.hasOwn(tracks,name)?tracks[name]:undefined;
      check(Array.isArray(rows)&&(count+=rows.length)<=24576&&fields(route,['pad','articulation'])&&
        (route.pad===undefined||id(route.pad))&&(route.articulation===undefined||id(route.articulation)),
        'A route needs an existing performed track and optional pad and articulation names');
      return {pad:key(route.pad),art:key(route.articulation),rows:Array.from(rows,x=>{
        check(plain(x)&&range(x.time,0,3600)&&range(x.gate,0,120)&&x.gate>0&&int(x.midi,0,127)&&range(x.velocity,0,1),
          'Invalid performed note in '+name);
        const art=x.play?.articulation;
        check(route.articulation!==undefined||art===undefined||id(art),'Invalid performed note articulation');
        return {time:x.time,gate:x.gate,midi:x.midi,velocity:x.velocity,art:key(art)};
      })};
    });
    return kernels().route(packed).map(({pad,art,...row})=>({...row,...(pad&&{pad:names[pad]}),...(art&&{articulation:names[art]})}));
  }
  function palette(name,options={}){
    check(typeof name==='string'&&Object.hasOwn(palettes,name)&&fields(options,['sampleRate','seed'])&&
      int(options.sampleRate??24000,8000,96000)&&Number.isSafeInteger(options.seed??0),
      'Choose coastal, metal-breath or broken-beat timbres');
    const {sampleRate=24000,seed=0}=options,def=palettes[name],assets={},slots={};
    const seeds=kernels().hashes(def.jobs.map(x=>units(x.key)),Number(seed));
    for(const [i,{slot,key,...job}] of def.jobs.entries()){
      assets[key]=bank.synthesizeGesture({...job,seed:seeds[i],room:0,sampleRate}).value;
      slots[slot]=key;
    }
    const patches=publish(def.patches(service('musicProduction.instrumentPresets'),slots));
    return {id:name,patches,assets,room:{...def.room}};
  }
  function timed(score){
    const objects=new WeakMap(),primitives=new Map();
    let cache={source:0,requests:0},program,count=0;
    const token=value=>{
      if(value===undefined)return 0;
      if(Number.isNaN(value))return ++count;
      const ids=value!==null&&['object','function'].includes(typeof value)?objects:primitives;
      if(!ids.has(value))ids.set(value,++count);
      return ids.get(value);
    };
    return (input,{time,take})=>{
      const source=score?input.score:input.map,requests=score?input.requests:undefined;
      const keys={source:token(source),requests:token(requests)};
      const next=kernels().dispatch(cache,keys,!!take,input.options?.time===undefined,score);
      if(next.compile){
        program=score?service('musicScore.compile')(source,{requests}):compile(source);
        cache=next.cache;
      }
      const at=input.options.time;
      const value=next.frame?(score?program.frame(take):program.forTake(take)):program.sample(at??time);
      const out={value};
      for(const key of next.fields)out[key]=key==='events'?program.events:value[key];
      return out;
    };
  }
  const shared={kernels,fields,plain,id,int,range,check,T,midi,stepsFor,bank,audio,compile,freeze,publish,service,
    perform,validate,trigger,encode,rational,integer,units};
  const {extractGroove,fit}=grooveAPI(shared);
  const api={padPattern:{perform,capture,edit,validate},sampleKit:{route},timbrePalettes:{load:palette},
    rhythmProjection:{project:projectionAPI(shared)},sliceComposition:{compose:compositionAPI(shared)},extractGroove};
  for(const [group,methods] of Object.entries(api)){
    if(typeof methods==='function')register(group,methods,true);
    else for(const [key,fn] of Object.entries(methods))register(group+'.'+key,fn,fn!==route);
  }
  const bind=(name,fn,partial)=>register('operations.'+name.replace('.','%2E')+'.run',fn,partial);
  rhythmOperations(bind,api);
  bind('music.fitGroove',({events,options})=>fit(events,options),true);
  for(const name of ['clock','score'])register('operations.music%2E'+name+'.instantiate',()=>timed(name==='score'),true);
}
