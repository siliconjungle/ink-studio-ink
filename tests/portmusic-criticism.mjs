import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/criticism.mjs';
import {installCriticism} from '../web/portmusic-criticism.mjs';
const {near,report}=suite('composer diagnostics and suggestions');
const read=path=>path.split('.').reduce((v,k)=>v[k],original);
const entries=new Map(),C=original.KIT.procedural.musicComposer;
installCriticism(I,(path,fn,options)=>{entries.set(path,fn);assert.ok(options.partial);},read,{
  unpack:s=>C.compose(s.definition??s),partLocks:(s,pins)=>new Map(Object.entries(C.locks({...s,pins}))),revise:C.revise
});
assert.equal(entries.size,4);
const events=[0,.75,2,3].map((beat,i)=>({beat,duration:.36,degree:i+1,velocity:.72,midi:64+i}));
const source={score:{tempoMap:{tempo:200,swing:.64},harmonies:{C:{root:'C4',quality:'unison'}}},
  motifs:{hook:{length:4,events}},parts:{lead:{role:'lead',material:'hook'},bass:{role:'bass',material:'hook'},
    kit:{role:'percussion',material:'hook'},pad:{role:'pad',material:{sustain:true}}},
  sections:[{id:'one',bars:4,harmony:'C'},{id:'two',bars:1,localParts:{lead:null,bass:null}}],pins:['part:bass']};
const attempt=fn=>{try{return {value:fn()};}catch(e){return {error:[e.name,e.message]};}};
for(const [path,fn] of entries){
  function compare(s,options){
    const a=attempt(()=>read(path)(s,options)),b=attempt(()=>fn(s,options));
    assert.deepEqual(b.error,a.error);
    near(a,b,path,0);assert.deepEqual(b,a);
    return b.value;
  }
  if(path.endsWith('.analyze')){
    const value=compare(source);
    assert.ok(value.findings.length);
    assert.ok(compare(source,{audio:{start:1.12,end:1.29,sampleRate:8000}}).audio.bars.length===2);
    compare(source,{audio:{end:-1}});compare(source,null);
    compare({...source,motifs:{hook:{length:5,events:[{beat:0,duration:4.8}]}}});
  }else{
    const value=compare(source);
    assert.ok(value.variants.length&&value.blocked.length);
    for(const options of [{limit:1},{part:'lead',seed:3,section:'one'},{unpin:['part:bass'],limit:8,seed:837},
      {part:'kit'},{part:'none'},{unpin:['part:lead']},{other:1}])compare(source,options);
    compare({...source,motifs:{hook:{length:4,events:[]}}});
  }
}
report();
