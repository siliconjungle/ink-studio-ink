const check=(ok,msg)=>{if(!ok)throw new RangeError(msg);};
const units=s=>Array.from({length:s.length},(_,i)=>s.charCodeAt(i));
const range=(x,min,max)=>Number.isSafeInteger(x)&&x>=min&&x<=max;
const minimum=test=>test.min??(test.max===undefined?1:0);
const reportCounts=rows=>Object.fromEntries(rows.map(({phrase,count})=>[phrase,count]));
export function installRoutes(I,provide,resolve){
  function canonical(value){
    if(value===null||typeof value!=='object')return value;
    if(Array.isArray(value))return value.map(canonical);
    const keys=Object.keys(value);
    return Object.fromEntries(I.canonical(keys.map(units)).map(i=>[keys[i],canonical(value[keys[i]])]));
  }
  const signature=value=>JSON.stringify(canonical(value));
  const grid=cue=>signature({tempo:cue.arrangement.score.tempoMap??{},
    bars:cue.arrangement.sections.map(({id,bar,bars})=>[id,bar,bars])});
  const sharesGrid=(a,b)=>a.end===b.end&&I.same(grid(a),grid(b));
  function onset(note){
    const start=note.start;
    return I.onset(start!=null)===0?start:note.time;
  }
  function create(raw,segments,load,end,live=false){
    const get=k=>resolve('KIT.procedural.musicInstruments.'+k);
    const fields=get('fields'),record=get('record'),id=get('id');
    check(fields(raw,['routes','listen'])&&record(raw.routes??{})&&record(raw.listen??{})&&
      Object.keys(raw.routes??{}).length<=64&&Object.keys(raw.listen??{}).length<=64,
      'Phrase routing needs named routes and optional listening tracks');
    const known=name=>id(name)&&Object.hasOwn(segments,name);
    const phraseIds=new Set(Object.keys(segments)),tracks=new Map(),routes=new Map(),decisions=[],played=[];
    let counts=[];
    for(const [segment,rows] of Object.entries(raw.routes??{})){
      check(known(segment)&&Array.isArray(rows)&&range(rows.length,1,8),'Invalid adaptive phrase route');
      const baseline=load(segments[segment].source);
      routes.set(segment,Array.from(rows,row=>{
        check(fields(row,['id','source','when'])&&id(row.id)&&!phraseIds.has(row.id)&&id(row.source)&&
          fields(row.when,['via','rule','heard']),'Phrase choices need unique IDs, a source, and a condition');
        const {via,rule,heard=[]}=row.when;
        check((via===undefined||Array.isArray(via)&&range(via.length,1,8)&&Array.from(via).every(known))&&
          (rule===undefined||id(rule))&&Array.isArray(heard)&&heard.length<=8&&
          Array.from(heard).every(test=>fields(test,['phrase','min','max'])&&id(test.phrase)&&
            range(minimum(test),0,4096)&&range(test.max??4096,minimum(test),4096))&&
          new Set(heard.map(t=>t.phrase)).size===heard.length,'Invalid phrase listening or journey condition');
        check(sharesGrid(baseline,load(row.source)),'Phrase alternatives must share the destination score grid');
        phraseIds.add(row.id);
        return row;
      }));
    }
    for(const choices of routes.values())for(const row of choices)
      check((row.when.heard??[]).every(t=>phraseIds.has(t.phrase)),'Unknown phrase in listening condition');
    for(const [name,list] of Object.entries(raw.listen??{})){
      check(known(name)&&Array.isArray(list)&&range(list.length,1,8)&&Array.from(list).every(id)&&new Set(list).size===list.length,
        'Choose distinct listening tracks for a scene');
      const sources=[segments[name].source,...(routes.get(name)??[]).map(row=>row.source)];
      check(sources.every(source=>list.every(track=>Object.hasOwn(load(source).tracks,track))),
        'Each phrase alternative must supply the listening tracks for '+name);
      tracks.set(name,list);
    }
    const indexes=new Map();
    function audible(source,name){
      const key=source+'/'+name;
      if(!indexes.has(key)){
        const music=load(source),track=music.tracks[name];
        const rows=music.events[name].filter(note=>I.active(+track?.mix.gain,+note.velocity)&&
          (track.external||I.audible(+track.play.prepare(note,48000,note.gate).duration)));
        indexes.set(key,I.sorted(rows.map(onset)));
      }
      return indexes.get(key);
    }
    function heardPhrase(phrase,segment,source,at){
      counts=I.increment(counts,phrase);
      if(I.evict(!!live,played.length))played.shift();
      played.push({phrase,segment,source,at});
    }
    function remember(clip){
      const window=segments[clip.segment],time=I.complete(clip.at,clip.from,clip.to);
      if(clip.kind!=='segment'||!clip.gain||!clip.phrase||
        !I.covers(time,end,clip.from,clip.to,window.start,window.end))return;
      const names=tracks.get(clip.segment)??Object.keys(load(clip.source).tracks);
      if(names.some(name=>clip.layers[name]!==0&&Object.hasOwn(load(clip.source).events,name)&&
        I.heard(audible(clip.source,name),clip.from,clip.to)))heardPhrase(clip.phrase,clip.segment,clip.source,time);
    }
    function choose(name,time,source,via,rule,reason){
      const rows=routes.get(name);
      if(!rows)return {source,phrase:name};
      const conditions=rows.map(({when})=>({rule:when.rule??'',via:when.via??[],
        heard:(when.heard??[]).map(t=>({phrase:t.phrase,minimum:minimum(t),maximum:t.max??4096}))}));
      const result=I.decide(conditions,via.map(v=>typeof v==='string'?v:''),typeof rule==='string'?rule:'',counts);
      const match=rows[result.index],selected={source:match?.source??source,phrase:match?.id??name};
      if(I.evict(!!live,decisions.length))decisions.shift();
      decisions.push({time,segment:name,reason,via:via.slice(),rule,...selected,
        matched:match?.id??null,heard:reportCounts(result.heard)});
      return selected;
    }
    return {choose,remember,heardPhrase,tracks:name=>tracks.get(name),repeats:name=>routes.has(name),
      counts:()=>reportCounts(counts),report:()=>({heard:reportCounts(counts),played:played.slice(),decisions:decisions.slice()})};
  }
  for(const [name,fn] of Object.entries({create,signature,sharesGrid,onset}))
    provide('KIT.procedural.musicPhraseRoutes.'+name,fn,{partial:name!=='onset'});
}
