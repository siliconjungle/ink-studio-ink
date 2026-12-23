import {installMaterials} from './lighting-materials.mjs';
import {schedule,relight} from './lighting-schedule.mjs';

export function install(studio){
  const {ink,original,provide}=studio;
  installMaterials(studio,ink('lighting_materials'));
  const I=ink('lighting_schedule');
  for(const [key,fn] of Object.entries(schedule(I)))provide('KIT.procedural.lightSchedule.'+key,fn);
  provide('KIT.splatRelighting.rows',relight(I,original('TargetSelectors')),{partial:true});
}
