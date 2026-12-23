import assert from 'node:assert/strict';
import studio from 'ink-studio';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/core.mjs';
import {install} from '../web/portmusic.mjs';

const {near,report,random}=suite('music harmony');
const entries=new Map(),bridge={},registered=new Set(),partial=new Set();
let intervals;
install({ink:name=>name==='portmusic_core'?I:{},provide(path,fn,options){
  if(options?.partial)partial.add(path);
  if(path.endsWith('.intervals'))intervals=fn;
  assert.ok(!registered.has(path),path);
  registered.add(path);
  assert.equal(typeof path.split('.').reduce((v,k)=>v[k],path.startsWith('studio.')?{studio}:original),'function',path);
  assert.equal(typeof fn,'function',path);
  if(path.includes('HarmonicBridge.'))bridge[path.split('.').at(-1)]=fn;
  if(!path.includes('armony.'))return;
  assert.ok(!entries.has(path));
  entries.set(path,fn);
}});
assert.equal(registered.size,232);
const expectedPartial=new Set(['studio.createSceneAudio','studio.decodeWav','studio.readWav']);
for(const name of ['KIT.music.composer','KIT.procedural.musicComposer'])
  for(const key of ['makePhrase','compose','reference','revise','locks','audition','analyze','suggest'])
    expectedPartial.add(name+'.'+key);
for(const move of ['bass-move','contrary','drum-answer','empty-beat','handoff','note-gesture','pedal','suspension'])
  expectedPartial.add('KIT.procedural.musicCompositionMoves.moves.'+move);
for(const name of ['KIT.music.composer.motif','KIT.procedural.musicComposer.motif','KIT.procedural.musicMotif'])
  for(const fn of ['motif','inspect','vary','generate'])expectedPartial.add(name+'.'+fn);
for(const name of ['KIT.music.production','KIT.procedural.musicProduction'])
  for(const fn of ['applyChokes','prepareVoice','meters','loudness','live.fromTrace','live.openReplay','live.replay',
    'scoreStrip','renderCompiled','render','renderSessionSource','mapGroove','inspect','mapCue','planPerformances','revise','suggest','analyze','audition'])
    expectedPartial.add(name+'.'+fn);
for(const key of ['CueMap.report','Gestures.score','LiveStreams.open','ComparisonPCM.mix','WholeForm.brief','WholeForm.round','CompositionMoves.round','ArrangementLocks.round',
  'TimingEdits.address','TimingEdits.key','PhraseRoutes.create','PhraseRoutes.signature','PhraseRoutes.sharesGrid',
  'PhrasePerformance.compile','PhrasePerformance.comp','MotifRecall.history','MotifRecall.realize','Phrasing.apply','Phrasing.releases','CompositionMoves.intervals','HarmonicBridge.chord','NoteExpression.compile','LayerGain.curves',
  'NoteClips.clip','NoteClips.edit','NoteClips.rows','Gestures.perform','Gestures.automate','CueMap.cursor','CueMap.equalizer',
  'Ambience.open','LiveScoring.open','Timing.compile','Timing.resolveItems','TimingEdits.compile',
  'CritiqueEvidence.address','CritiqueEvidence.stats','CritiqueEvidence.measure','CritiqueEvidence.snippets',
  'CritiqueDiagnosis.describeAttack','CritiqueDiagnosis.trimAttack',
  'Instruments.compile','Subtractive.articulate','ScoreSynth.render','Clap.events','Clap.render'])
  expectedPartial.add('KIT.procedural.music'+key);
assert.deepEqual(partial,expectedPartial);
for(const notes of [undefined,[],[null],['C4',60,'D5',null,74],['G#9']]){
  const score={arrangement:{score:{harmonies:{key:{notes}}}}};
  for(const chord of [null,{harmony:'key',root:'B3',quality:'dominant7'}]){
    const run=f=>{try{return f(chord,score);}catch(e){return [e.name,e.message];}};
    assert.deepEqual(run(intervals),run(original.KIT.procedural.musicCompositionMoves.intervals));
  }
}
assert.equal(entries.size,42);
const outcome=f=>{
  try{return {value:f()};}catch(e){return {type:e.name,message:e.message};}
};
for(const base of ['KIT.music.score.harmony','KIT.procedural.musicScore.harmony','KIT.procedural.musicHarmony']){
  const ref=base.split('.').reduce((v,key)=>v[key],original);
  function compare(name,...args){
    const fn=entries.get(base+'.'+name);
    const call=f=>{
      const result=f(...args);
      return name==='mapScale'?[-1,0,1/12,3/12,0.51,0.96,1,2,NaN,'1'].map(x=>outcome(()=>result(x))):result;
    };
    const label=base+'.'+name+' '+JSON.stringify(args);
    const expected=outcome(()=>call(ref[name])),actual=outcome(()=>call(fn));
    near(expected,actual,label,0);
    assert.deepEqual(actual,expected,label);
  }
  for(const v of [0,-0,1,59,127,128,1.1,NaN,Infinity,null,undefined,'C','gb','a♯3','B#-2','C♭4','G9','Cb-1','G#9','H4','A22'])
    for(const key of ['midi','pitchClass','pitchName'])compare(key,v);
  for(let a=0;a<12;a++)for(let b=0;b<12;b++)compare('fifths',a,b);
  compare('fifths','B♭','F#');
  for(const quality of [undefined,'minor','halfDiminished7','dominant7','diminished','diminished7','augmented','unison','bad']){
    for(const i of [-1,0,1,2,3,4])compare('chord','C4',quality,i);
    for(const n of [-15,-1,0,6,8,9,10,12,17,1.5,NaN,Infinity]){
      compare('ratio',n,'just',quality);
      compare('ratio',n,'equal',quality);
    }
  }
  compare('chord',125);
  for(const mode of [undefined,'naturalMinor','wholeTone','minorPentatonic','chromatic',[0],[0,1,11],[0,0],[1],[],[0,,3],'bad',null]){
    compare('scaleSteps',mode);
    compare('scale',60,mode);
    compare('scale',125,mode);
    for(const args of [[],[1,4,1],[3,5,4],[2,8,7],[0],[1,3,3],[64,1]])compare('scaleChord','C1',mode,...args);
    for(const rounding of [undefined,'floor','ceil','bad']){
      compare('mapScale',mode,rounding);
      for(const v of [-1,0,1,60.5,61,126.9,127,128])compare('quantizePitch',v,62,mode,rounding);
    }
  }
  for(const args of [[440,660],[441,440],[220,440,{maxTerm:2}],[1e-6,1e6],[0,2],[1,2,{maxTerm:33}]])compare('interval',...args);
  for(let i=0;i<30;i++)compare('interval',random()*500,random()*500,{maxTerm:32});
  for(const spectra of [[],[[]],[[[220,1]],[[220,0]]],[[[220,1],[440,.5]],[[231,.3]],[[512,2]]],[[[1,33]]],null])
    compare('roughness',spectra);
  for(const args of [[[],[]],[[1],[]],[[1,2,3],[2,1]],[[60,null,67],[null,67,59]],[[60,60],[61,59]],[[60,,62],[59,61,65]],
    [new Uint8Array([60,67]),[68,59]],[[null,null],[null,64]]])compare('lead',...args);
  const voices=()=>Array.from({length:5},()=>random()<.2?null:Math.floor(random()*24)+48);
  for(let i=0;i<15;i++)compare('lead',voices(),voices());
}
const ref=original.KIT.procedural.musicHarmonicBridge;
const track='bass';
for(const row of [{track},{track,lead:.08,steps:3,velocity:.05,range:[12,17]},{track,steps:1.5},
  {track,range:[20,24]},{track,range:['48',84]},{track:'constructor'},{track,lead:1},null]){
  assert.deepEqual(outcome(()=>bridge.compile(row)),outcome(()=>ref.compile(row)));
}
const events=[[60,null,67,72],[],[65,69,72]].map((notes,time)=>({time,harmony:'test',root:notes[0],
  quality:'custom',voices:notes.map(midi=>({midi}))}));
const score={program:{events},end:4};
for(const t of [-1,-1e-8,0,.99,1,1.999999999,2,5])
  assert.deepEqual(bridge.chord(score,t),ref.chord(score,t));
for(let i=0;i<120;i++){
  const sounding=Array.from({length:i%6},(_,j)=>({pitch:Math.floor(random()*50)+35,part:j%2?track:'keys'}));
  const target={classes:new Set(Array.from({length:i%9},()=>Math.floor(random()*12)))};
  const options={track,steps:1+i%3,range:[48,60+i%24]};
  const actual=bridge.line(sounding,target,options),expected=ref.line(sounding,target,options);
  near(expected,actual,'bridge.line',0);
  assert.deepEqual(actual,expected);
}
report();
