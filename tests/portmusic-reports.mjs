import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/reports.mjs';
import {installReports} from '../web/portmusic-reports.mjs';
const {near,report}=suite('cue and performance reports');
const read=p=>p.split('.').reduce((x,k)=>x[k],original),api=new Map();
installReports(I,(path,fn,{partial})=>{assert.ok(partial);api.set(path,fn);},read);
assert.equal(api.size,8);
const source={arrangement:{score:{tempoMap:{tempo:120,beatsPerBar:4},harmonies:{C:{root:'C4',quality:'unison'}}},
  motifs:{hook:{length:1,events:[{beat:0,duration:.5},{beat:.625,duration:.3,degree:2}]}},
  parts:{lead:{role:'lead',material:'hook'},bass:{role:'bass',material:{sustain:true}}},sections:[{id:'one',bars:1,harmony:'C'}]},
  patches:{synth:{type:'fm',gestures:{rise:{gain:[[0,-5],[.5,0],[1,1]],accent:[[0,.5],[1,1.1]]}}},low:{type:'analog'}},
  tracks:{lead:{patch:'synth'},bass:{patch:'low'}}};
const cueMap={groups:[{id:'a',from:0,to:3},{id:'b',from:3,to:4}],foreground:[{id:'theme',parts:['lead'],from:1,to:2}],
  landmarks:[{id:'hit',beat:1,kind:'impact'}]};
const rows=[{gesture:'rise',section:'one',from:2},{gesture:'rise',to:1}];
const full={...source,cueMap,tracks:{...source.tracks,lead:{...source.tracks.lead,gestures:rows}}};
const music=original.KIT.procedural.musicProduction.compile(full);
const attempt=f=>{try{return {value:f()};}catch(e){return {error:[e.name,e.message]};}};
for(const [path,fn] of api){
  const compare=(run,valid=true)=>{
    const a=attempt(()=>run(read(path))),b=attempt(()=>run(fn));
    if(valid)assert.equal(a.error,undefined,path);
    near(a,b,path,0);assert.deepEqual(b,a);
    if(valid&& !path.endsWith('.score'))assert.ok(Object.isFrozen(b.value.report??b.value));
  };
  switch(path.split('.').at(-1)){
    case 'score':
      for(const input of [undefined,[],rows,[...rows,rows[0]],[{gesture:'bad'}],[{gesture:'rise',section:'missing'}]])
        compare(f=>f(input,source.patches.synth,music.arrangement,music.clock),!input||input===rows||!input.length);
      break;
    case 'report':
      compare(f=>f(music));
      compare(f=>f({...music,tracks:{...music.tracks,lead:{external:true}},
        arrangement:{...music.arrangement,parts:{...music.arrangement.parts,lead:{role:'percussion'}}},
        events:{...music.events,lead:[{velocity:0,time:0,beat:0},{velocity:1,time:.5-1e-9,beat:1,midi:66}]}}));
      break;
    case 'inspect':
      compare(f=>f(source));compare(f=>f(full,{}));compare(f=>f({}),false);
      break;
    case 'mapCue':
      compare(f=>f(source,cueMap));compare(f=>f(full,{}));compare(f=>f(source,{groups:[{}]}),false);
      break;
    case 'planPerformances':
      compare(f=>f(source,[{id:'plain'},{id:'expressive',tracks:{lead:rows}}]));
      for(const takes of [null,[],[{id:'a'},{id:'a'}],[{id:'a',tracks:{none:[]}}]])compare(f=>f(source,takes),false);
      break;
    default:assert.fail(path);
  }
}
report();
