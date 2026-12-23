import {controls,expressionValidator} from './portmusic-expression.mjs';
import {numberValue} from './numeric-values.mjs';

const record=x=>x&&typeof x==='object'&&[Object.prototype,null].includes(Object.getPrototypeOf(x));
const fields=(x,keys)=>record(x)&&Object.keys(x).every(k=>keys.includes(k));
const id=x=>typeof x==='string'&&/^[a-z][a-z0-9_-]{0,47}$/i.test(x)&&!['constructor','prototype','__proto__'].includes(x);
const bounded=(n,a,b)=>Number.isFinite(n)&&n>=a&&n<=b;
const integer=(n,a,b)=>Number.isSafeInteger(n)&&bounded(n,a,b);
const degreesOK=values=>Array.isArray(values)&&values.length>0&&values.length<=72&&Array.from(values).every(d=>integer(d,-35,36));
const check=(ok,message)=>{if(!ok)throw new RangeError(message);};
const ranges={delay:[-.125,.125],gate:[.05,2],bend:[-1200,1200],glide:[0,2],vibrato:[0,100],offset:[0,5],
  brightness:[0,1],attackFade:[0,.5],releaseLimit:[0,8],...Object.fromEntries(controls.map(k=>[k,[0,1]]))};
const noteFields=['id','beat','duration','degree','velocity','play','midi'];
const playFields=[...Object.keys(ranges),'retrigger','articulation','curves'];
const pack=events=>events.map(({beat,duration,degree,velocity})=>({beat,duration,degree,velocity}));

export function installMotif(I,provide,original){
  // Timecode decoding accepts arbitrarily precise decimal rationals. Studio
  // also owns the WeakSet behind data.isImmutable. Keep both boundaries live.
  const real=value=>{
    const T=original('KIT.procedural.takeTime');
    return T.seconds(T.read(value));
  };
  const validate=expressionValidator(I);
  const key=parts=>I.seed(Array.from(JSON.stringify(parts),ch=>ch.charCodeAt(0)));
  function play(raw){
    check(fields(raw,playFields)&&Object.entries(ranges).every(([k,r])=>raw[k]===undefined||bounded(raw[k],...r))&&
      (raw.retrigger===undefined||integer(raw.retrigger,1,8))&&(raw.articulation===undefined||id(raw.articulation)),
      'Invalid note expression');
    return {...raw,...(raw.curves!==undefined&&{curves:validate(raw.curves)})};
  }
  function motif(raw){
    check(fields(raw,['id','length','events'])&&(raw.id===undefined||id(raw.id))&&
      Array.isArray(raw.events)&&raw.events.length<=512,'A motif needs a length and up to 512 events');
    const length=real(raw.length);
    check(bounded(length,.0625,256),'Motif length must be .0625 to 256 beats');
    const events=Array.from(raw.events,(r,i)=>{
      check(fields(r,noteFields)&&(r.id===undefined||id(r.id)),'Invalid motif event');
      const n={beat:real(r.beat),duration:real(r.duration),degree:r.degree??1,velocity:r.velocity??.8};
      check(Number.isFinite(n.degree)&&Number.isFinite(n.velocity)&&(r.midi===undefined||Number.isFinite(r.midi))&&
        I.valid(n,length,r.midi??0),'Motif event falls outside its length, degree, pitch, or velocity range');
      return {id:r.id??'note-'+i,...n,...(r.midi!==undefined&&{midi:r.midi}),...(r.play!==undefined&&{play:play(r.play)})};
    }).sort((a,b)=>a.beat-b.beat);
    check(new Set(events.map(r=>r.id)).size===events.length&&I.sequential(pack(events)),
      'Motif notes need unique IDs and cannot overlap within one voice');
    return original('KIT.procedural.data.freeze')({...(raw.id&&{id:raw.id}),length,events});
  }
  function inspect(raw){
    const {length,events}=motif(raw);
    const stats=I.inspect(pack(events),length);
    return {length,count:stats.count,density:stats.density,occupied:stats.occupied,
      contour:stats.contour,accents:stats.accents,offbeats:stats.offbeats};
  }
  function vary(source,operations=[],seed=0){
    check(Array.isArray(operations)&&operations.length<=16&&Number.isSafeInteger(seed),'Invalid motif edits or seed');
    let value=motif(source);
    for(const [index,op] of Array.from(operations).entries()){
      check(record(op),'Motif operations need named settings');
      const {events,length}=value,rows=pack(events),rng=key(['motif',seed,index]);
      let amount=0,changes;
      switch(op.type){
        case 'repeat':{
          check(fields(op,['type','count'])&&integer(op.count,1,16)&&length*op.count<=256&&events.length*op.count<=512,
            'Invalid motif repeat count');
          const ids=new Set(events.map(r=>r.id)),copies=events.slice();
          for(let i=1;i<op.count;i++){
            for(const {source,beat} of I.repeated(rows,length,i)){
              let name='repeat-'+i+'-'+source;
              while(ids.has(name))name+='-r';
              ids.add(name);
              copies.push({...events[source],id:name,beat});
            }
          }
          value=motif({...value,length:length*op.count,events:copies});
          continue;
        }
        case 'accentShift':
          amount=op.steps;
          check(fields(op,['type','steps'])&&integer(amount,-512,512),'Accent shift needs an integer event count');
          break;
        case 'answer':
          amount=op.shift??0;
          check(fields(op,['type','shift'])&&integer(amount,-12,12),'Invalid motif answer');
          break;
        case 'thin':
          amount=op.keep;
          check(fields(op,['type','keep'])&&bounded(amount,0,1),'Thinning needs a keep probability in [0,1]');
          break;
        case 'transpose':
          amount=op.degrees;
          check(fields(op,['type','degrees'])&&integer(amount,-24,24),'Transpose needs a bounded degree shift');
          break;
        case 'syncopate':{
          const {amount:a,chance:c}=op;
          check(fields(op,['type','amount','chance'])&&bounded(a??.25,0,2)&&bounded(c??.5,0,1),
            'Invalid syncopation amount or probability');
          changes=I.syncopate(rows,length,a??.25,c??.5,rng);
          break;
        }
        case 'reverse':check(fields(op,['type']),'Reverse takes no extra options');break;
        default:throw new RangeError('Unknown motif operation '+String(op.type));
      }
      changes??=I.edit(rows,op.type,amount,length,rng);
      value=motif({...value,events:changes.map(({source,...row})=>({...events[source],...row}))});
    }
    return value;
  }
  function generate(raw){
    check(fields(raw,['length','grid','count','degrees','first','last','gate','seed']),'Invalid motif generator options');
    const length=real(raw.length),grid=real(raw.grid??.5);
    const {count=4,degrees=[1,2,3,5,6],first,last,gate=.65,seed=0}=raw;
    const slots=numberValue(I.slot_count(length,grid));
    check(bounded(length,.0625,256)&&bounded(grid,1e-4,256)&&integer(slots,1,512)&&integer(count,1,slots)&&
      degreesOK(degrees)&&[first,last].every(x=>x===undefined||degrees.includes(x))&&
      !(count===1&&first!==undefined&&last!==undefined&&first!==last)&&bounded(gate,.1,1)&&Number.isSafeInteger(seed),
      'Invalid degree choices, rhythm grid, count, gate or seed');
    const events=I.generate({count,degrees,grid,gate,first:first??37,last:last??37,key:key(['generate-motif',seed])},slots);
    return motif({length,events});
  }
  function makePhrase(options={}){
    check(fields(options,['beatsPerBar','bars','style','degrees','start','end','seed']),'Invalid phrase options');
    const {beatsPerBar=4,bars=4,style='lyrical',degrees=[1,2,3,5,6],start=1,end=start,seed=0}=options;
    check(integer(beatsPerBar,1,32)&&[2,4].includes(bars)&&['lyrical','syncopated'].includes(style)&&degreesOK(degrees)&&
      new Set(degrees).size>=2&&degrees.includes(start)&&degrees.includes(end)&&Number.isSafeInteger(seed),
      'A phrase needs a valid meter, two or four bars, style, degree set, and seed');
    const events=I.phrase(beatsPerBar,bars,style==='syncopated',degrees,start,end,key(['phrase',seed]));
    return motif({length:bars*beatsPerBar,events});
  }
  const composers=['KIT.music.composer','KIT.procedural.musicComposer'];
  for(const base of composers)provide(base+'.makePhrase',makePhrase,{partial:true});
  for(const base of ['KIT.procedural.musicMotif',...composers.map(c=>c+'.motif')])
    for(const [name,fn] of Object.entries({motif,vary,inspect,generate}))provide(base+'.'+name,fn,{partial:true});
}
