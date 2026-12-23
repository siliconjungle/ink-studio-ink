import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/references.mjs';
import {installReferences} from '../web/portmusic-references.mjs';

const {near,report}=suite('listening reference index');
const methods=new Map();
installReferences(I,(path,fn)=>methods.set(path,fn));
assert.equal(methods.size,11);
const audio={sampleRate:48000,channels:2,samples:new Float32Array([0,-0,.5,-1,.3,.2,1,.9])};
const settings={id:'soft',title:'Bright Café',tags:['  drums ','Light Pad'],source:'test',note:'Clear voice and groove'};
const clip=original.KIT.procedural.musicCritiqueReferences.tag(audio,settings).reference;
const decision={format:'ink-studio/critique-decision',version:1,id:'choice',title:'Drums',reason:'Soft CAFÉ',tags:['VOICE']};
const entries=[decision,clip,{...clip,id:'A1',tags:['drums','声']}];
const attempt=fn=>{try{return {value:fn()};}catch(e){return {error:e.name,message:e.message};}};
for(const [path,fn] of methods){
  const ref=path.split('.').reduce((obj,k)=>obj[k],original);
  function compare(...args){
    const a=attempt(()=>ref(...args)),b=attempt(()=>fn(...args));
    near(a,b,path,0);assert.deepEqual(b,a,path);
    return b.value;
  }
  switch(path.split('.').at(-1)){
    case 'tag':case 'tagReference':
      for(const input of [audio,{...audio,samples:[.1,.3]},null,{...audio,channels:3},{...audio,samples:[1,2]}])
        for(const opts of [settings,{...settings,firstSample:1,endSample:3},{...settings,endSample:0},{}])compare(input,opts);
      break;
    case 'search':case 'findReferences':
      for(const options of [undefined,{text:'Ｃａｆé'},{text:'voice drums'},{tags:['light-pad']},{text:'声'},
        {kind:'decision',limit:1},{text:'missing'},{tags:['a','A']},{limit:0},null]){
        const hits=compare(entries,options);
        for(const hit of hits??[])assert.ok(entries.includes(hit.entry));
      }
      compare([{...clip,tags:['ﷺ']}],{text:'ﷺ '.repeat(80)});
      compare([clip,clip]);compare([{}]);compare([]);compare(null);
      break;
    case 'tags':
      for(const v of [settings.tags,[],null,[' A','a'],['!'],['\ufeff英語\t','🎵 mix'],['Ａ','a'],['a'.repeat(81)]])compare(v);
      break;
    case 'prose':
      for(const v of [null,0,'',' ','\ufeff\n','\u180e','🚀','a b','\t\u3000x\r'])for(const max of [0,1,2,80])compare(v,max);
      break;
    case 'assetSignature':
      for(const assets of [{},{z:audio,a:audio},{x:null},{a:{...audio,samples:[.2,NaN]}}])compare(assets);
      break;
    case 'audioHash':case 'excerptHash':
      for(const v of [[],[0],[-0],[1,-1,3,-3,1/16777216],[Infinity,-Infinity,NaN],audio.samples,
        Float64Array.from({length:4103},(_,i)=>Math.cos(i*.125))])compare(v);
      if(path.endsWith('.audioHash')){
        compare(audio.samples,x=>x*.5);
        const seen=[];fn([1,2,3],x=>{seen.push(x);return -x;});assert.deepEqual(seen,[1,2,3]);
      }
      break;
  }
}
report();
