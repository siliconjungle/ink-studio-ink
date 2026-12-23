const check=(ok,msg)=>{if(!ok)throw new RangeError(msg);};
const roles=['contour','attacks','tail'];
export function installOrchestration({kernels,media,music,fields,plain,id,int,range,register,bank,texture,validate}){
  function plan(input,source,options,assets={}){
    const pcm=bank.input(input),I=kernels();
    check(fields(options,['profile','analysis','projection','placements','takes','seed','sampleRate','tailSeconds'])&&
      !(options.profile&&options.analysis)&&Array.isArray(options.placements)&&int(options.placements.length,1,24)&&
      Array.isArray(options.takes)&&int(options.takes.length,1,8)&&int(options.sampleRate??24000,8000,48000)&&
      Number.isSafeInteger(options.seed??0)&&range(options.tailSeconds??3,.15,16),'Invalid timbre orchestration request');
    const {sampleRate=24000,seed=0,tailSeconds=3}=options;
    const profile=options.profile===undefined?media('timbreComposition.extract')(pcm,options.analysis):options.profile;
    validate(profile);
    check(pcm.sampleRate===profile.source.sampleRate&&pcm.channels===profile.source.channels&&
      pcm.samples.length/pcm.channels===profile.source.frames,'Timbre profile needs the original audio layout');
    const projection=media('timbreComposition.project')(profile,options.projection);
    const base=music('musicProduction.compile')(source,assets);
    const placements=Array.from(options.placements,(row,i)=>{
      check(fields(row,['id','section','beat','stretch','transpose','level','roles'])&&id(row.id??'appear-'+i)&&
        base.arrangement.sections.some(x=>x.id===row.section)&&range(row.beat??0,0,256)&&range(row.stretch??1,.0625,4)&&
        int(row.transpose??0,-36,36)&&range(row.level??1,.01,2)&&(row.roles===undefined||Array.isArray(row.roles)&&
        int(row.roles.length,1,3)&&new Set(row.roles).size===row.roles.length&&Array.from(row.roles).every(k=>roles.includes(k))),
        'Invalid gesture placement');
      return {id:row.id??'appear-'+i,section:row.section,beat:row.beat??0,stretch:row.stretch??1,
        transpose:row.transpose??0,level:row.level??1,roles:(row.roles??roles).map(k=>roles.indexOf(k))};
    });
    check(new Set(placements.map(p=>p.id)).size===placements.length,'Timbre placements need different IDs');
    const hash=(s,initial=2166136261)=>I.material_hash(Array.from(s,x=>x.charCodeAt(0)),initial).toString(36);
    const stem='gesture-'+hash(profile.id,seed),derived={},palettes=new Map(),materials={};
    function put(k,v){
      if(Object.hasOwn(assets,k)){
        const old=assets[k];
        check(old.sampleRate===v.sampleRate&&old.channels===v.channels&&old.samples.length===v.samples.length&&
          v.samples.every((x,i)=>old.samples[i]===x),'Timbre material overlaps a different asset '+k);
      }else derived[k]=v;
      return k;
    }
    function material(role){
      if(materials[role])return materials[role];
      if(role==='attacks'){
        const zones=projection.attacks.map(x=>{
          const bounds=I.extent(x.range.fromSample,x.range.toSample,pcm.channels);
          return {samples:[put(stem+'-'+x.id,{...pcm,samples:pcm.samples.slice(...bounds)})],articulation:x.id};
        });
        return materials[role]={type:'sample',zones};
      }
      const target=projection.motifs.tail.events[0].midi;
      const tuning=I.grains(target,profile.tail.midi??profile.pitchTrack.at(-1)?.midi??target,sampleRate,tailSeconds);
      const clip=texture(pcm,sampleRate,{range:projection.tail,frames:tuning.frames,grains:{grainMs:121,density:39,
        semitones:tuning.semitones,sprayMs:17,spread:.70,reverse:.08,jitterCents:32,seed:seed|0}});
      const level=I.peak(Array.from(clip.samples),0);
      const audio=level>.0001?{...clip,samples:Float64Array.from(I.texture_gain(Array.from(clip.samples),level))}:clip;
      return materials[role]={type:'sample',env:{attack:.07,decay:.58,sustain:.83,release:.31},
        zones:[{samples:[put(stem+'-tail',audio)],root:tuning.root,tune:tuning.tune,oneShot:false}]};
    }
    function palette(name){
      if(!palettes.has(name)){
        const value=media('timbrePalettes.load')(name,{sampleRate,seed});
        for(const [key,v] of Object.entries(value.assets))put(key,v);
        palettes.set(name,value);
      }
      return palettes.get(name);
    }
    const variants=[],takes=[],ids=new Set();
    for(const raw of options.takes){
      check(fields(raw,['id','palette',...roles])&&id(raw.id)&&!ids.has(raw.id)&&
        (raw.palette===undefined||media('timbrePalettes.names').includes(raw.palette))&&roles.some(k=>raw[k]!==undefined),
        'Each orchestration needs an ID and at least one role');
      ids.add(raw.id);
      const patches={},tracks={},routes=[],themes={};
      for(const role of roles){
        const r=raw[role];
        if(r===undefined)continue;
        check(fields(r,['part','patch','material','transpose','gain','pan','level'])&&id(r.part)&&Object.hasOwn(base.tracks,r.part)&&
          !base.tracks[r.part].clips&&((base.arrangement.parts[r.part].role==='percussion')===(role==='attacks'))&&
          (r.patch===undefined||plain(r.patch))&&(r.material===undefined||r.material==='source'&&role!=='contour'&&r.patch===undefined)&&
          int(r.transpose??0,-36,36)&&range(r.level??1,.01,2)&&(r.gain===undefined||range(r.gain,-60,18))&&
          (r.pan===undefined||range(r.pan,-1,1)),'Choose a compatible note-driven production track and material for '+role);
        let motif=projection.motifs[role];
        if(!motif)continue;
        check(!routes.some(x=>x.part===r.part),'Use a different production part for each gesture component');
        const patch=r.material==='source'?material(role):r.patch??(raw.palette&&palette(raw.palette).patches[role]);
        const patchId='orchestration-'+role+'-'+hash(raw.id+'/'+r.part);
        if(patch){
          check(!Object.hasOwn(source.patches,patchId)&&!Object.hasOwn(patches,patchId),'Generated timbre patch ID collides with the production');
          patches[patchId]=patch;
        }
        if(patch||r.pan!==undefined||r.gain!==undefined)tracks[r.part]={...(patch&&{patch:patchId}),
          ...(r.pan!==undefined&&{pan:r.pan}),...(r.gain!==undefined&&{gain:r.gain})};
        if(role==='attacks'&&r.material==='source')motif={...motif,events:motif.events.map(x=>({...x,play:{...x.play,articulation:x.id}}))};
        themes[role]={motif,root:projection.root};
        routes.push({role,part:r.part,transpose:r.transpose??0,level:r.level??1,
          material:r.material??(r.patch?'authored-patch':raw.palette??'track-patch')});
      }
      const selected=I.appearances(placements,routes.map(x=>({...x,role:roles.indexOf(x.role)})));
      const appearances=selected.map(x=>{
        const p=placements[x.place],r=routes[x.route];
        return {id:'timbre-'+x.place+'-'+r.role,theme:r.role,section:p.section,beat:p.beat,stage:'statement',
          targets:[{part:r.part,pitch:x.rhythm?'rhythm':'original',...(!x.rhythm&&{transpose:x.transpose}),stretch:p.stretch,level:x.level}]};
      });
      check(appearances.length,'This orchestration has no measured gesture material to place');
      const bank={...assets,...derived};
      const revised=Object.keys(tracks).length?music('musicProduction.revise')(source,{tracks,patches},bank):source;
      const voiced=music('musicProduction.developThemes')(revised,{themes,appearances},bank);
      variants.push({id:raw.id,tracks,patches,edits:voiced.revision.edits});
      takes.push({id:raw.id,routes,omitted:roles.filter(k=>raw[k]&&!projection.motifs[k]),
        appearances:voiced.themeMap.appearances.map(x=>({placement:placements[Number(x.id.split('-')[1])].id,
          section:x.section,role:x.theme,tracks:x.tracks}))});
    }
    return {format:'ink-studio/timbre-orchestration',version:1,profile,projection,
      variants:music('data.freeze')(music('data.clone')(variants)),assets:derived,report:{takes}};
  }
  function audition(input,source,settings,assets={},options={}){
    const planned=plan(input,source,settings,assets);
    const {takes,report}=music('musicProduction.audition')(source,planned.variants,{...assets,...planned.assets},options);
    return {plan:planned,takes,report};
  }
  register('timbreComposition.plan',plan,true);
  register('timbreComposition.audition',audition,true);
}
