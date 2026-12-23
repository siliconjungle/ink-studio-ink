import {timing} from './portsocial-timing.mjs';
import {measurements} from './portsocial-signal.mjs';
import {facts} from './portsocial-facts.mjs';

export function install({ink,provide,original}){
  const K=original('KIT');
  const groups={
    ...timing(ink('portsocial_core'),K),
    ...facts(ink('portsocial_facts')),
    traceMeasurements:measurements(ink('portsocial_signal'),K)
  };
  for(const [group,entries] of Object.entries(groups)){
    for(const [name,fn] of Object.entries(entries)){
      // Original data checks, cloning/freezing and the spectrum FFT remain host services.
      const partial=group==='timedEvents'||['schedules','policy','add',
        'arrival','window','withChannel','frequency','decay'].includes(name);
      provide('KIT.world.'+group+'.'+name,fn,{partial});
    }
  }
}
