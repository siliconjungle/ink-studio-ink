import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmedia/evolution.mjs';
import {install} from '../web/portmedia.mjs';

const {near,report}=suite('mediaGraph.evolution');
const P=original.KIT.procedural,G=P.mediaGraph,ports=new Map();
install({ink(name){assert.ok(['portmedia_core','portmedia_evolution'].includes(name));return I;},
  load(path){
    assert.ok(['musicProduction.compile','musicProduction.revise','musicHarmony.midi','musicNoteExpression.names']
      .some(key=>path==='KIT.procedural.'+key),path);
    return path.split('.').reduce((o,k)=>o[k],original);
  },original:path=>assert.fail(path),
  provide(path,fn,{partial}){
    if(!/timbreEvolution\.plan$|planTimbreEvolution\.run$/.test(path))return;
    assert.equal(partial,true);
    ports.set(path.slice('KIT.procedural.mediaGraph.'.length),fn);
  }});
const arrangement={score:{harmonies:{c:{root:60,notes:[60]}}},
  motifs:{pulse:{length:1,events:[{id:'n',beat:0,duration:.5,degree:0,velocity:.8}]}},
  parts:{lead:{role:'lead',material:'pulse'}},sections:[{id:'main',bars:1,harmony:'c'}]};
const production={arrangement,patches:{glass:P.musicProduction.instrumentPresets['glass-reed']},tracks:{lead:{patch:'glass'}}};
const tone={sampleRate:16000,channels:1,samples:Array.from({length:5200},(_,i)=>Math.sin(i*(i<3250?.18:.21))*.48)};
const profile=G.timbreEvolution.analyze(tone);
const routes={attack:{part:'lead'},body:{part:'lead',levelDb:-2,pitchAnchor:'entry'},decay:{part:'lead',carry:{pitch:.75,roughness:0}}};
const settings={placements:[{section:'main',length:2,transpose:3}],routes};
function compare(options,input=profile,mustWork=false){
  for(const [name,after] of ports){
    const before=name.split('.').reduce((o,k)=>o[k.replace('%2E','.')],G);
    const args=name.startsWith('operations')?[{profile:input,production,settings:options,assets:{}}]:[input,production,options];
    let expected;
    try{expected=before(...args);}
    catch(e){
      if(mustWork)throw e;
      assert.throws(()=>after(...args),{name:e.name,message:e.message});
      continue;
    }
    const actual=after(...args);
    near(expected,actual,name,0);
    assert.deepEqual(actual,expected);
  }
}
assert.equal(ports.size,2);
compare(settings,profile,true);
compare({...settings,handoffs:{overlap:[0,0],shape:'linear'},tonic:'D3'},profile,true);
compare({...settings,intervalScale:0}, {...profile,gesture:{...profile.gesture,pitchTrack:[]}},true);
for(const update of [{routes:{}},{placements:[]},{handoffs:{bodySample:0}},{handoffs:{overlap:[.5,.5]}}])compare({...settings,...update});
compare(settings,{...profile,texture:[]});
report();
