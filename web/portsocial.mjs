import {surfaceCharts} from './portsocial-charts.mjs';
import {randomness} from './portsocial-random.mjs';
import {sensorSources} from './portsocial-sensors.mjs';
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
import {quantities} from './portsocial-units.mjs';
import {simulationInputs} from './portsocial-inputs.mjs';
import {solvers as waveSolvers} from './portsocial-acoustics.mjs';
import {waterBoundaries} from './portsocial-water.mjs';
import {waveTopology} from './portsocial-waves.mjs';
import {stories} from './portsocial-story.mjs';

// These still walk dynamic story graphs or use Studio's validation,
// equality, query registry, callback or checkpoint services.
const partialMethods={
  // Contact hashing, provider registration, mutable bed updates and
  // transactional endpoint writes retain host callbacks or orchestration.
  // Dynamic chart allocation, brush compilation, and material appearance
  // still use Studio's atlas and channel services.
  surfaceState:['init','fragment','checkStamp','apply','validate','sample','materialSampler','captured','bindCaptured'],
  sensorSources:['prepare'],
  transferCoupling:['registerLaw','create'],
  stickSlip:['contact'],
  sediment:['create'],
  waveTopology:['compile'],
  waveNetworks:['prepare'],
  waterBoundaries:['create'],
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
  // Share one handle registry across aliases. Host services still manage
  // identity, checkpoints, recipe assembly, ordering and noise sampling.
  const random=randomness(ink('portsocial_random'),K,original('Randomness'));
  for(const [name,fn] of Object.entries(random)){
    provide('KIT.random.'+name,fn,{partial:true});
    provide('KIT.procedural.random.'+name,fn,{partial:true});
    if(name!=='spatial')provide('Randomness.'+name,fn,{partial:true});
  }
  // Both public quantity namespaces expose the same functions. Exact
  // rational clocks and Studio's immutable unit cache retain host services.
  const units=quantities(ink('portsocial_units'),K);
  for(const [name,fn] of Object.entries(units)){
    for(const prefix of ['KIT.quantities.','KIT.procedural.quantities.'])
      provide(prefix+name,fn,{partial:name!=='rateText'});
  }
  for(const [name,fn] of Object.entries(simulationInputs(ink('portsocial_inputs'),K))){
    provide('KIT.simulationInputs.'+name,fn,{partial:['validate','create','open','tracks'].includes(name)});
  }
  const timingGroups=timing(ink('portsocial_core'),K);
  const numerics=ink('portsocial_numerics');
  const sparse=sparseSolver(ink('portsocial_sparse'));
  provide('KIT.world.sparseSolver',sparse,{partial:false});
  const story=stories(ink('portsocial_story'),K);
  const run=runtimeServices(ink('portsocial_runtime'),K);
  const {simulationPlace,...simulation}=simulationServices(ink('portsocial_simulation'),K,original);
  provide('KIT.world.simulationPlace',simulationPlace,{partial:true});
  const topology=waveTopology(ink('portsocial_waves'),K);
  const {waveDistributed,waveDelay,waveNetworks}=waveSolvers(ink('portsocial_acoustics'),K,topology);
  provide('KIT.world.waveDistributed',waveDistributed,{partial:true});
  provide('KIT.world.waveDelay',waveDelay,{partial:true});
  const groups={
    ...timingGroups,
    surfaceState:surfaceCharts(ink('portsocial_charts'),K),
    sensorSources:sensorSources(ink('portsocial_sensors'),K),
    ...run,...story,...simulation,...policies(ink('portsocial_policy'),K),
    ...exchanges(ink('portsocial_exchange'),K),
    waveTopology:topology,waveNetworks,
    waterBoundaries:waterBoundaries(ink('portsocial_water'),K),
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
