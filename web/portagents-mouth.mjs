import {numberValue} from './numeric-values.mjs';

export function mouth(I,load){
  function scan(audio,first,last,channel){
    const {samples,channels,sampleRate}=audio;
    if(first===last||channel===undefined)return null;
    const data=Array.from(samples.subarray?samples.subarray(first*channels,last*channels):
      samples.slice(first*channels,last*channels));
    const result=I.scan(data,first,last-first,channels,channel,sampleRate);
    return result.spoken.length?result:null;
  }
  function align(units,performance){
    if(!units.length)return performance.spoken.length?null:[];
    const rows=I.align(units.map(({pause,acoustic,duration})=>({pause:!!pause,acoustic:acoustic??'',duration})),
      performance.spoken.map(({energy,bright,voiced,rms})=>({
        energy:Number(energy),bright:Number(bright),voiced:Number(voiced),rms:Number(rms)
      })),Number(performance.level));
    return rows.length?rows.map(({start,end,rmsDbFS,relativeDb,stretch},i)=>({unit:units[i],start,end,
      rmsDbFS:numberValue(rmsDbFS),relativeDb:numberValue(relativeDb),stretch:numberValue(stretch)})):null;
  }
  function pronounce(speech){
    const {events,warnings}=load('KIT.world.inputCompilers.compile')({
      format:'ink-studio/input-compile-plan',version:1,id:'mouth-read',sources:{read:speech}});
    const readings=I.pronounce(events.map(({kind,value,time,end})=>{
      if(kind==='word'&&value.pronunciation==='unresolved')throw new RangeError('Add an IPA pronunciation for '+value.text);
      const symbol=value?.symbol??'';
      return {kind,time,end:end??0,symbol:Array.from(symbol.normalize('NFD').replace(/[^\p{L}͜͡]/gu,'')),
        stress:value?.stress??'',long:/[ːˑ]/u.test(symbol)};
    }));
    if(!readings.length||readings.length>160)throw new RangeError('A mouth utterance needs 1 to 160 phones and pauses');
    const units=readings.map(({index,shape,acoustic,duration,stress})=>{
      if(acoustic==='rest')return {acoustic,duration,pause:true};
      const {symbol,sourceSpan,word}=events[index].value;
      return {shape,acoustic,duration,symbol,sourceSpan,word,stress:stress||undefined};
    });
    return {units,warnings};
  }
  return {pronounce,scan,align};
}
