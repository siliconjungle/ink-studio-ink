import {installLinked} from './studio-linked.mjs';
import {numberValue} from './numeric-values.mjs';

// Each entry has a reviewed public signature. Scanned candidates never
// become replacements based on a function name or one successful sample.
export const kernels=[
  ['KIT.performanceMotion.wrap','cycle'],
  ['KIT.clouds.dim','cloudDim'],['CloudField.dim','cloudDim'],
  ['KIT.procedural.musicInstruments.clamp','instrumentClamp'],
  ['KIT.procedural.lightSchedule.emissionScale','lightEmission'],
  ['KIT.timeline.camera.fov.validate','validFov'],
  ['KIT.timeline.camera.railProgress.validate','validRailProgress'],
  ['KIT.world.fields.clamp','fieldClamp'],
  ['KIT.world.fields.hysteresis','hysteresis',['boolean','number','number','number']],
  ['KIT.world.stickSlip.dynamic','dynamicFriction'],
  ['KIT.world.gestureScoreData.clamp','scoreClamp'],
  ['KIT.world.gestureScoreData.mix','scoreMix'],
  ['SplatEffects.clamp','splatClamp'],
  ['ArtPasses.over','composite']
];

export function install({ink,provide}){
  installLinked({ink,provide});
  const f=ink('studio_scalars'),bound=new Map();
  for(const [path,name] of kernels){
    if(!bound.has(name)){
      const func=f[name];
      if(typeof func!=='function')throw Error('Missing raised Studio kernel '+name);
      bound.set(name,(...args)=>numberValue(func(...args)));
    }
    provide(path,bound.get(name));
  }
}
