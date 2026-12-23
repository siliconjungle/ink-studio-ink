import {numberValue} from './numeric-values.mjs';

// JS exposes an exact coordinate as a pair of BigInts. Split on decimal
// digit boundaries so no arithmetic on an exact position goes through a
// floating point value. The clock, ratios and rounding rules live in Ink.
function integer(value){
  const text=String(value),start=Number(text[0]==='-'),digits=[];
  for(let end=text.length;end>start;end-=4)digits.push(Number(text.slice(Math.max(start,end-4),end)));
  while(digits.length&&!digits.at(-1))digits.pop();
  return {negative:!!start&&!!digits.length,digits};
}
function bigint({negative,digits}){
  if(!digits.length)return 0n;
  let text=(negative?'-':'')+digits.at(-1);
  for(let i=digits.length-2;i>=0;i--)text+=String(digits[i]).padStart(4,'0');
  return BigInt(text);
}
const ratio=([n,d])=>({n:integer(n),d:integer(d)});
function pair({n,d}){
  if(!d.digits.length)throw new RangeError('Timecode denominator must be positive');
  return [bigint(n),bigint(d)];
}
export {ratio as native,pair};
const bounded=(n,min,max)=>Number.isSafeInteger(n)&&n>=min&&n<=max;
const unit=[1n,1n],safe=Number.MAX_SAFE_INTEGER;
const mixed=()=>{throw new TypeError('Cannot mix BigInt and other types, use explicit conversions');};
const shape=value=>value&&Object.keys(value).every(key=>key==='numerator'||key==='denominator');
const takePrefix='KIT.procedural.takeTime.';

export function timecode(I,original){
  const frames=new WeakMap(),clocks=new WeakMap();
  function read(value){
    if(Number.isFinite(value)){
      const [mantissa,exponent='0']=String(value).split('e'),[whole,rest='']=mantissa.split('.');
      const power=Number(exponent)-rest.length;
      return pair(I.decimal(integer(whole+rest),Math.abs(power),power<0));
    }
    if(shape(value)){
      const {numerator:n,denominator:d}=value;
      if(bounded(n,-safe,safe)&&bounded(d,1,safe)||
          typeof n==='string'&&typeof d==='string'&&/^-?(0|[1-9]\d{0,127})$/.test(n)&&/^[1-9]\d{0,127}$/.test(d))
        return pair(I.reduce(ratio([n,d])));
    }
    throw new TypeError('Expected finite seconds or an integer numerator and positive denominator');
  }
  function seconds([n,d]){
    const a=Number(n),b=Number(d);
    if(Number.isFinite(a)&&Number.isFinite(b))return numberValue(I.seconds(a,b,0));
    // The original ABI rounds the upper 55 significant bits separately
    // for counts outside the finite Number range.
    const prefix=x=>{
      const bits=x.toString(2);
      return [parseInt(bits.slice(0,55),2),Math.max(0,bits.length-55)];
    };
    const [x,up]=prefix(n<0n?-n:n),[y,down]=prefix(d);
    return numberValue(I.seconds(n<0n?-x:x,y,up-down));
  }
  function compare([a,b],[c,d]){
    if([a,b,c,d].every(v=>typeof v==='number'))return I.compare_numbers(a,b,c,d);
    if(typeof a!==typeof d||typeof c!==typeof b)mixed();
    return I.compare(ratio([a,b]),ratio([c,d]));
  }
  const binary=key=>([a,b],[c,d])=>{
    const args=[a,b,c,d];
    if(args.every(v=>typeof v==='number')){
      const out=I.numeric(key,...args);
      return [numberValue(out.n),numberValue(out.d)];
    }
    if(!args.every(v=>typeof v==='bigint'))mixed();
    return pair(I[key](ratio([a,b]),ratio([c,d])));
  };
  const add=binary('add'),sub=binary('sub'),mul=binary('mul'),div=binary('div');
  function affine(point,from,to,start,end){
    const args=[point,from,to,start,end];
    if(args.every(a=>typeof a[0]==='bigint'&&typeof a[1]==='bigint'))return pair(I.affine(...args.map(ratio)));
    return add(start,mul(sub(point,from),div(sub(end,start),sub(to,from))));
  }
  function index(value){
    const out=Number(value);
    if(!I.safe_index(out))throw new RangeError('Timecode index exceeds safe integer range');
    return out;
  }
  function pack([n,d]){
    if(Number.isSafeInteger(Number(n))&&Number.isSafeInteger(Number(d)))
      return {numerator:Number(n),denominator:Number(d)};
    const numerator=String(n),denominator=String(d);
    if(numerator.replace('-','').length>128||denominator.length>128)
      throw new RangeError('Exact timecode exceeds its portable precision');
    return {numerator,denominator};
  }
  function period(value,rate){
    if(rate!==undefined){
      const exact=div(unit,read(rate));
      if(seconds(exact)!==value)throw new RangeError('Simulation rate and timestep differ');
      return exact;
    }
    if(typeof value==='number'){
      const reciprocal=I.reciprocal(value);
      if(reciprocal.exact)return [1n,BigInt(numberValue(reciprocal.value))];
    }
    return read(value);
  }
  function requireFrame(frame){
    if(frames.has(frame))return frames.get(frame);
    // A scene can retain a live frame issued before this adapter loaded.
    // Only the issuing runtime can validate its private object identity.
    if(original)return original(takePrefix+'requireFrame')(frame);
    throw new TypeError('Expected a frame from KIT.timeDomains.take');
  }
  function create(settings={}){
    if(!settings||typeof settings!=='object'||Array.isArray(settings))throw new TypeError('Expected named take clock settings');
    const {fps=24,simulationRate=60,sampleRate=48000,cuts=[]}=settings;
    if(Object.keys(settings).some(k=>!['fps','simulationRate','sampleRate','cuts'].includes(k)))
      throw new TypeError('Unknown take clock setting');
    const picture=read(fps),simulation=read(simulationRate),hz=seconds(picture),ticks=seconds(simulation);
    if(!Number.isSafeInteger(sampleRate)||!I.valid_rates(hz,ticks,sampleRate))
      throw new RangeError('Invalid take frame, simulation or sample rate');
    const dt=seconds(div(unit,simulation)),frameDt=seconds(div(unit,picture));
    if(!Array.isArray(cuts)||cuts.length>10000||Array.from(cuts).some(row=>!bounded(row?.frame,0,1e9)||
      typeof row.id!=='string'||!row.id||row.id.length>96||Object.keys(row).some(k=>k!=='frame'&&k!=='id')))
      throw new RangeError('Take cuts need bounded frame indices and named shots');
    const edits=Array.from(cuts,({frame,id})=>({frame,id})).sort((a,b)=>a.frame-b.frame);
    const addresses=edits.map(e=>e.frame);
    if(addresses.some((v,i)=>i&&v===addresses[i-1]))throw new RangeError('Take cuts must have distinct frame indices');
    const audio=[BigInt(sampleRate),1n],rates={frame:picture,tick:simulation,sample:audio};
    const native={picture:ratio(picture),simulation:ratio(simulation),audio:ratio(audio)};
    function position(value){
      if(value&&typeof value==='object'){
        const [key,...rest]=Object.keys(value);
        if(!rest.length&&Object.hasOwn(rates,key)){
          if(!bounded(value[key],0,safe))throw new RangeError('Invalid '+key+' address');
          return div(read(value[key]),rates[key]);
        }
      }
      return read(value);
    }
    const asIndex=n=>index(bigint(n));
    function resolve(point,describe){
      const q=I.locate(native,ratio(point));
      const out={frame:asIndex(q.frame),tick:asIndex(q.tick),cueTick:asIndex(q.cueTick),sample:asIndex(q.sample)};
      return describe?{...out,showFrame:asIndex(q.showFrame),seconds:seconds(point),timecode:pack(point)}:out;
    }
    const locate=point=>resolve(point,false),describe=point=>resolve(point,true);
    let latest;
    function at(frame){
      if(latest&&latest.frame===frame)return latest;
      if(!bounded(frame,0,1e9))throw new RangeError('Invalid take frame index');
      const range=I.window(native,integer(frame)),start=pair(range.start),end=pair(range.end);
      const time=seconds(start),next=seconds(end);
      if(next>1e9)throw new RangeError('Take exceeds its time budget');
      const cut=edits[I.cut(addresses,frame)-1];
      const snapshot=Object.freeze({frame,fps:hz,start:time,end:next,tick:asIndex(range.tick),endTick:asIndex(range.endTick),
        simulationTime:seconds(pair(range.simulationTime)),sampleRate,firstSample:asIndex(range.firstSample),
        endSample:asIndex(range.endSample),cut:cut?.frame===frame,shot:cut?.id??null});
      frames.set(snapshot,{start,end,dt,frameDt,locate});
      latest=snapshot;
      return snapshot;
    }
    const clock=Object.freeze({at,locate:value=>locate(position(value)),address:value=>describe(position(value)),dt});
    clocks.set(clock,{locate,position,describe});
    return clock;
  }
  const method=name=>(clock,value)=>{
    const own=clocks.get(clock);
    if(own)return own[name](value);
    if(original)return original(takePrefix+name)(clock,value);
    throw new TypeError('Expected a take clock');
  };
  function roundDown([n,d]){
    if(typeof n!=='bigint'||typeof d!=='bigint')mixed();
    if(d===0n)throw new RangeError('Division by zero');
    return bigint(I.round_down(ratio([n,d])));
  }
  return {read,seconds,compare,add,sub,mul,div,affine,pack,index,roundDown,
    period,requireFrame,create,locate:method('locate'),position:method('position'),describe:method('describe')};
}
