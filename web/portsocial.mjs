import {timing} from './portsocial-timing.mjs';
import {measurements} from './portsocial-signal.mjs';
import {crossings} from './portsocial-crossings.mjs';
import {direct,rootSolver,sparseSolver} from './portsocial-solvers.mjs';
import {spatialFields} from './portsocial-spatial.mjs';
import {facts} from './portsocial-facts.mjs';

import {runtimeServices} from './portsocial-runtime.mjs';
import {simulationServices} from './portsocial-simulation.mjs';
import {eventServices} from './portsocial-events.mjs';
import {policies} from './portsocial-policy.mjs';
import {exchanges} from './portsocial-exchange.mjs';
import {sediment} from './portsocial-sediment.mjs';
import {friction} from './portsocial-friction.mjs';
import {stories} from './portsocial-story.mjs';

// These still walk dynamic story graphs or use Studio's validation,
// equality, query registry, callback or checkpoint services.
const partialMethods={
  // Contact hashing, provider registration, mutable bed updates and
  // transactional endpoint writes retain host callbacks or orchestration.
  transferCoupling:['registerLaw','create'],
  stickSlip:['contact'],
  sediment:['create'],
  query:['projection','keyedChanges'],
  storyCleanup:['compile'],
  storyBudgets:['create','unrelated'],
  soundEvents:['describe'],
  stepDebug:['capture','firstDivergence'],
  runRecords:['capture','playback','mismatch'],
  simulationAggregate:['advance'],
  simulationChunks:['compile','mergeWrites'],
  simulationTransport:['compile'],
  storyCallbacks:['compile','inspect','checkUse'],
  storyCommitments:['checkProposal','compile','attempt','valid','inspect'],
  storyHandoffs:['compile','attempt','valid','inspect'],
  storyChildren:['validResults','opened'],
  storyStages:['advance','confirm','validate','eligibility','clearProgress'],
  storyTriggers:['validEvidence'],
  storyEvidence:['observe','valid'],
  storyBeats:['compile','valid','inspect'],
  storyDecisions:['compile','valid','inspect'],
  storyDeadlines:['advance','valid']
};

export function install({ink,provide,original}){
  const K=original('KIT');
  const timingGroups=timing(ink('portsocial_core'),K);
  const numerics=ink('portsocial_numerics');
  const sparse=sparseSolver(ink('portsocial_sparse'));
  provide('KIT.world.sparseSolver',sparse,{partial:false});
  const story=stories(ink('portsocial_story'),K);
  const run=runtimeServices(ink('portsocial_runtime'),K);
  const {simulationPlace,...simulation}=simulationServices(ink('portsocial_simulation'),K,original);
  provide('KIT.world.simulationPlace',simulationPlace,{partial:true});
  const groups={
    ...timingGroups,
    ...run,...story,...simulation,...policies(ink('portsocial_policy'),K),
    ...exchanges(ink('portsocial_exchange'),K),
    sediment:sediment(ink('portsocial_sediment')),
    stickSlip:friction(ink('portsocial_friction'),K),
    query:{...story.query,...run.query},
    storyEvents:eventServices(ink('portsocial_events'),K),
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
      const partial=['runtime','storyEvents'].includes(group)||
        ['at','within','select','boundaries','schedules','policy','add','define','bind'].includes(name)||
        (partialMethods[group]?.includes(name)??false);
      provide('KIT.world.'+group+'.'+name,fn,{partial});
    }
  }
}
