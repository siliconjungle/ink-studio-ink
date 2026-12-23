const check=(v,message)=>{if(!v)throw new RangeError(message);};
const phases=['attack','body','decay'];
export function installEvolution({kernels,load,validate,plain,id,int,range,register}){
  const fields=(x,keys)=>plain(x)&&Object.keys(x).every(k=>keys.includes(k));
  const service=k=>load('KIT.procedural.'+k);
  function windows(input,spec={}){
    check(fields(spec,['bodySample','decaySample','overlap','shape'])&&['linear','equal-power'].includes(spec.shape??'equal-power'),
      'Invalid timbre handoff settings');
    const I=kernels(),{start,end,attack,tail}=input;
    const defaults=I.markers(start,end,attack,tail);
    const body=spec.bodySample??defaults[0],decay=spec.decaySample??defaults[1];
    check(int(body,start+1,end-2)&&int(decay,body+1,end-1),'Timbre phase markers must increase inside the active sound');
    check(spec.overlap==null||Array.isArray(spec.overlap)&&spec.overlap.length===2&&Array.from(spec.overlap).every(x=>range(x,0,.5)),
      'Give one overlap fraction for each timbre handoff');
    const layout=I.layout(start,end,body,decay,spec.overlap??[]);
    check(layout.ok,'Timbre handoffs must stay inside the gesture and have disjoint overlap');
    return {body,decay,layout,shape:spec.shape??'equal-power'};
  }
  function routesFor(input,base){
    check(fields(input,phases)&&phases.every(k=>Object.hasOwn(input,k)),'Route attack, body and decay to production tracks');
    const names=['roughness',...service('musicNoteExpression.names')];
    return phases.map(name=>{
      const row=input[name];
      check(fields(row,['part','carry','transpose','pitchAnchor','roughnessTarget','articulation','levelDb'])&&
        id(row.part)&&Object.hasOwn(base.tracks,row.part)&&fields(row.carry??{},['pitch','roughness','envelope'])&&
        Object.values(row.carry??{}).every(x=>range(x,0,1))&&int(row.transpose??0,-36,36)&&
        ['tonic','entry'].includes(row.pitchAnchor??'tonic')&&names.includes(row.roughnessTarget??'roughness')&&
        (row.articulation===undefined||id(row.articulation))&&range(row.levelDb??0,-36,9),'Invalid timbre route for '+name);
      return {name,part:row.part,carry:{pitch:1,roughness:1,envelope:1,...row.carry},transpose:row.transpose??0,
        pitchAnchor:row.pitchAnchor??'tonic',roughnessTarget:row.roughnessTarget??'roughness',levelDb:row.levelDb??0,
        ...(row.articulation!==undefined&&{articulation:row.articulation})};
    });
  }
  function plan(input,source,settings,assets={}){
    check(fields(input,['format','version','gesture','texture'])&&input.format==='ink-studio/timbre-evolution'&&input.version===1,
      'Expected an evolving timbre profile');
    const {gesture,texture}=input,profile=validate(gesture),{start,end}=profile;
    check((end-start)/gesture.source.sampleRate>=.015&&Array.isArray(texture)&&int(texture.length,2,65)&&
      texture[0]?.sample===start&&texture.at(-1)?.sample===end-1&&Array.from(texture).every((x,i)=>
        fields(x,['sample','roughness'])&&int(x.sample,start,end-1)&&(!i||x.sample>texture[i-1].sample)&&range(x.roughness,0,1)),
      'Invalid evolving texture profile');
    const base=service('musicProduction.compile')(source,assets),I=kernels();
    check(fields(settings,['id','placements','routes','handoffs','tonic','intervalScale'])&&id(settings.id??'evolution')&&
      range(settings.intervalScale??1,0,3)&&Array.isArray(settings.placements)&&int(settings.placements.length,1,24),
      'Invalid evolving orchestration settings');
    const name=settings.id??'evolution',{body,decay,layout,shape}=windows(profile,settings.handoffs);
    const routes=routesFor(settings.routes,base);
    const model=I.model(profile,gesture.source.sampleRate,settings.intervalScale??1,gesture.pitchTrack,texture);
    const tonic=service('musicHarmony.midi')(settings.tonic??I.tonic(model));
    const parts=new Map(),seen=new Set(),{clock}=base;
    const placements=Array.from(settings.placements,(row,j)=>{
      check(fields(row,['id','section','beat','length','transpose','velocity'])&&id(row.id??'play-'+j)&&id(row.section)&&
        range(row.beat??0,0,256)&&range(row.length,.0625,256)&&int(row.transpose??0,-36,36)&&range(row.velocity??.8,.02,1),
        'Invalid evolving gesture placement');
      const key=row.id??'play-'+j,section=base.arrangement.sections.find(x=>x.id===row.section);
      const beat=I.rounded((section?.beat??0)+(row.beat??0)),stop=I.rounded(beat+row.length);
      check(section&&!seen.has(key)&&stop<=section.end+1e-8,'Evolving placements need unique IDs and must fit their section');
      seen.add(key);
      const first=clock.timeAt({beat}),last=clock.timeAt({beat:stop});
      const position=t=>t===0?beat:t===1?stop:I.rounded(clock.sample(I.time(first,last,t)).beat);
      const clip=name.slice(0,30)+'-'+I.key(Array.from(key,x=>x.charCodeAt(0))).toString(36),group=new Map();
      const stages=routes.map((route,i)=>{
        const {a,b}=layout.stages[i],at=position(a),until=position(b);
        check(until-at>=.00002&&(b-a)*(last-first)>=.002,'An orchestration stage is too short to play at this tempo');
        const {pitch,amplitude,roughness}=I.automate(model,layout,{...route.carry,entry:route.pitchAnchor==='entry',
          transpose:route.transpose,linear:shape==='linear'},i,tonic,row.transpose??0);
        const curves={amplitude};
        if(route.levelDb)curves.gainDb=[[0,route.levelDb]];
        if(pitch.bends.length)curves.pitchCents=pitch.bends;
        if(route.carry.roughness>0)curves[route.roughnessTarget]=roughness;
        const play={curves,...(route.articulation!==undefined&&{articulation:route.articulation})};
        const note={id:route.name,beat:I.rounded(at-beat),duration:I.rounded(until-at),midi:pitch.midi,velocity:row.velocity??.8,play};
        if(!group.has(route.part))group.set(route.part,[]);
        group.get(route.part).push({id:route.name,notes:[note]});
        return {stage:route.name,part:route.part,clip,note:note.id,beat:at,endBeat:until,midi:pitch.midi,pitchClipped:pitch.clipped};
      });
      for(const [part,voices] of group){
        if(!parts.has(part))parts.set(part,[]);
        parts.get(part).push({id:clip,beat,length:I.rounded(stop-beat),mode:'layer',voices});
      }
      return {id:key,section:row.section,beat,endBeat:stop,stages,
        handoffs:layout.fades.map(x=>({beat:position(x.a),endBeat:position(x.b)}))};
    });
    const tracks=Object.fromEntries([...parts].map(([k,clips])=>[k,{clips:[...source.tracks[k].clips??[],...clips]}]));
    const revision={id:name,tracks},value=service('musicProduction.revise')(source,revision,assets);
    return {value,revision,report:{id:name,tonic,source:gesture.source,active:gesture.active,hasPitch:!!model.pitch.length,
      bodySample:body,decaySample:decay,crossfade:shape,routes,placements}};
  }
  register('timbreEvolution.plan',plan,true);
  register('operations.music%2EplanTimbreEvolution.run',({profile,production,settings,assets})=>plan(profile,production,settings,assets),true);
}
