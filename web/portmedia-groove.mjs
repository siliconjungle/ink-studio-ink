const optional=(key,value)=>value===undefined?{}:{[key]:value};
const issues=['','Invalid measured groove onset or gate','Groove fit exceeds its lane budget','A groove needs at least one observed lane'];

export function grooveAPI({kernels,fields,plain,id,int,range,check,T,bank,audio,compile,freeze}){
  function fit(points,settings={}){
    check(Array.isArray(points)&&int(points.length,1,16384)&&fields(settings,['id','step','length','cycles','startBeat','map','tolerance']),
      'Groove fit needs measured notes and a reference grid');
    const {id:key='performance',step=.25,length=4,cycles=1,startBeat=0,map,tolerance=step*.48}=settings,I=kernels();
    const slots=range(step,.0625,4)&&range(length,step,128)&&I.slots(step,length);
    check(slots,'A groove needs an integral grid of up to 512 slots');
    const clock=compile(map);
    check(id(key)&&int(cycles,1,128)&&range(startBeat,0,65536)&&range(tolerance,1e-5,step/2),'Invalid source groove grid or fit tolerance');
    const names=[],ids=new Map();
    const rows=Array.from(points,x=>{
      check(fields(x,['lane','beat','time','velocity','durationBeats','duration','articulation','midi'])&&id(x.lane)&&
        (x.articulation===undefined||id(x.articulation))&&(x.midi===undefined||int(x.midi,0,127))&&
        (x.beat===undefined)!==(x.time===undefined)&&(x.duration===undefined||x.time!==undefined&&x.durationBeats===undefined)&&
        (x.velocity===undefined||range(x.velocity,1e-7,1)),'Invalid measured groove note');
      const at=x.time===undefined?null:T.read(x.time),beat=at?clock.sample(x.time).beat:x.beat;
      const until=x.duration!==undefined;
      const gate=until?clock.sample(T.seconds(T.add(at,T.read(x.duration)))).beat:x.durationBeats;
      check(range(beat,-128,1e6)&&(until||gate===undefined||range(gate,1e-5,64)),issues[1]);
      if(!ids.has(x.lane))ids.set(x.lane,names.push(x.lane)-1);
      return {lane:ids.get(x.lane),beat,velocity:x.velocity??-1,gate:gate??-1,until};
    });
    const grid={step,length,cycles,startBeat,tolerance};
    const result=I.fit(rows,{...grid,slots});
    check(!result.issue,issues[result.issue]);
    const details=x=>({offset:x.offset,...(x.velocity>0&&{velocity:x.velocity}),...(x.gate>0&&{length:x.gate}),
      ...optional('articulation',points[x.index].articulation),...optional('midi',points[x.index].midi)});
    const measured=result.measured.map(x=>({lane:names[x.lane],beat:x.beat,slot:x.slot,cycle:x.cycle,...details(x)}));
    const lanes=Object.fromEntries(result.lanes.map(x=>[names[x.lane],x.cells.map(({gate,...cell})=>({...cell,...(gate>0&&{length:gate})}))]));
    const value=freeze({format:'ink-studio/performance-groove',version:1,id:key,step,length,lanes});
    const takeLanes=Object.fromEntries(result.lanes.map(x=>[names[x.lane],x.events.map(e=>({id:'hit-'+e.ordinal,beat:e.stamp,...details(e)}))]));
    const take=freeze({format:'ink-studio/performance-take',version:1,id:key,step,length:result.duration,lanes:takeLanes});
    return {value,take,report:{...grid,outside:result.outside,unmatched:result.unmatched,measured}};
  }
  function extractGroove(sources,settings={}){
    check(plain(sources)&&int(Object.keys(sources).length,1,32)&&Object.keys(sources).every(id)&&
      fields(settings,['grid','detect','gate'])&&plain(settings.detect??{})&&fields(settings.gate??{},['relative','floor','hold','max']),
      'Audio groove extraction needs named audio lanes and valid analysis settings');
    const gate={relative:.13,floor:.005,hold:.018,max:.7,...settings.gate};
    check(range(gate.relative,.01,.95)&&range(gate.floor,0,.5)&&range(gate.hold,.003,.5)&&range(gate.max,.02,10)&&
      gate.hold<=gate.max,'Invalid audible-length measurement settings');
    const rows=[];
    let size=0;
    for(const [key,input] of Object.entries(sources)){
      const tagged=plain(input)&&Object.hasOwn(input,'audio');
      const lane=tagged?input.lane??key:key,articulation=tagged?input.articulation:undefined;
      check(!tagged||fields(input,['audio','lane','articulation'])&&id(lane)&&(articulation===undefined||id(articulation)),
        'Invalid audio performance lane or articulation');
      const source=audio(tagged?input.audio:input),{sampleRate,channels,samples}=source;
      size+=samples.length;
      check(size<=32e6,'Audio groove source exceeds its sample budget');
      const result=kernels().observe({rate:sampleRate,channels,frames:samples.length/channels,samples:Array.from(samples)},
        bank.detection(source,settings.detect),gate);
      bank.checkAttacks(result.count);
      const time=numerator=>({numerator,denominator:sampleRate});
      for(const {start,duration,velocity} of result.notes)rows.push({lane,time:time(start),velocity,
        ...(duration>0&&{duration:time(duration)}),...optional('articulation',articulation)});
      check(rows.length<=16384,'Groove extraction exceeds its note budget');
    }
    const result=fit(rows,settings.grid);
    return {...result,report:{...result.report,gate,source:'audio'}};
  }
  return {extractGroove,fit};
}
