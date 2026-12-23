import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmedia/evaluation.mjs';
import {installEvaluation} from '../web/portmedia-evaluation.mjs';

const {near,report}=suite('mediaGraph.evaluation');
const operations=original.KIT.procedural.mediaGraph.operations;
const ports=new Map(),calls=[];
let live=false,reply;
installEvaluation({ink(name){assert.equal(name,'portmedia_evaluation');return I;},
  register(path,fn,partial){
    assert.equal(partial,true);
    ports.set(path.split('%2E')[1].split('.')[0],fn);
  },
  load(path){
    assert.match(path,/^KIT\.procedural\.music(Composer|Production)\./);
    if(live)return path.split('.').reduce((x,k)=>x[k],original);
    return (...args)=>{calls.push([path.split('.').slice(2).join('.'),...args]);return reply;};
  }});
const a={source:'source',assets:'assets',operations:['change'],options:{seed:9},section:'section',part:'part',
  settings:'settings',brief:'brief',mapping:'mapping',map:'map',name:'pack',plan:'plan',session:'session',selection:{id:'s',token:'old'},
  token:'new',key:'key',clips:'clips',takes:'takes',sources:'sources',timeline:'timeline',traces:'traces',variants:'variants',revision:'revision'};
const audio={reference:{samples:new Float32Array([.1])}},key={token:'t'};
reply={value:{token:'v',score:'inner',report:{inner:2},candidates:[1]},report:{why:1},score:3,variants:['v'],findings:4,proposals:5,
  cues:6,motif:7,traits:8,events:9,production:{track:1},candidates:[2],session:{id:'s'},winners:[3],patches:{p:1},
  assets:{a:1},guide:11,id:'pack',kit:{},reference:12,revision:13,test:{token:'test'},audio,evidence:14,key,request:15,
  comparison:{report:{test:1},audio,key},themeMap:17,traces:18};
const r=reply;
const cases={
  motif:['Composer.motif.vary','source operations seed',{value:r,traits:r}],
  makeMotif:['Composer.motif.generate','options',{value:r,traits:r}],
  makePhrase:['Composer.makePhrase','options',{value:r,traits:r}],
  analyzeArrangement:['Composer.analyze','source options',{value:r,findings:r.findings}],
  suggest:['Composer.suggest','source options',{value:r,variants:r.variants,proposals:r.proposals}],
  arrange:['Composer.compose','source',{value:r,score:r.score,cues:r.cues,report:r.report}],
  revise:['Composer.revise','source options',{value:r.value,score:r.value.score,report:r.report}],
  reference:['Composer.reference','source location',{value:r,motif:r.motif,traits:r.traits}],
  inspectProduction:['Production.inspect','source assets',{value:r,events:r.events}],
  applyGroove:['Production.mapGroove','source mapping assets',{value:r.production,report:r.report}],
  cueMap:['Production.mapCue','source map assets',{value:r.production,report:r.report}],
  voiceLead:['Production.voiceLead','source settings assets',{value:r,...r}],
  searchLockedArrangement:['Production.searchLockedArrangement','source brief assets',{value:r,candidates:r.candidates,report:r.report}],
  composeWholePiece:['Production.composeWholePiece','brief',{value:r.value,candidates:r.value.candidates,assets:r.assets,report:r.value.report}],
  searchComposition:['Production.searchComposition','source brief assets',{value:r,session:r.session,winners:r.winners,report:r.report}],
  loadInstrumentPack:['Production.loadInstrumentPack','name options',{value:{id:r.id,guide:r.guide,patches:r.patches,kit:r.kit},patches:r.patches,kit:r.kit,assets:r.assets}],
  planPocket:['Production.planPocket','source brief assets',{value:r,...r}],
  keepProducer:['Production.keepProducer','source session selection assets',{value:r.production,reference:r.reference,revision:r.revision}],
  blindCritique:['Production.critique.blind','source plan assets options',{value:r.test,audio,evidence:r.evidence,key,token:r.test.token}],
  keepCritique:['Production.critique.keep','source key vote assets',{value:r.production,reference:r.reference,revision:r.revision}],
  planForegroundMix:['Production.foregroundMix.plan','source settings assets',{value:r.production,request:r.request,report:r.report}],
  auditionForegroundMix:['Production.foregroundMix.audition','source settings assets',{value:r.comparison.report,production:r.production,
    plan:{...r.report,request:r.request},audio,original:audio.reference,key,token:key.token}],
  packListenerCalibration:['Production.critique.listener.pack','clips settings',{...r,token:r.value.token}],
  applyCritiqueEdit:['Production.critique.applyEdit','source key vote assets',{value:r.session,revision:r.revision,reference:r.reference}],
  tagListeningReference:['Production.critique.tagReference','source settings',{value:r.reference,audio:r.value}],
  planPerformances:['Production.planPerformances','source takes assets',{value:r,variants:r.variants,report:r.report}],
  developThemes:['Production.developThemes','source plan assets',{value:r.production,themeMap:r.themeMap,report:r.report}],
  rehearseTransitions:['Production.rehearsal.run','sources timeline traces variants assets options',{value:r.report,audio}],
  regressAdaptiveScore:['Production.rehearsal.regression','sources timeline settings assets',{value:r.report,audio,traces:r.traces}],
  reviseTransitions:['Production.rehearsal.revise','sources timeline revision assets',{value:r,...r}]
};
assert.equal(Object.keys(cases).length,30);
for(const [name,[method,args,expected]] of Object.entries(cases)){
  const run=ports.get(name);
  calls.length=0;
  const actual=run(a);
  const fields={...a,seed:9,location:{part:a.part,section:a.section},vote:{id:'s',token:'new'}};
  const expectedCalls=[['music'+method,...args.split(' ').map(x=>fields[x])]];
  if(['motif','makeMotif','makePhrase'].includes(name))expectedCalls.push(['musicComposer.motif.inspect',r]);
  assert.deepStrictEqual(calls,expectedCalls,name);
  near(expected,actual,name,0);
  assert.deepStrictEqual(actual,expected,name);
  for(const [k,v] of Object.entries(expected))if(Object.values(r).includes(v)||v===r)assert.equal(actual[k],v);
}
for(const session of [null,undefined,false,0]){
  reply={...r,session};
  assert.equal(ports.get('applyCritiqueEdit')(a).value,session??r.production);
}
live=true;
function differential(name,input){
  const fn=operations['music.'+name].run;
  let expected;
  try{expected=fn(input);}
  catch(e){
    assert.throws(()=>ports.get(name)(input),{name:e.name,message:e.message},name);
    return;
  }
  const actual=ports.get(name)(input);
  near(expected,actual,name,0);
  assert.deepStrictEqual(actual,expected);
  return actual;
}
for(const name of Object.keys(cases))differential(name,{source:null,options:{invalid:true}});
const motif=differential('makeMotif',{options:{length:4,seed:17}}).value;
assert.ok(differential('motif',{source:motif,operations:[],options:{seed:-5}}));
assert.ok(differential('makePhrase',{options:{bars:2,seed:3}}));
const arrangement={score:{harmonies:{c:{root:60,notes:[60]}}},
  motifs:{pulse:{length:1,events:[{id:'n',beat:0,duration:.5,degree:0,velocity:.8}]}},
  parts:{lead:{role:'lead',material:'pulse'}},sections:[{id:'main',bars:1,harmony:'c'}]};
assert.ok(differential('arrange',{source:arrangement}));
assert.ok(differential('reference',{source:arrangement,part:'lead',section:'main'}));
assert.ok(differential('revise',{source:arrangement,options:{edits:[]}}));
const production={arrangement,patches:{glass:original.KIT.procedural.musicProduction.instrumentPresets['glass-reed']},
  tracks:{lead:{patch:'glass'}}};
assert.ok(differential('inspectProduction',{source:production,assets:{}}));
report();
