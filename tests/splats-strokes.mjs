import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/splats/drivers.mjs';
import {strokes} from '../web/splats-strokes.mjs';

const {calls,report}=suite('Adaptive surface strokes, seams and groove cutters');
const A=original.KIT.curveSplats,B=strokes(I,original.KIT.procedural.surface),check=calls(A,B);
const chart={periodicU:true,sample([u,v]){
  const a=2*Math.PI*u;
  return {p:[Math.cos(a),v,Math.sin(a)],n:[Math.cos(a),0,Math.sin(a)]};
}};
for(const closed of [true,false])for(const lift of [.03,{samples:[0,.1,0]},({u})=>.01*Math.sin(Math.PI*u)]){
  check('surfacePath',{chart,points:[[.98,.1],[.98,.1],[.07,.8],[.23,.5]],lift,closed,profileSamples:12});
}
const source={chart,coordinates:'lifted',points:[[0,0],[1.25,.8]],inset:{keys:[[0,.1],[.2,0],[1,.4]],interpolation:'step'}};
check('surfacePath',source);
const sculpt={tube:(points,r,s,mat,o)=>({points,r,s,mat,o}),join:(op,host,cutters,o)=>({op,cutters,o})};
check('carve',sculpt,{sd(){},mat:2,res:8},[{source,radius:.02}],{mask:false});
assert.throws(()=>B.surfacePath({chart,points:[[0,0],[0,0]]}),RangeError);
report();
