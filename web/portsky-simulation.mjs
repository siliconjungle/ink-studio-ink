// Simulation callbacks, transactional snapshots and host typed-array storage.
export function simulation(I,load){
  const finite=Number.isFinite, clamp=I.clamp, name=s=>typeof s==='string'&&/^[a-zA-Z][\w./-]{0,127}$/.test(s)&&!['constructor','prototype','__proto__'].includes(s);
  const record=v=>v!==null&&typeof v==='object'&&!Array.isArray(v);
  const vector=(v,n)=>Array.isArray(v)&&v.length===n&&v.every(finite);
  function check(ok,message){if(!ok)throw new RangeError(message);}
  function copy(value,budget={left:4000000}) {
    check(--budget.left>=0,'Ecology state exceeds serialization budget');
    if(value===null||typeof value==='string'||typeof value==='boolean')return value;
    if(typeof value==='number'){check(finite(value),'Ecology state must be finite');return value;}
    if(Array.isArray(value)||ArrayBuffer.isView(value))return Array.from(value,v=>copy(v,budget));
    check(record(value)&&(Object.getPrototypeOf(value)===Object.prototype||Object.getPrototypeOf(value)===null),'Ecology state must use plain serializable records');
    return Object.fromEntries(Object.entries(value).map(([key,v])=>{check(!['__proto__','constructor','prototype'].includes(key),'Unsafe ecology state key');return [key,copy(v,budget)];}));
  }
  function create(options={}) {
    const {width=32,height=32,cellSize=1,origin:requestedOrigin=[0,0],step=.1,seed=17,maxEvents=1024,maxContacts=256}=options;
    const origin=Array.isArray(requestedOrigin)?requestedOrigin.slice():requestedOrigin;
    check(Number.isSafeInteger(width)&&width>0&&Number.isSafeInteger(height)&&height>0&&width*height<=65536&&
      finite(cellSize)&&cellSize>0&&vector(origin,2)&&finite(step)&&step>=.01&&step<=1&&Number.isSafeInteger(seed)&&
      Number.isSafeInteger(maxEvents)&&maxEvents>0&&maxEvents<=100000&&Number.isSafeInteger(maxContacts)&&maxContacts>0&&maxContacts<=4096,'Invalid ecology domain or budget');
    const N=width*height, definitions={}, specs=options.processes??[], names=new Set();
    check(Array.isArray(specs)&&specs.length<=32,'Invalid ecology process list');
    function schema(key,spec) {
      check(name(key)&&record(spec)&&finite(spec.min??0)&&finite(spec.max??1)&&(spec.min??0)<(spec.max??1)&&
        finite(spec.default??0)&&(spec.default??0)>=(spec.min??0)&&(spec.default??0)<=(spec.max??1),'Invalid ecology channel '+key);
      const next={min:spec.min??0,max:spec.max??1,default:spec.default??0};
      if(definitions[key])check(JSON.stringify(definitions[key])===JSON.stringify(next),'Conflicting ecology channel '+key);
      else definitions[key]=Object.freeze(next);
    }
    for(const spec of specs){
      check(record(spec)&&name(spec.id)&&!names.has(spec.id)&&(typeof spec.step==='function'||typeof spec.create==='function'||typeof spec.contact==='function'),'Invalid or duplicate ecology process');
      names.add(spec.id);for(const [key,s]of Object.entries(spec.channels??{}))schema(key,s);
    }
    for(const [key,s]of Object.entries(options.channels??{}))schema(key,s);
    const channels=Object.keys(definitions);check(channels.length>0&&channels.length<=24,'Ecology needs one to 24 channels');
    const materials=copy(options.materials??{default:{}}), materialNames=Object.keys(materials);
    check(materialNames.length>0&&materialNames.length<=256&&materialNames.every(name),'Invalid ecology materials');
    check(Object.values(materials).every(record)&&record(options.environment??{}),'Invalid ecology material or environment');
    for(const row of Object.values(materials))for(const [field,value]of Object.entries(row))check(definitions[field]&&finite(value)&&value>=definitions[field].min&&value<=definitions[field].max,'Invalid material channel '+field);
    const materialAt=options.materialAt??(()=>materialNames[0]),heightAt=options.heightAt??(()=>0);
    check(typeof materialAt==='function'&&typeof heightAt==='function','Ecology habitat needs material and height samplers');
    const grid={width,height,size:cellSize,x:origin[0],z:origin[1]};
    const types=[], points=new Float32Array(N*3), initial={}, fields={}, revisions=new Float64Array(N);
    for(const key of channels)initial[key]=new Float32Array(N);
    let cellIndex=0;
    for(let first=0;first<N;first+=1024)for(const {x,z} of I.centers(grid,first,Math.min(1024,N-first))){
      const i=cellIndex++;
      const material=materialAt(x,z),y=heightAt(x,z);check(materialNames.includes(material)&&finite(y),'Invalid ecology habitat sample');
      types.push(material);points.set([x,y,z],i*3);
      for(const key of channels)initial[key][i]=materials[material][key]??definitions[key].default;
    }
    check(points.every(finite)&&channels.every(k=>initial[k].every(finite)),'Ecology domain exceeds finite storage');
    for(const key of channels)fields[key]=initial[key].slice();
    let signature=2166136261;
    function hash(input){
      for(let i=0;i<input.length;i+=4096){
        const chunk=input.slice(i,i+4096);
        const codes=typeof chunk==='string'?Array.from({length:chunk.length},(_,j)=>chunk.charCodeAt(j)):Array.from(chunk);
        signature=I.signature(signature,codes);
      }
    }
    hash(JSON.stringify({width,height,cellSize,origin,definitions,types,processes:specs.map(p=>[p.id,p.version??1])}));
    hash(new Uint8Array(points.buffer));
    for(const key of channels)hash(new Uint8Array(initial[key].buffer));
    const initialEnvironment=copy(options.environment??{});
    let time=0,tick=0,acc=0,version=1,randomState=(seed>>>0)||1,serial=0,environment=copy(initialEnvironment),busy=false;
    const events=[],contacts=[],seen=new Set(),runtimes=[];
    revisions.fill(version);
    const index=(p)=>{
      check(vector(p,3),'Ecology sampling needs a world XYZ point');
      return I.index(grid,p[0],p[2]);
    };
    function cell(i){check(Number.isSafeInteger(i)&&i>=0&&i<N,'Invalid ecology cell');return i;}
    function channel(key){check(Object.hasOwn(definitions,key),'Unknown ecology channel '+key);return key;}
    const point=i=>Array.from(points.subarray(cell(i)*3,i*3+3));
    function disc(p,radius){
      check(vector(p,3)&&finite(radius)&&radius>=0,'Invalid ecology contact footprint');
      return I.disc(grid,p[0],p[2],radius);
    }
    function random(){
      const next=I.random(randomState);
      randomState=next.state;
      return next.value;
    }
    let edges;
    function eachEdge(fn){
      edges??=I.edges(grid);
      for(const {a,b} of edges)fn(a,b);
    }
    function emit(event){if(events.length===maxEvents)events.shift();events.push(copy(event));}
    function idle(){check(!busy,'Ecology mutations cannot reenter a process');}
    function context(work,pending,output,id){
      const read=(key,i)=>work[channel(key)][cell(i)];
      const current=(key,i)=>pending.get(key)?.get(i)??read(key,i);
      function set(key,i,value){channel(key);cell(i);const s=definitions[key];check(finite(value)&&value>=s.min-1e-6&&value<=s.max+1e-6,'Invalid ecology value for '+key);check(finite(Math.fround(value)),'Ecology value exceeds finite storage');if(!pending.has(key))pending.set(key,new Map());pending.get(key).set(i,clamp(value,s.min,s.max));}
      return Object.freeze({count:N,width,height,cellSize,time:time+step,tick:tick+1,dt:step,
        environment:Object.freeze(copy(environment)),point,cell:index,cellsInDisc:disc,eachEdge,random,
        material:i=>types[cell(i)],initial:(key,i)=>initial[channel(key)][cell(i)],read,
        set,add(key,i,amount){check(finite(amount),'Invalid ecology delta');const s=definitions[channel(key)];set(key,i,clamp(current(key,i)+amount,s.min,s.max));},
        transfer(key,from,to,amount){check(finite(amount)&&amount>=0&&from!==to,'Invalid ecology transfer');const s=definitions[channel(key)];
          const value=I.limit(amount,current(key,from),current(key,to),s.min,s.max);set(key,from,current(key,from)-value);set(key,to,current(key,to)+value);return value;},
        emit(kind,data={}){check(name(kind),'Invalid ecology event kind');check(record(data),'Ecology event data must be a record');output.push({...copy(data),kind,process:id,time:time+step,tick:tick+1});}
      });
    }
    function flush(work,pending){for(const[key,rows]of pending)for(const[i,value]of rows)work[key][i]=value;}
    const domain=Object.freeze({width,height,count:N,cellSize,origin:Object.freeze(origin.slice()),point,cell:index,
      read:(key,i)=>fields[channel(key)][cell(i)],initial:(key,i)=>initial[channel(key)][cell(i)]});
    for(const spec of specs){
      const runtime=spec.create?spec.create(domain):{step:spec.step??(()=>{}),contact:spec.contact,save:()=>null,restore(value){check(value===null,'Unexpected stateless process state');},reset(){}};
      check(runtime&&typeof runtime.step==='function'&&typeof runtime.save==='function'&&typeof runtime.restore==='function'&&typeof runtime.reset==='function','Stateful ecology processes need save, restore and reset');
      runtimes.push({id:spec.id,runtime});
    }
    function run(){
      const saved=runtimes.map(p=>p.runtime.save()),rng=randomState,work=Object.fromEntries(channels.map(k=>[k,fields[k].slice()])),output=[];
      const ready=I.contacts(contacts.map(c=>c.time),time,step).map(i=>contacts[i]);
      busy=true;
      try{
        for(const contact of ready){
          const pending=new Map(),ctx=context(work,pending,output,'contact');
          for(const i of disc(contact.p,contact.radius))for(const[key,value]of Object.entries(contact.values??{}))ctx.set(key,i,value);
          flush(work,pending);
          for(const p of runtimes)if(p.runtime.contact){const edits=new Map();p.runtime.contact(context(work,edits,output,p.id),contact);flush(work,edits);}
          output.push({kind:'contact',type:contact.type,id:contact.id,p:contact.p,time:time+step,tick:tick+1});
        }
        for(const p of runtimes){const pending=new Map();p.runtime.step(context(work,pending,output,p.id),step);flush(work,pending);}
      }catch(error){randomState=rng;runtimes.forEach((p,i)=>p.runtime.restore(saved[i]));throw error;}finally{busy=false;}
      const changed=[];
      for(let start=0;start<N;start+=1024){
        const end=Math.min(start+1024,N);
        const rows=channels.map(k=>({before:Array.from(fields[k].subarray(start,end)),after:Array.from(work[k].subarray(start,end))}));
        changed.push(...I.edits(start,end-start,rows));
      }
      if(changed.length){version++;for(const i of changed)revisions[i]=version;}
      for(const key of channels)fields[key].set(work[key]);
      time+=step;tick++;
      for(let i=contacts.length-1;i>=0;i--)if(contacts[i].time<=time+1e-9)contacts.splice(i,1);
      for(const event of output)emit(event);
    }
    function contact(raw){
      idle();check(record(raw)&&name(raw.type)&&vector(raw.p,3)&&finite(raw.radius??0)&&(raw.radius??0)>=0,'Invalid ecology contact');
      const id=raw.id??'contact-'+serial,at=raw.time??time;
      check(typeof id==='string'&&id.length>0&&id.length<=256&&finite(at)&&at>=time-1e-9,'Invalid ecology contact identity or time');
      if(seen.has(id))return false;
      check(contacts.length<maxContacts,'Ecology contact budget exceeded');
      check(record(raw.values??{}),'Ecology contact values must be a record');
      for(const[key,value]of Object.entries(raw.values??{})){const s=definitions[channel(key)];check(finite(value)&&value>=s.min&&value<=s.max,'Invalid ecology contact value');}
      const row=copy({...raw,id,time:at,radius:raw.radius??0});contacts.push(row);seen.add(id);serial++;
      if(seen.size>4096)seen.delete(seen.values().next().value);return true;
    }
    function update(dt){idle();check(finite(dt)&&dt>=0&&dt<=.25,'Ecology update needs a step in [0, 0.25]');acc+=dt;while(I.due(acc,step)){try{run();}catch(error){acc=step;throw error;}acc=I.advance(acc,step);}}
    function reset(){idle();for(const key of channels)fields[key].set(initial[key]);for(const p of runtimes)p.runtime.reset();time=0;tick=0;acc=0;serial=0;environment=copy(initialEnvironment);randomState=(seed>>>0)||1;contacts.length=0;events.length=0;seen.clear();version++;revisions.fill(version);}
    function snapshot(){idle();return copy({format:'ink-ecology/1',signature,time,tick,acc,serial,randomState,environment,
      fields,processes:runtimes.map(p=>({id:p.id,state:p.runtime.save()})),contacts,events,seen:[...seen]});}
    function restore(raw){
      idle();const s=copy(raw);check(s.format==='ink-ecology/1'&&s.signature===signature&&finite(s.time)&&s.time>=0&&Number.isSafeInteger(s.tick)&&s.tick>=0&&
        finite(s.acc)&&s.acc>=0&&s.acc<step+.25&&Number.isSafeInteger(s.serial)&&s.serial>=0&&Number.isSafeInteger(s.randomState)&&s.randomState>=-2147483648&&s.randomState<=4294967295,'Incompatible ecology snapshot');
      check(record(s.fields)&&Object.keys(s.fields).length===channels.length&&channels.every(k=>Array.isArray(s.fields[k])&&s.fields[k].length===N&&s.fields[k].every(v=>finite(v)&&v>=definitions[k].min-1e-6&&v<=definitions[k].max+1e-6)),'Invalid ecology snapshot channels');
      check(Array.isArray(s.processes)&&s.processes.length===runtimes.length&&s.processes.every((p,i)=>p.id===runtimes[i].id)&&Array.isArray(s.contacts)&&s.contacts.length<=maxContacts&&Array.isArray(s.events)&&s.events.length<=maxEvents&&Array.isArray(s.seen)&&s.seen.length<=4096&&record(s.environment),'Invalid ecology snapshot processes or events');
      for(const c of s.contacts){check(name(c.type)&&vector(c.p,3)&&finite(c.time)&&c.time>=s.time&&finite(c.radius)&&c.radius>=0&&typeof c.id==='string'&&record(c.values??{}),'Invalid saved ecology contact');
        for(const [key,v]of Object.entries(c.values??{}))check(definitions[key]&&finite(v)&&v>=definitions[key].min&&v<=definitions[key].max,'Invalid saved ecology contact value');}
      check(s.seen.every(id=>typeof id==='string'&&id.length>0&&id.length<=256)&&s.events.every(record),'Invalid saved ecology event records');
      const old=runtimes.map(p=>p.runtime.save());
      try{runtimes.forEach((p,i)=>p.runtime.restore(s.processes[i].state));}catch(error){runtimes.forEach((p,i)=>p.runtime.restore(old[i]));throw error;}
      for(const key of channels)fields[key].set(s.fields[key]);time=s.time;tick=s.tick;acc=s.acc;serial=s.serial;randomState=s.randomState;environment=s.environment;
      contacts.splice(0,contacts.length,...s.contacts);events.splice(0,events.length,...s.events);seen.clear();for(const id of s.seen)seen.add(id);version++;revisions.fill(version);
    }
    return Object.freeze({width,height,cellSize,origin:Object.freeze(origin.slice()),count:N,step,channels:Object.freeze(channels.slice()),
      definitions:Object.freeze(definitions),processes:Object.freeze(specs.map(p=>p.id)),point,cell:index,cellsInDisc:disc,read:(key,i)=>fields[channel(key)][cell(i)],initial:(key,i)=>initial[channel(key)][cell(i)],
      sample(p){const i=index(p);return i<0?null:{cell:i,point:point(i),material:types[i],values:Object.fromEntries(channels.map(k=>[k,fields[k][i]]))};},
      contact,update,reset,snapshot,restore,drainEvents:()=>events.splice(0),
      changes(since=0){return {version,cells:I.revisions(Array.from(revisions),+since)};},
      setEnvironment(patch){idle();check(record(patch),'Ecology environment must be a record');environment={...environment,...copy(patch)};},
      get stats(){return {time,tick,version,contacts:contacts.length,events:events.length,cells:N,processes:runtimes.length};}
    });
  }
  function diffusion({id,field,rate=.5}={}){
    check(name(id)&&name(field)&&finite(rate)&&rate>=0,'Invalid ecology diffusion');
    return {id,step(ctx,h){
      const k=I.diffusion(rate,h,ctx.cellSize);
      ctx.eachEdge((a,b)=>{
        const {active,forward,amount}=I.transfer(ctx.read(field,a),ctx.read(field,b),k);
        if(active)ctx.transfer(field,forward?a:b,forward?b:a,amount);
      });
    }};
  }
  const fire=({id='fire',seed=71}={})=>{
    if(!Number.isSafeInteger(seed))throw new RangeError('Fire needs an integer seed');
    return {id,version:1,channels:{fuel:{},heat:{},char:{},moisture:{},burning:{}},create(domain){
      let rng=(seed>>>0)||1,context=null;
      const random=()=>{const draw=I.random(rng);rng=draw.state;return draw.value;};
      const eco=load('KIT.play.eco')({width:domain.width,height:domain.height,origin:domain.origin,cellSize:domain.cellSize,random});
      const lastHeat=new Float32Array(domain.count),lastFuel=new Float32Array(domain.count),capacity=new Float32Array(domain.count);
      const read=(key,x,z)=>{const i=domain.cell([x,0,z]);return i<0?0:context?context.read(key,i):domain.read(key,i);};
      const realm={bed:(x,z)=>{const i=domain.cell([x,0,z]);return i<0?0:domain.point(i)[1];},
        fuel:(x,z)=>{const i=domain.cell([x,0,z]);return i<0?0:capacity[i];},
        available:(x,z)=>read('fuel',x,z),moisture:(x,z)=>read('moisture',x,z)};
      function climate(ctx){
        const env={winter:ctx.environment.winter??0,rain:ctx.environment.rain??0,wx:ctx.environment.wx??0,wz:ctx.environment.wz??0};
        if(!Object.values(env).every(Number.isFinite))throw new RangeError('Fire climate values must be finite numbers');
        return I.climate(env);
      }
      function reset(){context=null;rng=(seed>>>0)||1;eco.reset(realm);lastHeat.fill(0);for(let i=0;i<domain.count;i++)capacity[i]=lastFuel[i]=domain.initial('fuel',i);}
      reset();
      return {reset,
        contact(ctx,event){
          context=ctx;
          try{
            for(const i of ctx.cellsInDisc(event.p,event.radius)){
              const fuel=ctx.read('fuel',i);
              if(I.ignition(fuel,lastFuel[i])){capacity[i]=Math.max(capacity[i],fuel);eco.setCell(i,{burn:0,fuel:capacity[i]});}
              if(event.values?.heat!==undefined)eco.setCell(i,{heat:event.values.heat});
            }
            if(event.type==='ignite')eco.ignite(event.p[0],event.p[2],event.radius,climate(ctx).rain);
          }
          finally{context=null;}
        },
        step(ctx,h){
          context=ctx;
          try{
            // The legacy fraction tracks a burn cycle; shared fuel and char own
            // consumption and persistent damage across material/renderer types.
            const before=new Float32Array(domain.count);
            for(let i=0;i<domain.count;i++){
              const heat=ctx.read('heat',i),fuel=ctx.read('fuel',i);
              if(I.ignition(fuel,lastFuel[i])){capacity[i]=Math.max(capacity[i],fuel);eco.setCell(i,{burn:0,fuel:capacity[i]});}
              if(I.changed(heat,lastHeat[i]))eco.setCell(i,{heat});
              before[i]=eco.sampleCell(i).burn;
            }
            eco.update(h,climate(ctx));
            for(let i=0;i<domain.count;i++){
              const state=eco.sampleCell(i),oldFuel=ctx.read('fuel',i);
              const delta=I.burn(oldFuel,before[i],state.burn,capacity[i],state.heat,!!state.burning);
              ctx.set('fuel',i,delta.fuel);
              ctx.add('char',i,delta.charred);
              ctx.set('heat',i,delta.heat);
              ctx.set('burning',i,delta.burning);
              if(delta.exhausted)ctx.emit('fuel-exhausted',{cell:i,p:ctx.point(i)});
              lastHeat[i]=delta.heat;
              lastFuel[i]=delta.fuel;
            }
          }finally{context=null;}
        },
        save(){return {rng,solver:eco.capture(),lastHeat:lastHeat.slice(),lastFuel:lastFuel.slice(),capacity:capacity.slice()};},
        restore(state){
          if(!state||!Number.isSafeInteger(state.rng)||state.rng<-2147483648||state.rng>4294967295||state.lastHeat?.length!==domain.count||state.lastFuel?.length!==domain.count||state.capacity?.length!==domain.count||
            !Array.from(state.capacity).every(v=>Number.isFinite(v)&&v>=0&&v<=1)||
            !Array.from(state.lastHeat).every(v=>Number.isFinite(v)&&v>=0&&v<=1)||!Array.from(state.lastFuel).every(v=>Number.isFinite(v)&&v>=0&&v<=1))throw new RangeError('Invalid ecology fire state');
          eco.restore(state.solver);rng=state.rng;lastHeat.set(state.lastHeat);lastFuel.set(state.lastFuel);capacity.set(state.capacity);context=null;
        }
      };
    }};
  };
  return {create,diffusion,fire};
}
