import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {analysis,radialTables} from '../web/geometry-spectral.mjs';
import {functions as I} from '../build/geometry/spectral.mjs';

const {near,number,report}=suite('Spectral windowing, PCM measurement, Bessel roots and radial tables');
const reference=original.KIT.procedural.fields.spectral;
const A=reference.analyze,B=analysis(I);
for(const window of ['hann','rect']){
  for(const size of [2,3,16,47,128,1021]){
    const signal=Array.from({length:size},(_,i)=>.7*Math.sin(i*.35)+.3*Math.cos(i*.23)+number(.1));
    const samples=size%2?signal:new Float32Array(signal);
    const options={sampleRate:8000,frequencies:[0,12.125,220,440,440,1200,3999,4000],window};
    const result=B(samples,options);
    assert.ok(Object.isFrozen(result)&&result.every(Object.isFrozen));
    near(A(samples,options),result,'analysis');
  }
  for(const samples of [new Float64Array(20),new Int16Array([1,-1,1,-1]),[.125,.125,.125,.125]]){
    const options={sampleRate:4,frequencies:[0,1,2],window};
    near(A(samples,options),B(samples,options),'constant and Nyquist');
  }
}
const config={sampleRate:4,frequencies:[0]};
for(const [samples,options=config] of [
  [[1]],[[1,NaN]],[[1,Infinity]],[[1e7,1]],[[,0]],[new DataView(new ArrayBuffer(8))],
  [[1,2],{}],[[1,2],{...config,sampleRate:0}],[[1,2],{...config,frequencies:[3]}],
  [[1,2],{...config,window:'flat'}],[Array(20001),{...config,frequencies:Array(200).fill(0)}]
]){
  let error;
  try{A(samples,options);}catch(e){error=e;}
  assert.ok(error);
  assert.throws(()=>B(samples,options),{name:error.name,message:error.message});
}
const radial=radialTables(I);
for(const [m,n] of [[0,1],[1,2],[12,8]]){
  const {root}=reference.membrane({shape:'disk',modes:[{m,n}]}).modes[0];
  const table=radial(m,n);
  near(root,table.zero,'Bessel root',1e-13);
  near(m===0?1:0,table.knots[0].value,'disk center');
  near(0,table.knots[512].value,'fixed rim');
  assert.equal(table,radial(m,n));
}
report();
