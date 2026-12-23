import assert from 'node:assert/strict';
import {suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/cycle.mjs';
const {near,report,random}=suite('wrapped oscillator');
function check(p){
  const expected=Math.sin(Math.PI*2*(p-Math.floor(p))),actual=I.cycle(p);
  near(expected,actual,'cycle '+p,0);
  assert.ok(Object.is(actual,expected));
}
for(let i=-8;i<=8;i++)for(const d of [0,1e-16,1e-12,.00015,.00016,.0002,.01,.125]) {
  check(i/4+d);check(i/4-d);
}
for(let i=0;i<8192;i++){
  check(i/8192);check(64*random()-32);
}
report();
