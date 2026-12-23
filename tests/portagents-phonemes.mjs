import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/phonemes.mjs';
import {installPhonemes} from '../web/portagents.mjs';

const {near,report}=suite('speech input compiler'),A=original.KIT.world.inputPhonemes.compile;
let B,installed=false;
installPhonemes({ink(name){assert.equal(name,'portagents_phonemes');return I;},
  load(name){assert(installed);assert.equal(name,'KIT.procedural.takeTime');return original.KIT.procedural.takeTime;},
  provide(name,fn,{partial}){assert.equal(name,'KIT.world.inputPhonemes.compile');assert(partial&&!B);B=fn;}});
installed=true;
function run(fn,source){
  const rows=[],warnings=[];
  const emit={name:'speech',id:key=>'read.'+key,add:row=>rows.push(row),warn:warning=>warnings.push(warning)};
  try{return {rows,warnings,end:fn(source,emit)};}catch(e){return {rows,warnings,error:[e.name,e.message]};}
}
function check(source){
  const expected=run(A,source),actual=run(B,source);
  assert.deepEqual(actual,expected,source.text);near(expected,actual,'compiled',0);
  return actual;
}
for(const text of ['  ˈt͡ʃeɪ! ˌʃɔˑ, ẽ...', ' /[θ] ˈd͜ʒuː/  ', '𐐀́ n, ˈu  a','a  ! b','x.y','(i) [t]','', 'ˈaɪs ɑː']){
  const result=check({kind:'ipa',text,symbols:['e','eɪ','aɪ','aɪs'],durations:{'eɪ':.21,'ɔ':.011},
    targets:{'ɔ':{open:.25},'aɪs':{teeth:1}}});
  assert(!result.error);
}
for(const text of ['The match shook. Cheese! Phone, queen?? edge sheep boy air day road cow mouth her',
  'I’d say 9 € $ see ??! DÉJÀ', 'x j q ğ — cloud', 'hmm... word', 'hello world', '']){
  for(const fallback of ['word','english']){
    const result=check({kind:'text',text,fallback,lexicon:{the:'ðə',word:'wɜːd',hello:'həˈləʊ',sky:'skaɪ'}});
    assert(!result.error);
  }
}
for(const text of ['ˈˌa','ˈ ','aˌ','t͡','t͜!', 'a͡ˑ','@','ˈ/', 'a b ˌˈu','𐐀ˌ?','ˈa ˈ͡']){
  assert(check({kind:'ipa',text}).error);
}
for(const patch of [{symbols:['?']},{gap:-1},{durations:{a:0}},{extra:1},{lexicon:{word:'!'}},
  {lexicon:{word:'t͡'}},{targets:{a:{x:Infinity}}}])assert(check({kind:'text',text:'prior word',...patch}).error);
report();
