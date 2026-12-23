import {timing} from './portsocial-timing.mjs';
import {measurements} from './portsocial-signal.mjs';
import {crossings} from './portsocial-crossings.mjs';
import {direct,rootSolver,sparseSolver} from './portsocial-solvers.mjs';
import {spatialFields} from './portsocial-spatial.mjs';
import {facts} from './portsocial-facts.mjs';

import {stories} from './portsocial-story.mjs';

// These still walk dynamic story graphs or use Studio's validation,
// equality, query registry, callback or checkpoint services.
const partialStory={
  query:['condition'],
  storyCallbacks:['compile','inspect','checkUse'],
  storyCommitments:['checkProposal','compile','attempt','validCallbacks','valid','inspect'],
  storyHandoffs:['compile','attempt','valid','inspect'],
  storyChildren:['capture','validResults','inspect','opened'],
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
  const groups={
    ...timingGroups,
    ...stories(ink('portsocial_story'),K),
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
      const partial=['at','within','select','boundaries','schedules','policy','add','define','bind'].includes(name)||
        (partialStory[group]?.includes(name)??false);
      provide('KIT.world.'+group+'.'+name,fn,{partial});
    }
  }
}
