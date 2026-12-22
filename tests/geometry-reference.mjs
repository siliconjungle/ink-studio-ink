import {createRequire} from 'node:module';
import {resolve} from 'node:path';
import {existsSync} from 'node:fs';
import assert from 'node:assert/strict';

const require=createRequire(import.meta.url);
const location=process.env.INK_STUDIO_JS??'../../inkwell-ink/node_modules/ink-studio';
export const original=require(existsSync(location)?resolve(location):'ink-studio').load();
export function suite(label){
  const start=performance.now();
  let compared=0,worst=0,seed=39212;
  function near(expected,actual,name='',tolerance=1e-10){
    compared++;
    if(expected===actual)return;
    if(Number.isFinite(expected)&&Number.isFinite(actual)){
      const error=Math.abs(expected-actual)/Math.max(1,Math.abs(expected));
      assert.ok(error<=tolerance,name+' '+expected+' vs '+actual+' (error '+error+')');
      worst=Math.max(worst,error);
      return;
    }
    if(expected&&actual&&typeof expected==='object'&&typeof actual==='object'){
      assert.equal(expected.constructor,actual.constructor,name);
      assert.deepEqual(Object.keys(expected).sort(),Object.keys(actual).sort(),name);
      for(const key of Object.keys(expected))near(expected[key],actual[key],name+'.'+key,tolerance);
      return;
    }
    assert.deepEqual(actual,expected,name);
  }
  function calls(before,after){
    return (name,...args)=>{
      const expected=before[name](...args);
      const actual=after[name](...args);
      near(expected,actual,name);
      return actual;
    };
  }
  const random=()=>((seed=(Math.imul(seed,1664525)+1013904223)>>>0)/4294967296);
  const number=(span=1)=>(random()-.5)*2*span;
  const vec=(n=3,span=1)=>Array.from({length:n},()=>number(span));
  return {near,calls,random,vec,number,report(){
    assert.ok(compared);
    console.log(JSON.stringify({label,compared,worst,milliseconds:Math.round(performance.now()-start)}));
  }};
}
