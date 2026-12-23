import {timing} from './portsocial-timing.mjs';
import {measurements} from './portsocial-signal.mjs';
import {crossings} from './portsocial-crossings.mjs';
import {direct,rootSolver,sparseSolver} from './portsocial-solvers.mjs';
import {spatialFields} from './portsocial-spatial.mjs';
import {facts} from './portsocial-facts.mjs';

export function install({ink,provide,original}){
  const K=original('KIT');
  const timingGroups=timing(ink('portsocial_core'),K);
  const numerics=ink('portsocial_numerics');
  const sparse=sparseSolver(ink('portsocial_sparse'));
  provide('KIT.world.sparseSolver',sparse,{partial:false});
  const groups={
    ...timingGroups,
    solvers:{...direct(ink('portsocial_direct')),root:rootSolver(numerics),sparse},
    signalCrossings:{...timingGroups.signalCrossings,...crossings(numerics,K)},
    spatialFields:spatialFields(ink('portsocial_spatial'),K),
    ...facts(ink('portsocial_facts')),
    traceMeasurements:measurements(ink('portsocial_signal'))
  };
  for(const [group,entries] of Object.entries(groups)){
    for(const [name,fn] of Object.entries(entries)){
      // Remaining host work includes event queues, schedule assembly,
      // frame resolution and causal signal history.
      const partial=['at','within','select','boundaries','schedules','policy','add','define','bind'].includes(name);
      provide('KIT.world.'+group+'.'+name,fn,{partial});
    }
  }
}
