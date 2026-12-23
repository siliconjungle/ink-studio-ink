import {numberValue} from './numeric-values.mjs';

export function check(test,message){
  if(!test)throw new RangeError('Spectral field: '+message);
}
export const integer=(n,lo,hi)=>Number.isSafeInteger(n)&&n>=lo&&n<=hi;
export const number=(n,lo,hi)=>Number.isFinite(n)&&n>=lo&&n<=hi;
export const coordinate=n=>number(n,-1e6,1e6);
export const numbers=record=>Object.fromEntries(Object.entries(record).map(([key,x])=>[key,numberValue(x)]));

export function analysis(I){
  return function analyze(samples,{sampleRate,frequencies,window='hann'}={}){
    const sequence=Array.isArray(samples)||ArrayBuffer.isView(samples)&&Number.isInteger(samples.length);
    check(sequence&&integer(samples.length,2,65536)&&number(sampleRate,1,384000)&&
      Array.isArray(frequencies)&&integer(frequencies.length,1,256)&&
      Array.from(frequencies).every(hz=>number(hz,0,sampleRate/2))&&samples.length*frequencies.length<=4000000&&
      ['hann','rect'].includes(window),'invalid PCM window, sample rate, frequency bins or work budget');
    const input=Array.from({length:samples.length},(_,i)=>{
      const v=samples[i];
      check(coordinate(v),'PCM values must be bounded and finite');
      return v;
    });
    const bins=I.analyze(input,sampleRate,frequencies,window==='hann');
    return Object.freeze(bins.map(bin=>Object.freeze(numbers(bin))));
  };
}

// A finite set of disk modes can share one radial profile per (m,n)
// across charts of different sizes, speeds, phases and angular offsets.
export function radialTables(I){
  const roots=new Map(),tables=new Map();
  return (m,n)=>{
    if((roots.get(m)?.length??0)<n)roots.set(m,I.roots(m,n).map(numberValue));
    const zero=roots.get(m)[n-1];
    check(zero!==undefined,'Bessel root exceeds the supported band');
    const key=m+':'+n;
    if(!tables.has(key))tables.set(key,{zero,knots:I.radial(m,zero)});
    return tables.get(key);
  };
}
