import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/arranging.mjs';
import {installArranging} from '../web/portmusic-arranging.mjs';
const {near,report}=suite('production arrangements');
const read=path=>path.split('.').reduce((v,k)=>v[k],original),entries=new Map();
installArranging(I,(path,fn,options)=>{assert.ok(options.partial);entries.set(path,fn);},path=>{
  assert.ok(!/Production\.(revise|suggest|analyze|audition)$/.test(path));
  return read(path);
});
assert.equal(entries.size,8);
const hook={length:4,events:[0,1,1.5,2.5,3].map((beat,i)=>({beat,duration:.36,velocity:.8,degree:i+1}))};
const pulse={length:4,events:[{beat:0,duration:.4,velocity:.91},{beat:2,duration:.4,velocity:.75}]};
const source={arrangement:{score:{tempoMap:{tempo:480,swing:.59},harmonies:{
  C:{root:'C4',quality:'major'},F:{root:'F4',quality:'major'}}},seed:21,
  motifs:{hook,pulse},parts:{lead:{role:'lead',material:'hook'},bass:{role:'bass',material:'pulse'},
    kick:{role:'percussion',material:'pulse',voice:{instrument:'kick'}},
    snare:{role:'percussion',material:'pulse',voice:{instrument:'snare'}},pad:{role:'pad',material:{sustain:true}}},
  sections:[{id:'verse',bars:2,harmony:'C'},{id:'chorus',bars:1,harmony:'F'}]},
  patches:{keys:{type:'fm'},kick:{type:'drum',kind:'kick'},snare:{type:'drum',kind:'snare'}},
  tracks:{lead:{patch:'keys',pan:.3},bass:{patch:'keys'},kick:{patch:'kick'},snare:{patch:'snare'},pad:{patch:'keys',pad:{voices:2}}}};
const pinned={...source,arrangement:{...source.arrangement,pins:['part:lead','part:pad']}};
const attempt=f=>{try{return {value:f()};}catch(e){return {error:[e.name,e.message]};}};
for(const [path,fn] of entries){
  function compare(...args){
    const a=attempt(()=>read(path)(...args)),b=attempt(()=>fn(...args));
    assert.deepEqual(b.error,a.error,path);
    near(a,b,path,0);assert.deepEqual(b,a,path);
    return b.value;
  }
  switch(path.split('.').at(-1)){
    case 'revise':
      assert.ok(compare(source,{tracks:{lead:{gain:-3}},room:{size:.56},cueMap:null,grooveMap:null}));
      assert.ok(compare(source,{changes:[{id:'switch',time:{beat:3},harmony:'F'}]}));
      compare(pinned,{patches:{keys:{type:'analog'}}});compare(source,{tracks:{other:{}}});
      compare(source,{changes:[{id:'d'},{id:'d'}]});compare(source,{id:'0'});compare(source,null);
      break;
    case 'suggest':
      for(const intent of [undefined,'lead','pocket','arrival']){
        const v=compare(source,{seed:57,intent});
        assert.equal(v?.variants.length,intent?1:3);
      }
      compare(pinned,{section:'chorus'});compare(source,{parts:{lead:'bass'}});compare(source,{section:'nope'});
      compare(pinned,{unpin:['part:lead']});compare(source,{intent:'other'});
      break;
    case 'analyze':
      assert.ok(compare(source).sections[0].pairs.length);
      assert.ok(compare(source,{}, {audio:{start:.004,end:.34,sampleRate:8000}}).audio.lowEnd.attacks.length);
      compare(source,{}, {section:'chorus'});compare(source,{}, {window:3});compare(source,{}, {section:'nope'});
      compare(source,{}, {audio:{kick:'bass',end:.02,sampleRate:8000}});
      break;
    case 'audition':{
      const variants=[{id:'original'},{id:'take',tracks:{lead:{gain:12}}}];
      const output=compare(source,variants,{}, {sampleRate:8000,end:.43,target:-9,ceiling:-7});
      assert.ok(output.takes.every(t=>t.before.lufs!==null));
      compare(source,[variants[0]],{}, {sampleRate:8000,end:.01});
      compare(source,[],{});compare(source,[variants[0],variants[0]],{}, {sampleRate:8000,end:.01});
      compare(source,variants,{}, {target:0});
      break;
    }
  }
}
report();
