import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmedia/evaluation.mjs';
import {installEvaluation} from '../web/portmedia-evaluation.mjs';

const {near,report}=suite('mediaGraph.programs');
const graph=original.KIT.procedural.mediaGraph,ports=new Map(),seen=new Set();
const audio=['auditionInstrumentFit','inspectEditorial'];
const music=('analyzeProduction archiveListeningBallot arrangePerformance atmosphereReference auditionPhraseTakes '+
  'auditionSampleMotif auditionSoundSources buildPlayableSound captureScoreTrace composeInSession diagnoseCritiqueAudio '+
  'editSession evaluateListenerCalibration experimentEditSession extractTimbreGesture findListeningReferences handoffEditSession '+
  'inspectEditSession inspectInstrumentGraph keepLockedArrangement keepPlayableSound keepSessionExperiment listeningEvidence '+
  'matchTimbreGesture measureTimbreEvolution noteClip performanceBallot planAtmosphere planCritique planProducer planSampleMotif '+
  'projectTimbreGesture recallListeningPreferences recordListeningRound recordPerformanceBallot rememberListeningPreference '+
  'renderSampleMotif resolve reviseProduction runListeningRound scoreAudio traceEditSession compareCritiqueEdits inspectCritiqueAudio '+
  'planTimbreOrchestration renderEditSession suggestProduction').split(' ');
const expected=new Set([...audio.map(n=>'audio.'+n),...music.map(n=>'music.'+n)]);
installEvaluation({
  ink(name){assert.equal(name,'portmedia_evaluation');return I;},
  register(path,run,partial){
    const key=path.slice('operations.'.length,-4).replace('%2E','.');
    if(!expected.has(key))return;
    assert.equal(partial,true);
    assert.ok(!ports.has(key));
    assert.equal(run.length,graph.operations[key].run.length,key);
    ports.set(key,run);
  },
  load(path){
    assert.ok(!path.includes('.operations.'));
    const service=path.split('.').reduce((o,k)=>o[k],original);
    assert.equal(typeof service,'function',path);
    seen.add(path);
    return service;
  }
});
assert.deepEqual(new Set(ports.keys()),expected);
function compare(name,...args){
  const before=graph.operations[name].run,after=ports.get(name);
  let value;
  try{value=before(...args);}
  catch(e){
    assert.throws(()=>after(...args),{name:e.name,message:e.message},name);
    return;
  }
  const result=after(...args);
  near(value,result,name,0);
  assert.deepStrictEqual(result,value,name);
  return result;
}
for(const name of expected){
  compare(name,{source:null,assets:{},options:{preview:false},settings:{},map:{tempo:123},items:[],token:'b',ballot:{token:'a'}},{seed:7,host:{}});
  compare(name,{source:[],assets:{},options:{},settings:{},brief:{},spec:{},score:{},items:[],map:{}},{seed:-1});
}
assert.ok(compare('music.resolve',{map:{tempo:120},items:[{beat:1},{beat:2.5}]}));
assert.ok(compare('music.noteClip',{source:{id:'line',beat:0,length:2,voices:[{id:'lead',notes:[
  {id:'n',beat:0,duration:1,midi:56,velocity:.75},{id:'tie',beat:1,duration:1,midi:56,tie:true}
]}]}}));
const score={duration:.25,voices:[{id:'one'}],harmonies:{c:{root:60,notes:[60]}},changes:[{time:0,harmony:'c'}]};
assert.ok(compare('music.scoreAudio',{score,requests:[],options:{sampleRate:8000}}));
const source=graph.audio({sampleRate:16000,channels:1,samples:Array.from({length:4096},(_,i)=>.4*Math.sin(i*.11))});
const gesture=compare('music.extractTimbreGesture',{source,options:{}}).value;
assert.ok(compare('music.measureTimbreEvolution',{source,options:{}}));
assert.ok(compare('music.projectTimbreGesture',{source:gesture,options:{}}));
assert.ok(compare('music.matchTimbreGesture',{source:gesture,candidates:[gesture],options:{}}));
const fit=graph.instrumentFit.fit(source,{root:61});
assert.ok(compare('audio.auditionInstrumentFit',{fit:fit.value,assets:fit.assets,reference:fit.reference,
  options:{sampleRate:8000,cases:[{id:'test',midi:61,velocity:.8,gate:.06}]}}));
const arrangement={score:{harmonies:{c:{root:60,notes:[60]}}},
  motifs:{pulse:{length:1,events:[{id:'n',beat:0,duration:.5,degree:0,velocity:.8}]}},
  parts:{lead:{role:'lead',material:'pulse'}},sections:[{id:'main',bars:1,harmony:'c'}]};
const production={arrangement,patches:{glass:original.KIT.procedural.musicProduction.instrumentPresets['glass-reed']},
  tracks:{lead:{patch:'glass'}}};
assert.ok(compare('music.planProducer',{source:production,assets:{},brief:{section:'main',goal:'Test the lead.',strategies:[]}}));
const session={format:'ink-studio/music-edit-session',version:1,id:'take',sampleRate:8000,production};
for(const name of ['inspectEditSession','traceEditSession','handoffEditSession']){
  assert.ok(compare('music.'+name,{source:session,assets:{},options:{}},{}),name);
}
const request={sampleRate:8000,range:{from:{samples:0},to:{samples:1200}}};
const preview=compare('music.inspectCritiqueAudio',{source:production,assets:{},request});
assert.equal(preview.clip,preview.audio[preview.value.clips[0].id]);
const comparison=compare('music.compareCritiqueEdits',{source:production,assets:{},request:{...request,candidates:[]}});
assert.equal(comparison.candidate,comparison.original);
assert.ok(compare('music.renderEditSession',{source:session,assets:{},options:{}}));
compare('music.renderEditSession',{source:session,assets:{},options:{unsupported:true}});
assert.ok(compare('music.suggestProduction',{source:production,assets:{},options:{}}));
const orchestration=compare('music.planTimbreOrchestration',{source,production,assets:{},
  settings:{placements:[{section:'main'}],takes:[{id:'test',contour:{part:'lead'}}]}});
assert.equal(orchestration.value.variants,orchestration.variants);
// Check routing and override precedence without invoking a host.
const slots=[4,5,6,7];
const bind=I.request_composeInSession(slots);
assert.equal(bind.method,'compose');
assert.deepEqual(bind.args.map(x=>x.slot),[6,7]);
assert.deepEqual(bind.params.map(x=>x.slot),[4,5]);
assert.deepEqual(I.request_auditionInstrumentFit(slots).args.map(x=>x.slot),[4,5,7,6]);
const fields=[{key:'',slot:5},{key:'token',slot:7}];
assert.deepEqual(I.request_recordListeningRound(slots).args[1].fields,fields);
assert.deepEqual(I.request_recordPerformanceBallot(slots).args[1].fields,[...fields].reverse());
assert.deepEqual(I.output_runListeningRound([4,5,6,0,1,0,0,1]).map(x=>x.slot),[4,5,6,2,2,2,3]);
assert.ok(seen.size>=30);
report();
