import {discoveryABI} from './portmedia-discovery-abi.mjs';
import {workshopABI} from './portmedia-workshop-abi.mjs';
export const workshopPaths=['playableSound.build','playableSound.keep','playableSound.audition',
  'operations.music%2EauditionPlayableSound.run','soundDiscovery.audition','soundDiscovery.keep',
  'operations.music%2EkeepDiscoveredSound.run'];
export function installWorkshop({ink,load,register,bank,validate,range,int}){
  const service=key=>load('KIT.procedural.'+key);
  const media=key=>(...args)=>service('mediaGraph.'+key)(...args);
  const check=(x,message)=>{if(!x)throw new RangeError(message);};
  function create(){
    const K={...ink('portmedia_motion'),...ink('portmedia_workshop')};
    const P={musicInstruments:service('musicInstruments'),musicHarmony:service('musicHarmony'),
      musicProduction:service('musicProduction'),data:service('data')};
    const A={instrumentFit:{fit:media('instrumentFit.fit')},gestureBank:{audition:media('gestureBank.audition')}};
    const S={instrumentAudio:bank.input,timbreGesture:{
      validate(profile){validate(profile);return profile;},
      extract:media('timbreComposition.extract'),project:media('timbreComposition.project'),compare:media('timbreComposition.compare')}};
    function measure({samples},match,target=-20){
      let state={peak:0,power:0};
      for(let i=0;i<samples.length;i+=16384){
        state=K.measure(Array.from(samples.slice(i,i+16384)),state);
        check(Number.isFinite(state.peak)&&Number.isFinite(state.power),'Instrument workshop produced nonfinite audio');
      }
      return K.level(state,samples.length,match==='build',Number(target));
    }
    function scale(audio,gain,ArrayType=Float64Array){
      if(gain===1)return audio;
      const samples=new ArrayType(audio.samples.length);
      for(let i=0;i<samples.length;i+=16384)samples.set(K.scale(Array.from(audio.samples.slice(i,i+16384)),gain),i);
      return {...audio,samples};
    }
    function renderSignal(sound,sampleRate,channels){
      const frames=K.frames(sound.duration,sampleRate);
      const samples=new Float64Array(frames*channels);
      for(let i=0;i<frames;i++)for(let ch=0;ch<channels;ch++)
        samples[i*channels+ch]=sound.signal(i/sampleRate,i,ch);
      const value={sampleRate,channels,samples};
      return scale(value,measure(value).normal);
    }
    const feature=p=>({start:p.active.fromSample,end:p.active.toSample,track:p.pitchTrack});
    const metric=x=>x<0?null:x;
    function layout(probe,settings,root,names,candidates,source){
      const {pitches,sampleRate=24000,gapSeconds=.22}=settings;
      const keys=Array.isArray(pitches)?pitches.map(abi.midi):K.defaults(probe.notes,root);
      const values=settings.velocities??[.43,.84];
      const message='Choose available builds, keys that fit the probe and distinct velocities';
      check((pitches===undefined||Array.isArray(pitches))&&int(keys.length,1,9)&&new Set(keys).size===keys.length&&
        Array.isArray(values)&&int(values.length,1,5)&&new Set(values).size===values.length&&values.every(x=>range(x,.05,1))&&
        Array.isArray(names)&&int(names.length,1,12)&&new Set(names).size===names.length&&
        names.every(key=>Object.hasOwn(candidates,key)),message);
      check(keys.every(key=>K.fits(probe.notes,key)),message);
      const selected=settings.anchor?.key===undefined?-1:abi.midi(settings.anchor.key);
      const anchorMessage='The listening anchor must be one of the tested key and velocity pairs';
      const velocity=settings.anchor?.velocity??-1;
      check(settings.anchor?.velocity==null||values.includes(velocity),anchorMessage);
      const plan=K.layout(probe.notes,keys,values,names.map(k=>Number(candidates[k].patch.tail??.13)),
        {beats:probe.beats,tempo:probe.tempo,rate:Number(sampleRate),root,selected,velocity,gap:Number(gapSeconds),
          source:source.samples.length/source.sampleRate/source.channels,discovery:false});
      check(plan.anchor,anchorMessage);
      check(plan.budget,'Audition exceeds its render budget. Test fewer builds, keys or velocities at a time');
      const cells=plan.cells.map(({key,velocity,ordinal})=>({id:'k'+key+'-v'+ordinal,key,velocity}));
      return {cells,anchor:cells[plan.anchor-1],frames:plan.frames};
    }
    const abi=workshopABI({P,A,S,K,measure,scale,layout,feature,metric,renderSignal});
    function discoveryLayout(probe,keys,velocities,settings,rows){
      const {sampleRate=24000,gapSeconds=.26}=settings;
      const message='Use a probe key and velocity for the common listening anchor';
      const selected=settings.anchor?.key==null?-1:abi.midi(settings.anchor.key);
      const velocity=settings.anchor?.velocity??-1;
      check(settings.anchor?.velocity==null||velocities.includes(velocity),message);
      const tails=rows.map(row=>K.release_time(Number(row?.patch?.tail??0),Number(row?.patch?.env?.release??0),settings.releaseSeconds??.5));
      const plan=K.layout(probe.notes,keys,velocities,tails,{beats:probe.beats,tempo:probe.tempo,rate:Number(sampleRate),
        root:60,selected,velocity,gap:Number(gapSeconds),source:0,discovery:true});
      check(plan.anchor,message);
      check(plan.budget,'Source discovery exceeds its listening budget. Narrow the keys, dynamics or candidates');
      const cells=plan.cells.map(({key,velocity,ordinal})=>({id:'k'+key+'-v'+ordinal,key,velocity}));
      return {cells,anchor:cells[plan.anchor-1],frames:plan.frames};
    }
    const discovery=discoveryABI({P,S,T:abi,K,measure,discoveryLayout,scale:(audio,gain)=>scale(audio,gain,Float32Array),
      A:{synthesizeGesture:bank.synthesizeGesture,playableSound:abi,gestureBank:A.gestureBank}});
    return {...abi,discovery};
  }
  let cached;
  const api=()=>cached??=create();
  const build=(source,settings={})=>api().build(source,settings);
  const audition=(workshop,assets,options={})=>api().audition(workshop,assets,options);
  const keep=(workshop,assets,selection)=>api().keep(workshop,assets,selection);
  const discover=(spec,input={})=>api().discovery.audition(spec,input);
  const save=(soundBank,libraries,selection)=>api().discovery.keep(soundBank,libraries,selection);
  const functions=[build,keep,audition,({workshop,assets,options})=>audition(workshop,assets,options),
    discover,save,({bank,libraries,selection})=>save(bank,libraries,selection)];
  workshopPaths.forEach((key,i)=>register(key,functions[i],true));
}
