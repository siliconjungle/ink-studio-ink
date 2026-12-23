import {mediaTimecode} from './portmedia-time.mjs';
import {numberValue as num} from './numeric-values.mjs';

const record=x=>x!==null&&typeof x==='object'&&[Object.prototype,null].includes(Object.getPrototypeOf(x));
const fields=(row,keys)=>record(row)&&Object.keys(row).every(k=>keys.includes(k));
const integer=(x,lo,hi)=>Number.isSafeInteger(x)&&x>=lo&&x<=hi;
const id=x=>typeof x==='string'&&/^[a-z][a-z0-9_-]{0,47}$/i.test(x)&&!['constructor','prototype','__proto__'].includes(x);
const limit=1e9;
const inRange=x=>Number.isFinite(x)&&x>=-limit&&x<=limit;
const has=(row,k)=>Object.hasOwn(row,k);

export function installClock(I,provide,original){
  const isPosition=row=>record(row)&&I.position(true,has(row,'beat'),has(row,'bar'),has(row,'phrase'));
  function compile(map={}){
    if(!fields(map,['tempo','beatsPerBar','barsPerPhrase','swing','origin','changes']))
      throw new TypeError('Expected a musical tempo map');
    const {tempo=120,beatsPerBar=4,barsPerPhrase=4,swing=.5,origin=0,changes=[]}=map;
    if(!integer(beatsPerBar,1,32)||!integer(barsPerPhrase,1,64)||!Array.isArray(changes)||changes.length>512)
      throw new RangeError('Invalid musical meter or tempo map length');
    // Only issued take frames require Studio's private registry. Segment
    // durations and both swing factors are strictly positive divisors.
    const T=mediaTimecode(I,original);
    const {read,seconds,compare,add,sub,mul,roundDown}=T;
    const div=(a,[n,d])=>mul(a,[d,n]);
    const zero=read(0),one=read(1),half=read(.5),two=read(2),minute=read(60);
    function checked(value,lo,hi,label){
      const x=read(value);
      if(compare(x,read(lo))<0||compare(x,read(hi))>0)throw new RangeError('Invalid musical '+label);
      return x;
    }
    const bpm=v=>checked(v,1,1000,'tempo'),ratio=v=>checked(v,.05,.95,'swing');
    function segment(beat,time,tempo,swing){
      return {beat,at:read(beat),time,wall:seconds(time),tempo,swing,length:div(minute,tempo),
        origins:[zero,half,swing],scales:[mul(two,swing),mul(two,sub(one,swing))]};
    }
    const rows=[segment(0,checked(origin,-limit,limit,'origin'),bpm(tempo),ratio(swing))];
    let prior=-1;
    for(const change of changes){
      if(!fields(change,['beat','tempo','swing'])||!integer(change.beat,0,limit)||change.beat<=prior||
        change.tempo===undefined&&change.swing===undefined)
        throw new RangeError('Tempo changes need increasing whole beats and a tempo or swing value');
      const prev=rows.at(-1),beat=change.beat;
      const time=add(prev.time,mul(read(I.delta(beat,prev.beat)),prev.length));
      if(!inRange(seconds(time)))throw new RangeError('Tempo change exceeds the musical time range');
      const next=segment(beat,time,change.tempo===undefined?prev.tempo:bpm(change.tempo),
        change.swing===undefined?prev.swing:ratio(change.swing));
      if(beat===0)rows[0]=next;
      else rows.push(next);
      prior=beat;
    }
    function lookup(reached){
      let s=I.start(rows.length);
      while(s.lo<s.hi)s=I.advance(s,reached(rows[s.mid]));
      return rows[s.lo-1];
    }
    function transform(row,fraction,inverse){
      const second=compare(fraction,inverse?row.swing:half)>0;
      const {origin,offset,scale}=I.piece(second,inverse);
      const apply=inverse?div:mul;
      return add(row.origins[offset],apply(sub(fraction,row.origins[origin]),row.scales[scale]));
    }
    function beatTime(beat){
      const row=lookup(r=>compare(beat,r.at)>=0);
      const whole=[roundDown(beat),1n],played=transform(row,sub(beat,whole),false);
      return add(row.time,mul(add(sub(whole,row.at),played),row.length));
    }
    function resolve(position){
      if(!isPosition(position)||!fields(position,['beat','bar','phrase','offset']))
        throw new TypeError('Musical positions need a beat, bar, or phrase address');
      const {beat=0,bar,phrase,offset=0}=position;
      const local=checked(beat,0,limit,'beat');
      const bad=()=>new RangeError('Musical bar, phrase or local beat is outside its range');
      if(bar!==undefined&&!integer(bar,0,limit)||phrase!==undefined&&!integer(phrase,0,limit))throw bad();
      const address=I.address(beatsPerBar,barsPerPhrase,bar??0,phrase??0,bar!==undefined,phrase!==undefined);
      if(bar>address.lastBar||address.width&&compare(local,read(address.width))>=0)throw bad();
      const absolute=add(read(address.base),local);
      if(compare(absolute,read(limit))>0)throw new RangeError('Musical address exceeds the beat range');
      const time=add(beatTime(absolute),checked(offset,-limit,limit,'offset'));
      if(!inRange(seconds(time)))throw new RangeError('Musical address exceeds the time range');
      return time;
    }
    function coordinate(time,numeric){
      const row=lookup(r=>numeric===undefined?compare(time,r.time)>=0:numeric>=r.wall);
      const linear=add(row.at,div(sub(time,row.time),row.length));
      let whole=[roundDown(linear),1n],frac=sub(linear,whole);
      if(numeric!==undefined){
        const {possible,rounded}=I.correction(seconds(linear),numeric,seconds(row.length));
        if(possible&&numeric===seconds(beatTime(read(num(rounded))))){whole=read(num(rounded));frac=zero;}
      }
      return {whole,swung:transform(row,frac,true),row};
    }
    function point(time,numeric){
      const {whole,swung,row}=coordinate(time,numeric);
      const beat=seconds(add(whole,swung));
      if(!inRange(beat))throw new RangeError('Musical clock exceeds its beat range');
      const p=I.meter(T.index(whole[0]),beatsPerBar,barsPerPhrase,seconds(swung));
      return {time:numeric??seconds(time),beat,beatInBar:p.beatInBar,bar:p.bar,barInPhrase:p.barInPhrase,
        phrase:p.phrase,tempo:seconds(row.tempo),swing:seconds(row.swing)};
    }
    return Object.freeze({resolve,
      offsetBeats(time,beats){
        const {whole,swung}=coordinate(time);
        return beatTime(add(add(whole,swung),checked(beats,0,limit,'beat offset')));
      },
      timeAt:position=>seconds(resolve(position)),
      timecodeAt(position){
        const [n,d]=resolve(position);
        return {numerator:T.index(n),denominator:T.index(d)};
      },
      sample:raw=>point(checked(raw,-limit,limit,'time'),typeof raw==='number'?raw:undefined),
      forPosition:position=>point(resolve(position)),forTake:frame=>point(T.requireFrame(frame).start)});
  }
  function resolveItems(clock,items){
    if(!Array.isArray(items)||items.length>10000)throw new RangeError('Expected a bounded array of musical items');
    return Array.from(items,row=>{
      if(!record(row))throw new TypeError('Musical items need named fields');
      if(!isPosition(row.time))return row;
      const time=clock.timeAt(row.time);
      if(time<0)throw new RangeError('Resolved musical items need nonnegative time');
      return {...row,time};
    });
  }
  function edits(rows=[]){
    if(!Array.isArray(rows)||rows.length>4096)throw new RangeError('Expected up to 4096 addressed timing edits');
    const lookup=new Map();
    for(const row of rows){
      const at=row?.at;
      if(!fields(row,['at','delay','offset'])||!fields(at,['beat','midi','clip','voice','note'])||
        !Number.isFinite(at.beat)||(at.clip===undefined?(!Number.isSafeInteger(at.midi)||at.voice!==undefined||at.note!==undefined):
          ![at.clip,at.voice,at.note].every(id)||at.midi!==undefined)||
        row.delay===undefined&&row.offset===undefined||!Number.isFinite(row.delay??0)||!Number.isFinite(row.offset??0)||
        !I.edited(at.beat,at.midi??0,row.delay??0,row.offset??0))throw new RangeError('Invalid addressed timing edit');
      const beat=Number(at.beat.toFixed(9));
      const key=JSON.stringify(at.clip?[beat,at.clip,at.voice,at.note]:[beat,at.midi]);
      if(lookup.has(key))throw new RangeError('Timing edits must have distinct note addresses');
      lookup.set(key,row);
    }
    return lookup;
  }
  provide('KIT.procedural.musicTiming.isPosition',isPosition);
  provide('KIT.procedural.musicTiming.compile',compile,{partial:true});
  provide('KIT.procedural.musicTiming.resolveItems',resolveItems,{partial:true});
  provide('KIT.procedural.musicTimingEdits.compile',edits,{partial:true});
}
