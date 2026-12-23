import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/mouth.mjs';
import {installMouth} from '../web/portagents.mjs';

const {near,report}=suite('mouth alignment'),W=original.KIT.world,A=W.mouthAlignment,B={};
let installed=false;
installMouth({ink(name){assert.equal(name,'portagents_mouth');return I;},
  load(name){assert(installed);assert.equal(name,'KIT.world.inputCompilers.compile');return W.inputCompilers.compile;},
  provide(name,fn,{partial}){
    const key=name.split('.').pop();
    assert.equal(name,'KIT.world.mouthAlignment.'+key);assert.equal(partial,key==='pronounce');
    assert(!B[key]);B[key]=fn;
  }});
installed=true;
function compare(key,...args){
  const expected=A[key](...args),actual=B[key](...args);
  near(expected,actual,key,0);assert.deepEqual(actual,expected);
  return actual;
}
function failure(fn){try{fn();}catch(e){return [e.name,e.message];}assert.fail('expected rejection');}
const {units}=compare('pronounce',{kind:'ipa',text:'ˈpæ, ʃuː mɪ'});
for(const speech of [{kind:'ipa',text:'[ˌθɪŋ t͡ʃeɪ d͜ʒə ɛˑ ʔɑ]',symbols:['eɪ']},
  {kind:'ipa',text:'!a!b?'},{kind:'text',text:'Hello, Sky',fallback:'english'},
  {kind:'text',text:'Word',lexicon:{word:'wɜːd'}},{kind:'ipa',text:'ɱʊɯɔŋðɡʌxøɚɒɿẽ'}])
  compare('pronounce',speech);
for(const speech of [{kind:'text',text:'unknown'},{kind:'ipa',text:'!'},{kind:'ipa',text:'ɑ'.repeat(161)}])
  near(failure(()=>A.pronounce(speech)),failure(()=>B.pronounce(speech)),'pronunciation error');
for(const rate of [8000,11025,44100,48000,96000]){
  const channels=rate===8000?1:2,frames=Math.floor(rate*.24);
  const samples=new Float32Array(frames*channels),audio={sampleRate:rate,channels,samples};
  compare('scan',audio,0,frames,0);
  for(let i=0;i<frames;i++){
    if(i>rate*.025&&i<rate*.21)samples[i*channels+channels-1]=Math.sin(i*1382/rate)*.43;
  }
  const result=compare('scan',audio,3,frames-2,channels-1);
  compare('scan',audio,5,5,0);
  compare('scan',audio,0,frames);
  compare('scan',audio,1000,1003,channels-1);
  if(channels===2)compare('scan',audio,0,frames,0);
  const aligned=compare('align',units,result);
  aligned.forEach((row,i)=>assert.equal(row.unit,units[i]));
  compare('align',units,{...result,spoken:result.spoken.slice(0,2)});
  compare('align',[],result);
  compare('align',[],{spoken:[],level:1});
}
const quiet={spoken:Array.from({length:10},()=>({energy:0,rms:0,bright:0,voiced:0})),level:.3};
compare('align',units,quiet);
compare('align',[{pause:true,duration:1}],{spoken:[{energy:.2,voiced:.3,rms:.1}],level:.1});
compare('align',[{pause:true,duration:1}],{spoken:[],level:1});
report();
