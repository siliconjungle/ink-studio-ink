const ratio=(n,d)=>[BigInt(n),BigInt(d)];
const safe=BigInt(Number.MAX_SAFE_INTEGER);
const validName=x=>/^[A-Za-z][\w.-]{0,31}$/.test(x)&&x!=='constructor'&&x!=='prototype';

export function installStems({I,T,register,mediaTime,plain,range,int,fail,audio,layout,setup,windowData,events}){
  const only=(row,keys)=>plain(row)&&Object.keys(row).every(key=>keys.includes(key));
  function lane(name,row,extra){
    if(!only(row,['attack','release','threshold','resetThreshold',extra]))
      throw new TypeError('Invalid stem follower settings for '+name);
    const {attack=.01,release=.12,threshold,resetThreshold=threshold}=row;
    if(!range(attack,0,60)||!range(release,0,60)||threshold!==undefined&&!range(threshold,.000001,2)||
        resetThreshold!==undefined&&(threshold===undefined||!range(resetThreshold,.000001,threshold)))
      fail('Invalid stem follower timing or thresholds for '+name);
    return {name,params:{attack,release,enabled:threshold!==undefined,threshold:threshold??0,reset:resetThreshold??0}};
  }
  function prepare(name,input,settings,rate){
    if(!only(settings,['channel','offset','envelope','bands','fft']))throw new TypeError('Invalid analysis settings for stem '+name);
    const source=audio(input),hz=source.sampleRate;
    const {channel='all',offset=0,envelope={},bands={},fft={}}=settings;
    const start=T.read(offset),startSeconds=T.seconds(start);
    if(!range(startSeconds,-1e9,1e9)||!plain(bands)||Object.keys(bands).length>24||
        !Object.keys(bands).every(k=>k!=='envelope'&&validName(k))||!only(fft,['size','window']))
      fail('Invalid stem offset, FFT settings or band names for '+name);
    const lanes=[lane('envelope',envelope,'measure'),...Object.entries(bands).map(([key,row])=>lane(key,row,'hz'))];
    const mode=envelope.measure??'rms',take=layout(source,channel);
    if(!['peak','rms'].includes(mode))fail('Stem envelope needs rms or peak measurement');
    const stepRate=Math.min(rate,hz),frames=source.samples.length/source.channels;
    const count=Math.ceil(frames*stepRate/hz),duration=ratio(frames,hz),endSeconds=T.seconds(T.add(start,duration));
    if(endSeconds>1e9)fail('Stem exceeds the media time range');
    const ranges=Object.fromEntries(Object.entries(bands).map(([k,v])=>[k,v.hz]));
    const scan=lanes.length>1&&setup(hz,{...fft,bands:ranges},Math.ceil(hz/stepRate),take.length);
    const reads=channel==='mix'?source.channels:take.length;
    const spectral=scan?scan.n*(reads+take.length*Math.log2(scan.n))+
      take.length*scan.rows.reduce((sum,[,a,b])=>sum+Math.max(0,b-a),0):0;
    return {name,source,hz,lanes,start,startSeconds,duration,endSeconds,stepRate,frames,count,peak:mode==='peak',
      take,scan,work:frames*reads+count*spectral};
  }
  function analyze(stem,triggers){
    const {name,source,hz,lanes,start,duration,stepRate,frames,count,peak,take,scan}=stem;
    for(const lane of lanes){
      lane.values=new Float64Array(count+1);
      lane.gates=new Uint8Array(count+1);
    }
    let first=0;
    for(let j=1;j<=count;j++){
      const last=j===count,end=last?frames:Math.floor(j*hz/stepRate);
      const targets=new Float64Array(lanes.length);
      for(const c of take){
        const data=windowData(source,first,end-first,[c]);
        targets[0]=I.stem_energy(Array.from(data),targets[0],peak);
        if(scan){
          const samples=windowData(source,end-scan.n,scan.n,[c]);
          const bins=I.spectrum(Array.from(samples),scan.plan,false);
          scan.rows.forEach(([,a,b],i)=>{targets[i+1]=Math.max(targets[i+1],I.band(bins.slice(a,b)));});
        }
      }
      targets[0]=I.envelope(targets[0],(end-first)*take.length,peak);
      const dt=last?frames/hz-(j-1)/stepRate:1/stepRate;
      lanes.forEach(({name:signal,params,values,gates},i)=>{
        const was=!!gates[j-1];
        const {level,open}=I.follow(params,values[j-1],targets[i],was,stepRate,dt,last);
        values[j]=level;
        gates[j]=Number(open);
        if(was||!open)return;
        const point=T.add(start,last?duration:ratio(j,stepRate)),[n,d]=point;
        if(n<0n)return;
        if(triggers.length>=65536)fail('Stem controls exceed the trigger budget');
        triggers.push({time:T.seconds(point),...(n<=safe&&d<=safe&&{timecode:{numerator:Number(n),denominator:Number(d)}}),
          kind:'pulse',channel:'stem:'+name+':'+signal,value:{stem:name,signal,level}});
      });
      first=end;
    }
  }
  function sampleStem({start,startSeconds,duration,endSeconds,count,stepRate,lanes},time,exact){
    const elapsed=exact&&T.sub(exact,start);
    const finished=elapsed?T.compare(elapsed,duration)>=0:time>=endSeconds;
    let index=count,tail=0;
    if(finished)tail=Math.max(0,elapsed?T.seconds(T.sub(elapsed,duration)):time-endSeconds);
    else if(elapsed)index=T.index(T.roundDown(T.mul(elapsed,ratio(stepRate,1))));
    else{
      const step=I.step(time,startSeconds,stepRate);
      index=step.index;
      if(step.check&&time<T.seconds(T.add(start,ratio(index,stepRate))))index--;
    }
    index=Math.max(0,Math.min(count,index));
    const bands={},gates={};
    let envelope;
    for(const {name,params,values,gates:history} of lanes){
      const {level,open}=I.release(params,values[index],!!history[index],tail);
      if(name==='envelope')envelope=level;
      else bands[name]=level;
      gates[name]=open;
    }
    return {envelope,bands,gates};
  }
  function stemControls(stems,settings={},{rate=60}={}){
    if(!plain(stems)||!int(Object.keys(stems).length,1,16)||!Object.keys(stems).every(validName)||
        !plain(settings)||!Object.keys(settings).every(k=>Object.hasOwn(stems,k))||!int(rate,1,240))
      fail('Stem controls need 1 to 16 named stems, valid settings, and a fixed analysis rate');
    const prepared=Object.entries(stems).map(([k,v])=>prepare(k,v,Object.hasOwn(settings,k)?settings[k]:{},rate));
    if(prepared.reduce((n,s)=>n+(s.count+1)*s.lanes.length,0)>6e6||prepared.reduce((n,s)=>n+s.work,0)>1.6e9)
      fail('Stem controls exceed the analysis budget');
    const triggers=[];
    for(const stem of prepared)analyze(stem,triggers);
    const recording=events.recording({events:triggers}),replay=events.inputReplay(recording);
    function sample(options={}){
      const {pulses,report}=replay.sample(options);
      const exact=options.take&&T.sub(T.requireFrame(options.take).start,T.read(options.offset??0));
      const value=Object.fromEntries(prepared.map(s=>[s.name,sampleStem(s,report.sampleTime,exact)]));
      return {value,events:pulses,recording,report:{...report,rate}};
    }
    return Object.freeze({sample,recording});
  }
  register('stemControls',stemControls);
  register('operations.audio%2EstemControls.instantiate',()=>{
    let controls,sources,config,rate;
    const run=({stems,settings,options},{time,take})=>{
      if(stems!==sources||settings!==config||options.rate!==rate){
        controls=stemControls(stems,settings,options);
        sources=stems;
        config=settings;
        rate=options.rate;
      }
      return controls.sample(mediaTime(time,take,options));
    };
    run.clear=()=>{controls=sources=config=rate=undefined;};
    return run;
  });
}
