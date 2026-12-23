import {copyJSON} from './portmedia-catalog.mjs';

const stateFormat='ink-studio/audio-rack-state';
const check=(ok,msg)=>{if(!ok)throw new RangeError(msg);};
const own=(v,key)=>Object.hasOwn(v,key);
const units=text=>Array.from({length:text.length},(_,i)=>text.charCodeAt(i));
export function rackAPI({kernels,service,T,plain,id,int,range}){
  const fields=(row,keys)=>plain(row)&&Object.keys(row).every(k=>keys.includes(k));
  const clone=x=>copyJSON(plain,x);
  function named(x,max,kind){
    check(plain(x)&&Object.keys(x).length<=max&&Object.keys(x).every(id),'Invalid rack '+kind);
    return Object.entries(x);
  }
  function target(root,path){
    check(Array.isArray(path)&&int(path.length,3,8)&&['processors','strips'].includes(path[0])&&
      path.every(k=>id(k)||int(k,0,63)),'Invalid rack macro target path');
    if(path[0]==='strips')check(path.length===3&&['fader','pan'].includes(path[2])||
      path.length===5&&path[2]==='sends'&&path[4]==='level','Macro target must be a strip control');
    let obj=root;
    for(const key of path.slice(0,-1)){
      check(obj&&own(obj,key),'Rack macro target does not exist');
      obj=obj[key];
    }
    const key=path.at(-1);
    check(obj&&own(obj,key)&&Number.isFinite(obj[key]),'Rack macro targets need existing numeric controls');
    return [obj,key];
  }
  function describe(rack){
    check(fields(rack,['format','version','id','revision','title','description','inputs','output','strips','processors','taps','macros','assets'])&&
      rack.format==='ink-studio/audio-rack'&&rack.version===1&&id(rack.id)&&int(rack.revision,1,1e6)&&
      typeof rack.title==='string'&&int(rack.title.length,1,80)&&
      (rack.description===undefined||typeof rack.description==='string'&&rack.description.length<=240)&&
      id(rack.output)&&plain(rack.strips)&&own(rack.strips,rack.output),'Invalid audio rack definition');
    const inputs=named(rack.inputs,12,'input ports');
    check(own(rack.inputs,'main')&&inputs.every(([,k])=>id(k)&&own(rack.strips,k))&&
      new Set(Object.values(rack.inputs)).size===inputs.length,'Rack needs distinct input strips and a main port');
    const macros=named(rack.macros??{},16,'macros'),paths=new Set();
    for(const [,m] of macros){
      check(fields(m,['label','default','targets'])&&typeof m.label==='string'&&int(m.label.length,1,64)&&
        range(m.default,0,1)&&Array.isArray(m.targets)&&int(m.targets.length,1,24),'Invalid rack macro');
      for(const t of m.targets){
        check(fields(t,['path','range'])&&Array.isArray(t.range)&&t.range.length===2&&t.range.every(Number.isFinite),
          'Macro needs two finite endpoint values');
        target(rack,t.path);
        const address=JSON.stringify(t.path.map(String));
        check(!paths.has(address),'A rack control can belong to only one macro');
        paths.add(address);
      }
    }
    check(named(rack.strips,48,'strips').every(([,r])=>plain(r)&&!own(r,'clips')),'Rack input ports supply audio clips at render time');
    const {assets={},...definition}=rack;
    check(named(assets,16,'asset paths').every(([k,file])=>!own(rack.inputs,k)&&typeof file==='string'&&file.trim()),
      'Rack asset paths must name files outside the input ports');
    if(rack.assets!==undefined)definition.assets=Object.keys(assets).sort();
    const fingerprint=kernels().rack_hash(units(JSON.stringify(definition))).toString(16).padStart(8,'0');
    return {inputs,macros,fingerprint};
  }
  function control(v){
    if(range(v,0,1))return v;
    check(fields(v,['unit','curve','points'])&&['beats','seconds','samples'].includes(v.unit)&&
      ['linear','hold'].includes(v.curve??'linear')&&Array.isArray(v.points)&&int(v.points.length,1,2048)&&
      Array.from(v.points).every(x=>fields(x,['at','value'])&&x.at!==undefined&&range(x.value,0,1)),
      'Rack macro needs a unit value or an automation lane');
    let last;
    for(const point of v.points){
      const time=T.read(point.at);
      check(time[0]>=0n&&(!last||T.compare(last,time)<0)&&(v.unit!=='samples'||Number.isSafeInteger(point.at)),
        'Rack automation needs increasing nonnegative positions');
      last=time;
    }
    return clone(v);
  }
  function state(rack,settings={},description=describe(rack)){
    const {fingerprint,macros}=description,stored=settings?.format===stateFormat;
    check(fields(settings,stored?['format','version','rack','revision','fingerprint','bypass','macros']:['bypass','macros'])&&
      (settings.bypass===undefined||typeof settings.bypass==='boolean')&&(!stored||settings.version===1&&
      settings.rack===rack.id&&settings.revision===rack.revision&&settings.fingerprint===fingerprint),
      'Rack state does not match the definition or revision');
    const overrides=named(settings.macros??{},16,'state controls'),keys=macros.map(([k])=>k);
    const addresses=overrides.map(([k])=>keys.indexOf(k));
    check(!addresses.includes(-1),'Unknown rack macro in state');
    const slots=kernels().controls(keys.length,addresses);
    const values=Object.fromEntries(macros.map(([k,m],i)=>[k,control(slots[i]?overrides[slots[i]-1][1]:m.default)]));
    return {format:stateFormat,version:1,rack:rack.id,revision:rack.revision,fingerprint,bypass:settings.bypass??false,macros:values};
  }
  function dry(main,options,end){
    return service('mixer.render')({id:'bypass',output:'out',strips:{out:{clips:[{id:'main',source:'main'}]}},
      ...options,...(end&&{end:{samples:end},tail:'cut'})},{main});
  }
  function render(rack,sources,settings={},options={},host={}){
    const info=describe(rack),saved=state(rack,settings,info);
    check(plain(sources)&&info.inputs.every(([k])=>own(sources,k))&&fields(options,['sampleRate','map','end','tail','meter']),
      'Supply every rack input port and valid render options');
    const mixer={id:rack.id,strips:clone(rack.strips),processors:clone(rack.processors??{}),output:rack.output,
      taps:clone(rack.taps??{}),...options,sampleRate:options.sampleRate??sources.main?.sampleRate};
    for(const [name,strip] of info.inputs)mixer.strips[strip].clips=[{id:name,source:name}];
    for(const [name,m] of info.macros){
      const v=saved.macros[name],scalar=typeof v==='number';
      const data=kernels().automate(scalar?[v]:v.points.map(x=>x.value),m.targets.map(({range:[low,high]})=>({low,high})));
      m.targets.forEach(({path},i)=>{
        const [obj,key]=target(mixer,path);
        obj[key]=scalar?data[i][0]:{...v,points:v.points.map((point,j)=>({...point,value:data[i][j]}))};
      });
    }
    const {value,taps,report}=kernels().wet(true,saved.bypass)?service('mixer.render')(mixer,sources,host):
      dry(sources.main,{...options,sampleRate:mixer.sampleRate});
    return {value,taps,report:{...report,rack:rack.id,bypass:saved.bypass},state:saved};
  }
  function audition(rack,sources,settings={},options={},host={}){
    check(fields(options,['sampleRate','map','end','tail','targetLufs','ceilingDbTP']),'Invalid rack audition settings');
    const {targetLufs,ceilingDbTP,...base}=options;
    const wet=render(rack,sources,{...settings,bypass:false},base,host);
    const before=dry(sources.main,{...base,sampleRate:wet.value.sampleRate},wet.report.frames);
    const result=service('mixerMonitor.compare')(before,wet,{targetLufs,ceilingDbTP});
    return {...result,state:wet.state,report:{...result.report,rack:rack.id,mixer:wet.report}};
  }
  return {state,render,audition};
}
