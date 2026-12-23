// Unicode normalization, Unicode properties and exact rational clocks are host services.
export function phonemes(I,load){
  const record=value=>value!==null&&typeof value==='object'&&!Array.isArray(value);
  const fields=(value,keys)=>record(value)&&Object.keys(value).every(key=>keys.includes(key));
  const positive=n=>Number.isFinite(n)&&n>0,nonnegative=n=>Number.isFinite(n)&&n>=0;
  const check=(ok,why)=>{if(!ok)throw Error(why);};
  const letter=/\p{L}/u, modifier=/[\p{M}\p{Lm}ːˑ]/u;
  const punctuation=/^[.!?,;:—–|‖]+$/u;
  const normalize=text=>text.normalize('NFC');

  function tokenize(text,symbols){
    const chars=Array.from({length:text.length},(_,i)=>{
      const value=String.fromCodePoint(text.codePointAt(i));
      return {code:text.charCodeAt(i),width:value.length,letter:letter.test(value),mark:modifier.test(value),
        space:/\s/u.test(value),punctuation:punctuation.test(value)};
    });
    return I.tokenize(chars,symbols).map(({kind,start,body,end,stress})=>{
      if(kind==='repeated')throw Error('Repeated IPA stress at offset '+start);
      if(kind==='missing')throw Error('IPA stress needs a following symbol at offset '+start);
      if(kind==='invalid')throw Error('Expected an IPA symbol at offset '+start);
      if(kind==='tie')throw Error('IPA tie needs a following symbol at offset '+start);
      if(kind==='ended')throw Error('IPA ended after a stress mark');
      if(kind==='pause')return {kind,start,end,text:text.slice(body,end)};
      if(kind==='gap')return {kind,start,end};
      return {kind,start,end,symbol:normalize(text.slice(body,end)),...(stress&&{stress})};
    });
  }

  function compile(source,emit){
    check(fields(source,['kind','text','offset','channel','lexicon','fallback','symbols','durations','targets','phoneSeconds','wordSeconds',
      'gap','pause']), 'Invalid speech input source');
    const {kind,text,channel='speech',lexicon={},fallback='word',symbols=[],durations={},targets={},
      phoneSeconds=.09,wordSeconds=.22,gap=.035,pause=.14}=source;
    check(typeof text==='string'&&text.length<=16000&&['word','english'].includes(fallback)&&
      Array.isArray(symbols)&&symbols.length<=128&&Array.from(symbols).every(s=>
        typeof s==='string'&&s.length<=32&&/^\p{L}[\p{L}\p{M}ːˑ]*$/u.test(s))&&
      [phoneSeconds,wordSeconds,pause].every(n=>positive(n)&&n<=60)&&nonnegative(gap)&&gap<=60,
    'Invalid speech text, token inventory, or timing');
    const T=load('KIT.procedural.takeTime');
    const inventory=symbols.map(name=>Array.from({length:name.length},(_,i)=>name.charCodeAt(i)));
    function table(raw,valid,label,max){
      check(record(raw)&&Object.keys(raw).length<=max&&Object.entries(raw).every(([key,value])=>
        key.length>0&&key.length<=96&&valid(value)), 'Invalid speech '+label);
      return new Map(Object.entries(raw).map(([key,value])=>[normalize(key),value]));
    }
    const times=table(durations,v=>positive(v)&&v<=60,'durations',512);
    const shapes=table(targets,v=>record(v)&&Object.keys(v).length<=32&&Object.values(v).every(Number.isFinite),'targets',512);
    const words=table(lexicon,v=>typeof v==='string'&&v.length>0&&v.length<=256,'lexicon',4096);
    let cursor=T.read(0),id=0;
    const next=()=>String(id++);
    const move=seconds=>{const before=cursor;cursor=T.add(cursor,Array.isArray(seconds)?seconds:T.read(seconds));return before;};

    function phones(tokens,method,word){
      for(const token of tokens){
        if(token.kind==='gap'){move(gap);continue;}
        const {symbol,stress,start,end}=token, sourceSpan=word?.sourceSpan??[start,end];
        if(token.kind==='pause'){
          const start=move(pause);
          emit.add({key:next(),kind:'pause',channel,start,end:cursor,value:{text:token.text,sourceSpan}});
          continue;
        }
        const bare=symbol.replace(/[ːˑ]/gu,''), timing=I.timing(symbol.includes('ː'),symbol.includes('ˑ'),stress??'');
        const duration=times.get(symbol);
        const seconds=duration??T.mul(T.mul(T.read(times.get(bare)??phoneSeconds),T.read(timing.size)),
          T.read(timing.stress));
        const startTime=move(seconds);
        emit.add({key:next(),kind:'phoneme',channel,start:startTime,end:cursor,
          value:{symbol,pronunciation:method,sourceSpan,...(stress&&{stress}),...(word&&{word:word.id})},
          controls:{[emit.name+':phoneme']:1,...(shapes.get(symbol)??shapes.get(bare)??{})}});
      }
    }
    if(kind==='ipa'){
      phones(tokenize(text,inventory),'ipa');
    }else{
      let estimated=0,unresolved=0;
      const matches=Array.from(text.matchAll(/[\p{L}\p{N}][\p{L}\p{M}\p{N}]*(?:['’][\p{L}\p{M}]+)*|[^\s]/gu));
      const actions=I.actions(matches.map(([text])=>({pause:punctuation.test(text),word:/^[\p{L}\p{N}]/u.test(text)})));
      for(const action of actions){
        const token=matches[action.index];
        const word=token[0], sourceSpan=[token.index,token.index+word.length];
        if(action.pause){
          const start=move(pause);
          emit.add({key:next(),kind:'pause',channel,start,end:cursor,value:{text:word,sourceSpan}});
          continue;
        }
        if(action.gap)move(gap);
        const key=next(), start=cursor, normalized=normalize(word.toLowerCase()), known=words.get(normalized);
        const guessed=known===undefined&&fallback==='english'&&/^[a-z]+$/u.test(normalized)?I.guess(Array.from(normalized)):null;
        const transcription=known??guessed, method=known!==undefined?'lexicon':guessed?'heuristic':'unresolved';
        if(transcription){
          const tokens=tokenize(transcription,inventory);
          check(tokens.some(row=>row.kind==='phoneme'),'Pronunciation has no IPA symbols for '+word);
          phones(tokens,method,{id:emit.id(key),sourceSpan});
          if(guessed)estimated++;
        }else{move(wordSeconds);unresolved++;}
        emit.add({key,kind:'word',channel,start,end:cursor,value:{text:word,pronunciation:method,sourceSpan},
          controls:{[emit.name+':word']:1}});
      }
      if(estimated)emit.warn({code:'heuristic-pronunciation',count:estimated});
      if(unresolved)emit.warn({code:'unresolved-pronunciation',count:unresolved});
    }
    return cursor;
  }
  return compile;
}
