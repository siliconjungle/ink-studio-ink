import {installReports} from './portmusic-reports.mjs';
import {installScene} from './portmusic-scene.mjs';
import {installStreams} from './portmusic-streams.mjs';
import {installWav} from './portmusic-wav.mjs';
import {installForm} from './portmusic-form.mjs';
import {installRoutes} from './portmusic-routes.mjs';
import {installPerformance} from './portmusic-performance.mjs';
import {installRecall} from './portmusic-recall.mjs';
import {installPhrasing} from './portmusic-phrasing.mjs';
import {installArranging} from './portmusic-arranging.mjs';
import {installComposer} from './portmusic-composer.mjs';
import {installCriticism} from './portmusic-criticism.mjs';
import {installMoves} from './portmusic-moves.mjs';
import {installProduction} from './portmusic-production.mjs';
import {installPolyphony} from './portmusic-polyphony.mjs';
import {installInstruments} from './portmusic-instruments.mjs';
import {installSubtractive} from './portmusic-subtractive.mjs';
import {installClap} from './portmusic-clap.mjs';
import {installReferences} from './portmusic-references.mjs';
import {installEvidence} from './portmusic-evidence.mjs';
import {installClips} from './portmusic-clips.mjs';
import {installLive} from './portmusic-live.mjs';
import {installClock} from './portmusic-clock.mjs';
import {installExpression} from './portmusic-expression.mjs';
import {installEffects} from './portmusic-effects.mjs';
import {installMotif} from './portmusic-motif.mjs';
import {installSynth} from './portmusic-synth.mjs';
import {installMeters} from './portmusic-meters.mjs';
import {installGrid} from './portmusic-grid.mjs';
import {numberValue} from './numeric-values.mjs';

// Pitch spellings, chord dictionaries and mode offsets from p06-musical-harmony.
const names = Object.freeze(['C','C#','D','Eb','E','F','F#','G','Ab','A','Bb','B']);
const natural = { C: 0, D: 2, E: 4, F: 5, G: 7, A: 9, B: 11 };
const shapes = Object.freeze({
  major: [0,4,7], minor: [0,3,7], diminished: [0,3,6], augmented: [0,4,8],
  sus2: [0,2,7], sus4: [0,5,7], major7: [0,4,7,11], minor7: [0,3,7,10],
  dominant7: [0,4,7,10], halfDiminished7: [0,3,6,10], diminished7: [0,3,6,9],
  fifth: [0,7], unison: [0]
});
const modes = {
  major:[0,2,4,5,7,9,11], dorian:[0,2,3,5,7,9,10], phrygian:[0,1,3,5,7,8,10],
  lydian:[0,2,4,6,7,9,11], mixolydian:[0,2,4,5,7,9,10], minor:[0,2,3,5,7,8,10],
  locrian:[0,1,3,5,6,8,10], harmonicMinor:[0,2,3,5,7,8,11], melodicMinor:[0,2,3,5,7,9,11],
  majorPentatonic:[0,2,4,7,9], minorPentatonic:[0,3,5,7,10], wholeTone:[0,2,4,6,8,10],
  chromatic:Array.from({length:12},(_,i) => i)
};
modes.naturalMinor = modes.minor;
const pitch = /^([A-Ga-g])([#b♯♭]?)(-?\d{1,2})?$/u;

const bounded=(x,lo,hi)=>Number.isFinite(x)&&x>=lo&&x<=hi;
const integer=(x,lo,hi)=>Number.isSafeInteger(x)&&bounded(x,lo,hi);
function roundingMode(rounding='nearest'){
  const code=['nearest','floor','ceil'].indexOf(rounding);
  if(code<0)throw new RangeError('Scale rounding must be nearest, floor or ceil');
  return code;
}

function harmony(I){
  function parse(value,needOctave){
    const parts=pitch.exec(value);
    if(!parts)throw new TypeError('Expected a pitch name or MIDI number');
    const [,letter,alter,octave]=parts;
    if(needOctave&&octave===undefined)throw new TypeError('Note names need an octave such as C4');
    return I.midi(needOctave?Number(octave):-1,natural[letter.toUpperCase()],alter?'#♯'.includes(alter)?1:-1:0);
  }
  function midi(value){
    if(typeof value==='string')value=parse(value,true);
    if(typeof value!=='number'||!I.valid(value))throw new RangeError('MIDI pitch must be an integer from 0 to 127');
    return value;
  }
  const pitchClass=value=>I.pc(typeof value==='string'?parse(value,false):midi(value));
  const pitchName=value=>names[I.pc(midi(value))]+I.octave(midi(value));
  function fifths(from,to){
    const {distance,steps,path}=I.fifths(pitchClass(from),pitchClass(to));
    return {distance,steps,path:path.map(i=>names[i])};
  }
  function chord(root,quality='major',inversion=0){
    if(!Object.hasOwn(shapes,quality)||!integer(inversion,0,shapes[quality].length-1))
      throw new RangeError('Unknown chord quality or invalid inversion');
    return I.chord(midi(root),shapes[quality],inversion).map(midi);
  }
  function scaleSteps(mode='major'){
    if(typeof mode==='string'&&Object.hasOwn(modes,mode))return modes[mode].slice();
    if(!Array.isArray(mode)||mode.length>12||!Array.from(mode).every(Number.isSafeInteger)||!I.increasing(mode))
      throw new RangeError('Use a named scale or increasing semitone offsets starting at zero');
    return mode.slice();
  }
  function scale(root,mode){
    const base=midi(root),steps=scaleSteps(mode);
    return {root:base,steps,notes:I.chord(base,steps,0).map(midi)};
  }
  function scaleChord(root,mode,degree=1,size=3,inversion=0){
    const base=midi(root),steps=scaleSteps(mode);
    if(!integer(degree,1,64)||!integer(size,1,8)||!integer(inversion,0,size-1))
      throw new RangeError('Scale chords need a one-based degree, bounded size, and valid inversion');
    const v=I.voicing(base,steps,degree,size,inversion);
    const quality=Object.keys(shapes)[I.quality(v.shape,Object.values(shapes))]??'custom';
    return {root:midi(v.root),notes:v.notes.map(midi),quality};
  }
  function mapScale(mode,rounding='nearest'){
    const steps=scaleSteps(mode),code=roundingMode(rounding);
    return value=>{
      if(!Number.isFinite(value))throw new RangeError('Scale input must be finite');
      return I.map_scale(steps,value,code);
    };
  }
  function quantizePitch(value,root,mode,rounding){
    if(!bounded(value,0,127))throw new RangeError('Pitch must be between MIDI 0 and 127');
    return I.quantize(value,midi(root),scaleSteps(mode),roundingMode(rounding));
  }
  function ratio(semitones,tuning,quality){
    const kind=quality==='diminished'||quality==='halfDiminished7'?1:quality==='diminished7'?2:
      quality==='augmented'?3:quality==='dominant7'?4:0;
    return numberValue(I.ratio(+semitones,tuning==='equal',kind));
  }
  function interval(a,b,{maxTerm=12}={}){
    if(!bounded(a,1e-6,1e6)||!bounded(b,1e-6,1e6)||!integer(maxTerm,2,32))
      throw new RangeError('Expected positive frequencies and a ratio term limit of 2 to 32');
    const v=I.interval(a,b,maxTerm);
    return {...v,period:v.aligned?v.period:null};
  }
  function roughness(spectra){
    if(!Array.isArray(spectra)||spectra.length>16||!Array.from(spectra).every(row=>
      Array.isArray(row)&&row.length<=40&&Array.from(row).every(p=>Array.isArray(p)&&p.length===2&&
        bounded(p[0],1e-6,1e6)&&bounded(p[1],0,32))))
      throw new RangeError('Roughness expects bounded spectra of frequency and amplitude pairs');
    return I.roughness(spectra.map(row=>row.map(([hz,amp])=>({hz,amp}))));
  }
  function lead(previous,notes){
    // Preserve strict equality and null rests across the numeric ABI. Use
    // the source array's map for typed arrays and sparse previous voices.
    const size=notes.length;
    if((1<<size)<0)throw new RangeError('Invalid typed array length: '+(1<<size));
    const pairs=Array.from({length:size&31},(_,i)=>Array.from({length:size},(_,j)=>{
      const a=previous[i],b=notes[j],equal=a===b,rest=a===null||b===null;
      return {equal,rest,a:equal||rest?0:+a,b:equal||rest?0:+b};
    }));
    const choices=I.lead(pairs,Array.from({length:previous.length},(_,i)=>i in previous));
    return previous.map((_,i)=>notes[choices[i]]);
  }
  return {midi,pitchClass,pitchName,fifths,chord,scaleSteps,scale,scaleChord,mapScale,quantizePitch,ratio,interval,roughness,lead};
}

function harmonicBridge(I){
  function compile(raw){
    if(!raw||![Object.prototype,null].includes(Object.getPrototypeOf(raw))||
      !Object.keys(raw).every(key=>['track','lead','steps','velocity','range'].includes(key))||
      typeof raw.track!=='string'||!/^[a-z][a-z0-9_-]{0,47}$/i.test(raw.track)||
      ['constructor','prototype','__proto__'].includes(raw.track))
      throw new RangeError('A harmonic bridge needs a pitched track');
    const {track,lead=.28,steps=2,velocity=.48,range=[48,84]}=raw;
    if(!Array.isArray(range)||range.length!==2||![lead,steps,velocity,range[0],range[1]].every(Number.isFinite)||
      !I.playable(lead,steps,velocity,range[0],range[1]))
      throw new RangeError('Invalid harmonic bridge lead, steps, velocity or playable range');
    return {track,lead,steps,velocity,range:range.slice()};
  }
  function chord(score,entry){
    const changes=score.program.events,at=I.last_change(changes.map(row=>row.time),entry)-1;
    const row=changes[at];
    if(!row)return null;
    const pitches=row.voices.map(v=>v.midi).filter(x=>x!==null);
    if(!pitches.length)return null;
    const classes=new Set(pitches.map(x=>numberValue(I.tone(+x))));
    return {name:row.harmony,root:row.root,quality:row.quality,pitches,classes,until:changes[at+1]?.time??score.end};
  }
  function line(sounding,target,{track,range,steps}){
    if(!sounding.length)return [];
    return I.bridge(sounding.map(v=>({pitch:v.pitch,local:v.part===track})),Array.from(target.classes),
      range[0],range[1],+steps);
  }
  return {compile,chord,line};
}

// These paths still use host-side decisions in addition to the Ink kernels.
// Keep this inventory at the public boundary so alias coverage stays identical.
const mixed=new Set([
  'musicCompositionMoves.intervals', // chord selection and deduplication
  'musicHarmonicBridge.chord',       // voice filtering
  'musicNoteExpression.compile',     // lane precedence and knot union
  'musicLayerGain.curves',           // mutable lane registration and reader lifetime
  'musicGestures.perform','musicGestures.automate', // field selection and mixer lanes
  'musicCueMap.cursor','musicCueMap.equalizer'      // transport and reset logic
].map(k=>'KIT.procedural.'+k));
for(const base of ['KIT.music.production','KIT.procedural.musicProduction']){
  for(const key of ['applyChokes','prepareVoice','meters','loudness'])mixed.add(base+'.'+key);
}
export function install({ink,provide:register,original,load}){
  const provide=(path,fn,options)=>register(path,fn,mixed.has(path)?{partial:true}:options);
  installReports(ink('portmusic_reports'),provide,load);
  installScene(ink('portmusic_scene'),provide,load,original);
  installStreams(ink('portmusic_streams'),provide,load);
  installWav(ink('portmusic_wav'),provide);
  installForm(ink('portmusic_form'),provide,load);
  installRoutes(ink('portmusic_routes'),provide,load);
  installPerformance(ink('portmusic_performance'),provide,load);
  installRecall(ink('portmusic_recall'),provide,load);
  installPhrasing(ink('portmusic_phrasing'),provide,load);
  installArranging(ink('portmusic_arranging'),provide,load);
  const composer=installComposer(ink('portmusic_composer'),provide,load);
  installCriticism(ink('portmusic_criticism'),provide,load,composer);
  installMoves(ink('portmusic_moves'),provide,load);
  installProduction(ink('portmusic_production'),provide,load);
  installPolyphony(ink('portmusic_polyphony'),provide,load);
  installInstruments(ink('portmusic_instruments'),provide,load);
  installSubtractive(ink('portmusic_subtractive'),provide,load);
  installClap(ink('portmusic_clap'),provide,load);
  installReferences(ink('portmusic_references'),provide);
  installEvidence(ink('portmusic_evidence'),provide,load);
  installClips(ink('portmusic_clips'),provide,load,original);
  installClock(ink('portmusic_clock'),provide,load);
  installLive(ink('portmusic_live'),provide,original);
  installMotif(ink('portmusic_motif'),provide,original,load);
  installExpression(ink('portmusic_expression'),provide);
  installEffects(ink('portmusic_effects'),provide);
  installSynth(ink('portmusic_synth'),provide);
  installMeters(ink('portmusic_meters'),provide);
  installGrid(ink('portmusic_grid'),provide);
  const core=ink('portmusic_core'),api=harmony(core);
  provide('KIT.procedural.musicCompositionMoves.intervals',(chord,score)=>{
    if(!chord)return [];
    const spec=score.arrangement.score.harmonies[chord.harmony];
    const notes=spec.notes?spec.notes.filter(v=>v!==null).map(api.midi):api.chord(chord.root,chord.quality);
    return [...new Set((notes.length?notes:[api.midi(chord.root)]).map(n=>core.pc(n)))];
  });
  for(const [key,fn] of Object.entries(harmonicBridge(core)))provide('KIT.procedural.musicHarmonicBridge.'+key,fn);
  for(const base of ['KIT.music.score.harmony','KIT.procedural.musicScore.harmony','KIT.procedural.musicHarmony'])
    for(const [name,fn] of Object.entries(api))provide(base+'.'+name,fn);
}
