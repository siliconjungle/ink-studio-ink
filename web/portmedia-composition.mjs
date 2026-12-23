// Exact rational addresses and open per-hit dictionaries are carried by
// the host. Ink expands repetition indices, voices and stable path hashes.
export function compositionAPI({kernels,fields,plain,id,int,range,check,T,midi,compile,trigger,validate,freeze,encode,rational,integer,units}){
  const zero=integer(0),span=(raw,name)=>rational(raw,1/1024,512,name);
  function list(rows,min,max,label){
    check(Array.isArray(rows)&&int(rows.length,min,max),'Invalid '+label);
    return Array.from(rows);
  }
  function table(rows,max,label){
    check(plain(rows)&&Object.keys(rows).length<=max&&Object.keys(rows).every(id),'Invalid '+label);
    return Object.entries(rows);
  }
  function distinct(rows){
    check(new Set(rows.map(x=>x?.id)).size===rows.length,'Slice steps need distinct IDs');
    return rows;
  }
  function controls(play){
    if(play===undefined)return;
    trigger({pad:'slice',play});
    check(play.sample===undefined&&play.layer===undefined&&play.gate===undefined,
      'Choose the take with a slice binding and set gate in beats on the phrase');
    return play;
  }
  const merge=(base,patch)=>patch?{...base,...patch,...((base?.sends||patch.sends)&&{sends:{...base?.sends,...patch.sends}})}:base;
  return function compose(source){
    check(fields(source,['id','slices','patterns','output','render','tail'])&&id(source.id)&&id(source.output)&&
      fields(source.render??{},['map','sampleRate','duration','stems']),'Expected a named slice composition, pattern bank and output');
    const slices=new Map(table(source.slices,512,'slice bindings')),names=[...slices.keys()],I=kernels();
    for(const [name,x] of slices){
      check(fields(x,['pad','note','articulation','play'])&&id(x.pad)&&id(x.play?.sample)&&x.play.gate===undefined,
        'Slice '+name+' needs a pad and a locked sample take');
      trigger(x);
    }
    const bank=new Map(table(source.patterns,128,'named slice patterns')),active=new Set(),cache=new Map();
    let work=0;
    function charge(n){
      work+=n;
      check(work<=200000,'Slice composition exceeds its expansion budget');
    }
    // Only the BigInt clock compares rational boundaries. Hit indices,
    // ordering and expansion limits are evaluated by the Ink planner.
    function lower(rows,point){
      let left=0,right=rows.length;
      while(left<right){
        const mid=(left+right)>>>1;
        if(T.compare(rows[mid].at,point)<0)left=mid+1;
        else right=mid;
      }
      return left;
    }
    function phrase(name,x){
      check(fields(x,['op','length','hits']),'Invalid slice phrase');
      const length=span(x.length,'phrase length');
      const hits=distinct(list(x.hits,0,1024,'phrase hits')).map(row=>{
        check(fields(row,['id','slice','beat','gate','velocity','note','play'])&&id(row.id)&&slices.has(row.slice),
          'A phrase hit needs an ID and a known slice');
        trigger({pad:'slice',note:row.note,velocity:row.velocity});
        const at=rational(row.beat,0,512,'hit beat');
        check(T.compare(at,length)<0,'Slice hit exceeds its phrase');
        return {at,slice:row.slice,gate:row.gate===undefined?null:span(row.gate,'hit gate'),velocity:row.velocity??.8,
          note:row.note,play:controls(row.play),path:name+'/'+row.id,phrase:name,hit:row.id};
      });
      charge(hits.length);
      return {length,hits};
    }
    function repeat(name,x,add){
      check(fields(x,add?['op','source','counts']:['op','source','length','period','phase']),'Invalid slice repetition');
      const child=resolve(x.source),counts=add?list(x.counts,1,4096,'additive counts'):null;
      if(counts)check(counts.every(n=>int(n,0,child.hits.length)),'Additive counts exceed the available hits');
      const period=x.period===undefined?child.length:span(x.period,'loop period'),phase=rational(x.phase??0,-512,512,'loop phase');
      const length=counts?T.mul(period,integer(counts.length)):span(x.length,'loop length');
      const cycles=counts?.length??Math.max(0,T.index(T.roundDown(T.div(T.sub(length,phase),period)))+1);
      check(cycles<=4096&&T.seconds(length)<=512,'Slice repetition exceeds its cycle or length budget');
      const starts=Array.from({length:cycles},(_,i)=>T.add(phase,T.mul(period,integer(i)))).filter(t=>T.compare(t,length)<0);
      const plan=I.repeat_plan(starts.map((_,i)=>counts?.[i]??child.hits.length),work);
      const windows=starts.map(t=>({first:lower(child.hits,T.sub(zero,t)),last:lower(child.hits,T.sub(length,t))}));
      const selected=I.visible(plan.rows,windows);
      check(selected.length<=24576,'Slice composition exceeds its hit budget');
      const hits=selected.map(({cycle,index})=>{
        const item=child.hits[index];
        return {...item,at:T.add(starts[cycle],item.at),path:name+'/'+cycle+'/'+item.path};
      });
      work=plan.work;
      charge(0);
      return {length,hits};
    }
    function cut(name,x){
      check(fields(x,['op','source','length','slots']),'Invalid slice cut-up');
      const child=resolve(x.source),length=span(x.length,'cut-up length'),keys=new Map();
      const intern=name=>{if(!keys.has(name))keys.set(name,keys.size);return keys.get(name);};
      const slots=distinct(list(x.slots,0,1024,'cut-up slots'));
      const ids=child.hits.map(x=>intern(x.hit));
      for(const row of slots)if(id(row?.pick))intern(row.pick);
      const picks=I.cut_indices(ids,slots.map(row=>id(row?.pick)?keys.get(row.pick):
        keys.size+(int(row?.pick,0,ids.length-1)?row.pick:ids.length)),keys.size);
      const hits=slots.map((row,i)=>{
        check(fields(row,['id','pick','beat','gate'])&&id(row.id),'Invalid cut-up slot');
        const item=child.hits[picks[i]-1];
        check(item&&(id(row.pick)||int(row.pick,0,child.hits.length-1)),
          'A cut-up slot needs an existing hit index or unambiguous hit ID');
        const at=rational(row.beat,0,512,'cut-up beat');
        check(T.compare(at,length)<0,'Cut-up hit exceeds its phrase');
        return {...item,at,gate:row.gate===undefined?item.gate:span(row.gate,'cut-up gate'),path:name+'/'+row.id+'/'+item.path};
      });
      charge(hits.length);
      return {length,hits};
    }
    function voice(name,x){
      check(fields(x,['op','source','slices','notes','gate','gain','play'])&&range(x.gain??1,0,2),'Invalid slice voicing');
      const child=resolve(x.source),swaps=new Map(table(x.slices??{},512,'slice substitutions'));
      for(const [a,b] of swaps)check(slices.has(a)&&slices.has(b),'Unknown slice in voicing');
      const notes=x.notes===undefined?[]:list(x.notes,1,512,'voicing notes');
      notes.forEach(midi);
      const gate=x.gate===undefined?null:span(x.gate,'voicing gate'),play=controls(x.play);
      charge(child.hits.length);
      const voiced=I.revoice(child.hits.map(({slice,velocity})=>({slice:names.indexOf(slice),velocity,note:0})),
        names.map(k=>names.indexOf(swaps.get(k)??k)),notes.length,x.gain??1);
      return {length:child.length,hits:voiced.map(({velocity,note,slice},i)=>{
        const row=child.hits[i];
        return {...row,path:name+'/'+row.path,slice:names[slice],note:notes[note]??row.note,gate:gate??row.gate,
          velocity,play:merge(row.play,play)};
      })};
    }
    function combine(name,x,sequence){
      check(fields(x,sequence?['op','sources','gap']:['op','layers']),'Invalid slice combination');
      const parts=sequence?list(x.sources,1,128,'sequence sources').map((source,i)=>[i,{source}]):table(x.layers,128,'stack layers');
      const gap=rational(x.gap??0,0,64,'sequence gap'),segments=[];
      check(parts.length,'A slice combination needs at least one part');
      let length=zero;
      for(const [k,row] of parts){
        check(fields(row,['source','at']),'Invalid slice stack layer');
        const child=resolve(row.source),at=sequence?(k===0?zero:T.add(length,gap)):rational(row.at??0,0,512,'stack offset');
        const end=T.add(at,child.length);
        segments.push({child,at,k});
        if(T.compare(end,length)>0)length=end;
      }
      const plan=I.assemble(segments.map(x=>x.child.hits.length),work);
      check(!plan.issue,plan.issue===1?'Slice composition exceeds its expansion budget':'Slice composition exceeds its hit budget');
      work=plan.work;
      const hits=plan.rows.map(({part,index})=>{
        const {child,at,k}=segments[part],item=child.hits[index];
        return {...item,at:T.add(at,item.at),path:name+'/'+k+'/'+item.path};
      });
      return {length,hits};
    }
    function resolve(name){
      if(cache.has(name))return cache.get(name);
      const x=bank.get(name);
      check(plain(x)&&!active.has(name)&&active.size<24,'Unknown, cyclic or too deeply nested slice pattern '+name);
      active.add(name);
      const operations={phrase,loop:repeat,additive:repeat,cut,voice,sequence:combine,stack:combine};
      check(Object.hasOwn(operations,x.op),'Unknown slice pattern operation '+x.op);
      const result=operations[x.op](name,x,x.op==='sequence'||x.op==='additive');
      check(T.seconds(result.length)<=512,'Slice pattern exceeds its length budget');
      result.hits.sort((a,b)=>T.compare(a.at,b.at));
      active.delete(name);cache.set(name,result);
      return result;
    }
    const score=resolve(source.output),render={...source.render},clock=compile(render.map);
    const length=encode(score.length),tail=rational(source.tail??0,0,120,'composition tail in seconds');
    render.duration??=encode(T.add(clock.resolve({beat:length}),tail));
    const keys=I.slice_ids(score.hits.map(({path})=>units(JSON.stringify([path]))),
      score.hits.map(({path})=>units(JSON.stringify([...path].reverse()))));
    const report=[];
    const rows=score.hits.map((row,i)=>{
      const {pad,note,articulation,play}=slices.get(row.slice);
      const id='sc-'+keys[i][0].toString(36)+'-'+keys[i][1].toString(36),beat=encode(row.at),pitch=row.note??note;
      const optional=pitch===undefined?{}:{note:pitch};
      report.push({id,beat,slice:row.slice,phrase:row.phrase,hit:row.hit,path:row.path,pad,sample:play.sample,
        ...(row.gate&&{gate:encode(row.gate)}),...optional});
      return {id,pad,time:{beat},velocity:row.velocity,...(articulation!==undefined&&{articulation}),...optional,
        ...(row.gate&&{until:{beat:encode(T.add(row.at,row.gate))}}),play:{...merge(play,row.play),...(row.gate&&{gate:true})}};
    });
    const value=validate({events:rows,options:render});
    return {value,...value,report:freeze({id:source.id,output:source.output,length,events:report})};
  };
}
