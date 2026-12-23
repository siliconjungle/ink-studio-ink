import {installMaterials} from './lighting-materials.mjs';
import {schedule,relight} from './lighting-schedule.mjs';
import {selectors,rigs} from './lighting-targets.mjs';
import {installLive} from './lighting-live.mjs';

export function install(studio){
  const {ink,load,provide}=studio;
  installMaterials(studio,ink('lighting_materials'));
  installLive(studio);
  const I=ink('lighting_schedule');
  for(const [key,fn] of Object.entries(schedule(I)))provide('KIT.procedural.lightSchedule.'+key,fn);
  const T=ink('lighting_targets'),target=selectors(T);
  for(const [key,fn] of Object.entries(target))provide('TargetSelectors.'+key,fn);
  // The sky installer runs later in the link order. Resolve it when sampling.
  const rig=rigs(T,target,{settings:(...args)=>load('CelestialTracks.settings')(...args)});
  provide('KIT.splatRelighting.settings',rig.settings);
  provide('KIT.splatRelighting.frame',rig.frame);
  provide('KIT.splatRelighting.rows',relight(I,target));
}
