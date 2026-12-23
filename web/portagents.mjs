import {incidents} from './portagents-incidents.mjs';
import {output} from './portagents-output.mjs';
import {numberValue} from './numeric-values.mjs';
import {sensors} from './portagents-sensors.mjs';
import {hydraulic} from './portagents-hydraulic.mjs';
import {choices} from './portagents-choices.mjs';
import {power} from './portagents-power.mjs';

function functions(module){
  // Decode non-finite results before they enter host buffers or callbacks.
  function decode(value){
    if(value&&typeof value==='object'&&Object.hasOwn(value,'x'))
      return {x:numberValue(value.x),y:numberValue(value.y),z:numberValue(value.z)};
    return numberValue(value);
  }
  return Object.fromEntries(Object.entries(module).map(([name,fn])=>
    [name,(...args)=>decode(fn(...args))]));
}

export function installCore({ink,original,provide}){
  const world=original('KIT.world'),I=functions(ink('portagents_core'));
  function group(name,methods,partial=[]){
    for(const [key,fn] of Object.entries(methods))
      provide('KIT.world.'+name+'.'+key,fn,{partial:partial.includes(key)});
  }
  const {influenceChoices,populationModel}=choices(I,world);
  group('influenceChoices',influenceChoices,['configure','rank']);
  group('populationModel',populationModel,['definitions','at','actor']);
  group('perceptionSensors',sensors(I,world.data.endpoint),['profile']);
  group('hydraulicFlow',hydraulic(I));
  group('powerDispatch',power(I));
}

export function installOutput({ink,original,provide}){
  const adapters=output(functions(ink('portagents_output')),original('KIT'));
  for(const [group,methods] of Object.entries(adapters))
    for(const [key,fn] of Object.entries(methods))
      provide('KIT.world.'+group+'.'+key,fn,{partial:true});
}

export function installIncidents({ink,original,provide}){
  const adapters=incidents(functions(ink('portagents_incidents')),original('KIT'));
  for(const [group,methods] of Object.entries(adapters))
    for(const [key,fn] of Object.entries(methods))
      provide('KIT.world.'+group+'.'+key,fn,{partial:!['before','draw','active','publish'].includes(key)});
}

export function install(studio){
  installIncidents(studio);
  installCore(studio);
  installOutput(studio);
}
