import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/composer.mjs';
import {installComposer} from '../web/portmusic-composer.mjs';
const {near,report}=suite('phrase arrangement and revisions');
const read=path=>path.split('.').reduce((v,k)=>v[k],original);
const entries=new Map();
installComposer(I,(path,fn,options)=>{assert.ok(options.partial);entries.set(path,fn);},path=>{
  assert.ok(!path.includes('Composer'));
  return read(path);
});
assert.equal(entries.size,10);
const hook={length:3,events:[{beat:0,duration:1.5,degree:-1,velocity:.56},
  {beat:1.5,duration:.25,degree:4,play:{delay:.02}},{beat:2,duration:1,midi:71}]};
const source={seed:98,score:{tempoMap:{tempo:127,swing:.61,changes:[{beat:8,tempo:112}]},
  harmonies:{C:{root:'C4',quality:'unison'}},bindings:{pulse:{voice:'bass',from:'level',range:[0,1]},
    pair:{from:'roughness',pair:['bass','lead'],range:[0,1]}}},
  motifs:{hook,other:{length:2,events:[{beat:0,duration:.5},{beat:1,duration:.5,degree:3}]}},
  parts:{lead:{role:'lead',material:'hook'},bass:{role:'bass',pitch:'key',material:'other'},
    pad:{role:'pad',material:{sustain:true}},drums:{role:'percussion',material:'hook'}},
  sections:[{id:'one',bars:1,harmony:'C'},{id:'two',bars:1,localParts:{lead:'other',pad:null}},
    {id:'three',bars:1},{id:'four',bars:1,parts:{bass:null,drums:'other'}}],pins:['part:pad','binding:pulse','binding:pair']};
const attempt=f=>{try{return {value:f()};}catch(e){return {error:[e.name,e.message]};}};
const edit={part:'lead',section:'two',scope:'section',material:'hook'};
const variant={id:'change',edits:[edit],unpin:['binding:pair']};
for(const [path,fn] of entries){
  function compare(...args){
    const a=attempt(()=>read(path)(...args)),b=attempt(()=>fn(...args));
    assert.deepEqual(b.error,a.error,path);
    near(a,b,path,0);assert.deepEqual(b,a,path);
    return b.value;
  }
  switch(path.split('.').at(-1)){
    case 'compose':{
      const value=compare(source);
      assert.ok(value&&Object.isFrozen(value));
      assert.equal(value.materials.lead[2].sourceSection,'one');
      compare({...source,parts:{...source.parts,lead:{role:'lead',material:{motif:'hook',operations:[{type:'accentShift',steps:1}]}}}});
      for(const patch of [{parts:{}},{pins:['bad']},{sections:[...source.sections,source.sections[0]]},{motifs:{}},
        {sections:[{id:'long',bars:64,harmony:'C'}],motifs:{...source.motifs,hook:{length:.0625,events:[{beat:0,duration:.05},{beat:.05,duration:.01}]}}}])
        compare({...source,...patch});
      compare(null);
      break;
    }
    case 'reference':
      assert.ok(compare(source,{part:'lead',section:'three'}));
      compare(source);compare(source,{part:'pad',section:'one'});
      compare({format:'ink-studio/phrase-arrangement',version:2});
      break;
    case 'locks':
      assert.deepEqual(compare(source).lead,['binding:pair']);
      compare(source,['binding:pair']);compare(source,source.pins);
      break;
    case 'revise':
      assert.ok(compare(source,variant));
      compare(source,{edits:[edit]});
      compare(source,{edits:[{binding:'pulse',value:{voice:'lead',range:[0,1]}}],unpin:source.pins});
      compare(source,{edits:[{harmony:'C',notes:['D4']}]});
      compare(source,{edits:[{part:'lead',section:'one',seed:8}],unpin:source.pins});
      compare(source,{edits:[{part:'lead',adopt:hook}],unpin:source.pins});
      compare(source,{edits:[{part:'lead',section:'two',material:null}],unpin:source.pins});
      compare(source,{edits:[{part:'lead',section:'missing'}],unpin:source.pins});
      break;
    case 'audition':
      assert.ok(compare(source,[variant],{audio:false}));
      assert.ok(compare(source,[variant],{sampleRate:8000,end:.025}));
      compare(source,[variant,variant],{audio:false});compare(source,[]);compare(source,[variant],{start:2,end:1});
      break;
  }
}
report();
