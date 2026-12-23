import {musicOperations,modes,names,natural,shapes} from './portmedia-harmony.mjs';

const range=(v,lo,hi)=>Number.isFinite(v)&&v>=lo&&v<=hi;
const integer=(v,lo,hi)=>Number.isSafeInteger(v)&&range(v,lo,hi);
const fail=message=>{throw new RangeError(message);};
const qualities=new Map(Object.entries(shapes).map(([name,steps])=>[steps.join(','),name]));
function parse(value){
  const parts=/^([A-Ga-g])([#b♯♭]?)(-?\d{1,2})?$/u.exec(value);
  if(!parts)throw new TypeError('Expected a pitch name or MIDI number');
  const [,letter,accidental,octave]=parts;
  const semitone=natural[letter.toUpperCase()]+(accidental?'#♯'.includes(accidental)?1:-1:0);
  return {semitone,octave};
}
function checkedPitch(n){
  if(!integer(n,0,127))fail('MIDI pitch must be an integer from 0 to 127');
  return n;
}
function rounding(method='nearest'){
  if(!['nearest','ceil','floor'].includes(method))fail('Scale rounding must be nearest, floor or ceil');
  return method;
}
export function installMusic(op,kernels){
  function midi(value){
    if(typeof value!=='string')return checkedPitch(value);
    const {semitone,octave}=parse(value);
    if(octave===undefined)throw new TypeError('Note names need an octave such as C4');
    return checkedPitch(kernels().midi(semitone,Number(octave)));
  }
  function stepsFor(mode='major'){
    if(typeof mode==='string'&&Object.hasOwn(modes,mode))return modes[mode].slice();
    if(!Array.isArray(mode)||mode.length>12||!Array.from(mode).every(Number.isFinite)||!kernels().valid_mode(mode))
      fail('Use a named scale or increasing semitone offsets starting at zero');
    return mode.slice();
  }
  function fifths(from,to){
    const key=x=>typeof x==='string'?parse(x).semitone:checkedPitch(x);
    const {distance,steps,path}=kernels().fifths(key(from),key(to));
    return {distance,steps,path:path.map(i=>names[i])};
  }
  function scale(root,mode){
    const base=midi(root),steps=stepsFor(mode);
    return {root:base,steps,notes:kernels().scale(base,steps).map(checkedPitch)};
  }
  function scaleChord(root,mode,degree=1,size=3,inversion=0){
    const base=midi(root),steps=stepsFor(mode);
    if(!integer(degree,1,64)||!integer(size,1,8)||!integer(inversion,0,size-1))
      fail('Scale chords need a one-based degree, bounded size, and valid inversion');
    const chord=kernels().chord(base,steps,degree,size,inversion);
    return {root:checkedPitch(chord.root),notes:chord.notes.map(checkedPitch),quality:qualities.get(chord.intervals.join(','))??'custom'};
  }
  function mapScale(mode,method){
    const steps=stepsFor(mode),how=rounding(method);
    return value=>{
      if(!Number.isFinite(value))fail('Scale input must be finite');
      return kernels().map_scale(value,steps,how);
    };
  }
  function quantizePitch(value,root,mode,method){
    if(!range(value,0,127))fail('Pitch must be between MIDI 0 and 127');
    return kernels().quantize(value,midi(root),stepsFor(mode),rounding(method));
  }
  function interval(a,b,{maxTerm=12}={}){
    if(!range(a,1e-6,1e6)||!range(b,1e-6,1e6)||!integer(maxTerm,2,32))
      fail('Expected positive frequencies and a ratio term limit of 2 to 32');
    const result=kernels().interval(a,b,maxTerm);
    return result.aligned?result:{...result,period:null};
  }
  function roughness(spectra){
    const invalid=()=>fail('Roughness expects bounded spectra of frequency and amplitude pairs');
    if(!Array.isArray(spectra)||spectra.length>16)invalid();
    return kernels().roughness(Array.from(spectra,row=>{
      if(!Array.isArray(row)||row.length>40)invalid();
      return Array.from(row,p=>{
        if(!Array.isArray(p)||p.length!==2||!range(p[0],1e-6,1e6)||!range(p[1],0,32))invalid();
        return {hz:p[0],amp:p[1]};
      });
    }));
  }
  musicOperations(op,{fifths,scale,scaleChord,mapScale,quantizePitch,interval,roughness});
  return {midi,stepsFor};
}
