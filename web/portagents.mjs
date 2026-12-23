import {presentation} from './portagents-presentation.mjs';
import {occupancyReader} from './portagents-occupancy.mjs';
import {kernelSessions} from './portagents-kernels.mjs';
import {navigation} from './portagents-navigation.mjs';
import {eventOutputs} from './portagents-events.mjs';
import {resonance} from './portagents-resonance.mjs';
import {modal} from './portagents-modal.mjs';
import {records} from './portagents-records.mjs';
import {portals} from './portagents-portals.mjs';
import {phonemes} from './portagents-phonemes.mjs';
import {cels} from './portagents-cels.mjs';
import {mouth} from './portagents-mouth.mjs';
import {phases} from './portagents-phases.mjs';
import {signals} from './portagents-signals.mjs';
import {meshContacts} from './portagents-mesh.mjs';
import {volumes} from './portagents-volumes.mjs';
import {observations} from './portagents-observations.mjs';
import {integrator} from './portagents-integrator.mjs';
import {gesture} from './portagents-score.mjs';
import {movement} from './portagents-movement.mjs';
import {motion} from './portagents-motion.mjs';
import {stream} from './portagents-stream.mjs';
import {supplyQuery} from './portagents-supply.mjs';
import {flow} from './portagents-flow.mjs';
import {bonds} from './portagents-bonds.mjs';
import {lifecycle} from './portagents-lifecycle.mjs';
import {models} from './portagents-models.mjs';
import {modelChanges} from './portagents-changes.mjs';
import {input} from './portagents-input.mjs';
import {interactions} from './portagents-interaction.mjs';
import {processor} from './portagents-processor.mjs';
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
  const id=value=>typeof value==='string'&&I.identifier(value);
  function endpoint(value){
    const parts=typeof value==='string'?value.split('/'):[];
    if(parts.length!==2||!parts.every(id))throw Error('Expected system/port, got '+value);
    return parts;
  }
  const {influenceChoices,populationModel}=choices(I,world.query,id,endpoint);
  group('influenceChoices',influenceChoices,['configure','rank']);
  group('populationModel',populationModel,['definitions']);
  group('perceptionSensors',sensors(I,endpoint));
  group('hydraulicFlow',hydraulic(I));
  group('powerDispatch',power(I));
}

export function installOutput({ink,original,provide}){
  const adapters=output(functions(ink('portagents_output')),original('KIT'));
  for(const [group,methods] of Object.entries(adapters))
    for(const [key,fn] of Object.entries(methods))
      provide('KIT.world.'+group+'.'+key,fn,{partial:['validate','surface','fieldMesh','trace','audio','points'].includes(key)});
}

export function installIncidents({ink,original,provide}){
  const adapters=incidents(functions(ink('portagents_incidents')),original('KIT'));
  for(const [group,methods] of Object.entries(adapters))
    for(const [key,fn] of Object.entries(methods))
      provide('KIT.world.'+group+'.'+key,fn,{partial:!['before','draw','active','publish'].includes(key)});
}

export function installProcessor({ink,provide}){
  const api=processor(functions(ink('portagents_processor')));
  for(const [group,methods] of Object.entries(api))
    for(const [key,fn] of Object.entries(methods))
      provide('KIT.world.'+group+'.'+key,fn,{partial:key==='create'});
}

export function installInteraction({ink,provide,original}){
  const {components,...actions}=interactions(functions(ink('portagents_interaction')),original('KIT'));
  for(const [key,fn] of Object.entries(actions))provide('KIT.world.interactions.'+key,fn);
  for(const [key,fn] of Object.entries(components)){
    provide('KIT.world.interactionComponents.'+key,fn,{partial:true});
    provide('KIT.world.interactions.components.'+key,fn,{partial:true});
  }
}

export function installInput({ink,provide,original,load}){
  const methods=input(functions(ink('portagents_input')),original('KIT'),load);
  for(const [group,entries] of Object.entries(methods))
    for(const [name,fn] of Object.entries(entries))
      provide('KIT.world.'+group+'.'+name,fn,{partial:!['channelId','lane','numeric','header','decode','decodeMIDI'].includes(name)});
}

export function installChanges({ink,original,provide,load}){
  provide('KIT.world.modelChanges.create',modelChanges(functions(ink('portagents_changes')),original('KIT'),load),{partial:true});
}

export function installModels({ink,original,provide}){
  const api=models(functions(ink('portagents_models')),original('KIT'));
  provide('KIT.world.manifest',api.manifest,{partial:true});
  for(const [key,fn] of Object.entries(api.models))
    provide('KIT.world.models.'+key,fn,{partial:key!=='system'});
}

export function installLifecycle({ink,original,provide}){
  const groups=lifecycle(functions(ink('portagents_lifecycle')),original('KIT'));
  for(const [group,entries] of Object.entries(groups))
    for(const [key,fn] of Object.entries(entries))
      provide('KIT.world.'+group+'.'+key,fn,{partial:!['begin','validate','reservation','deferred'].includes(key)});
}

export function installBonds({ink,provide}){
  for(const [key,fn] of Object.entries(bonds(functions(ink('portagents_bonds')))))
    provide('KIT.world.materialBonds.'+key,fn,{partial:false});
}

export function installFlow({ink,original,provide}){
  const groups=flow(functions(ink('portagents_flow')),original('KIT.world'));
  for(const [group,methods] of Object.entries(groups))
    for(const [key,fn] of Object.entries(methods))
      provide('KIT.world.'+group+'.'+key,fn,{partial:key==='advance'||key==='work'||key==='compile'});
}

export function installSupply({ink,provide}){
  provide('KIT.world.logisticsQuery.create',supplyQuery(functions(ink('portagents_supply'))),{partial:false});
}

export function installStream({ink,original,provide}){
  const groups=stream(functions(ink('portagents_stream')),original('KIT'));
  for(const [group,methods] of Object.entries(groups))
    for(const [key,fn] of Object.entries(methods))
      provide('KIT.world.'+group+'.'+key,fn,{partial:key==='create'||key==='receiver'});
}

export function installMotion({ink,original,provide}){
  const methods=motion(functions(ink('portagents_motion')),original('KIT'));
  for(const [key,fn] of Object.entries(methods))
    provide('KIT.world.motionSound.'+key,fn,{partial:key!=='mapRange'});
}

export function installMovement({ink,original,provide}){
  const groups=movement(functions(ink('portagents_movement')),original('KIT'));
  for(const [group,methods] of Object.entries(groups))
    for(const [key,fn] of Object.entries(methods))
      provide('KIT.world.'+group+'.'+key,fn,{partial:group==='movement'||key==='compile'});
}

export function installScore({ink,original,provide}){
  const groups=gesture(functions(ink('portagents_score')),original('KIT'));
  for(const [group,methods] of Object.entries(groups))
    for(const [key,fn] of Object.entries(methods))
      provide('KIT.world.'+group+'.'+key,fn,{partial:['compile','prepare'].includes(key)});
}

export function installIntegrator({ink,original,provide}){
  provide('KIT.world.integrators.create',integrator(functions(ink('portagents_integrator')),original('KIT')),{partial:true});
}

export function installObservations({ink,original,provide}){
  const api=observations(functions(ink('portagents_observations')),original('KIT'));
  for(const [group,methods] of Object.entries(api))
    for(const [key,fn] of Object.entries(methods))
      provide('KIT.world.'+group+'.'+key,fn,{partial:!['schedule','sampleId','measurements'].includes(key)});
}

export function installVolumes({ink,load,provide}){
  const api=volumes(ink('portagents_volumes'),{freeze:value=>load('KIT.procedural.data.freeze')(value)});
  for(const [key,fn] of Object.entries(api))
    provide('KIT.procedural.contacts.'+key,fn,{partial:false});
}

export function installMeshContacts({compiledModule,load,provide}){
  const api=meshContacts(compiledModule('portagents_mesh'),value=>load('KIT.procedural.data.freeze')(value));
  for(const [key,fn] of Object.entries(api))
    provide('KIT.procedural.contacts.'+key,fn,{partial:key==='index'});
}

export function installSignals({ink,original,provide,load}){
  const api=signals(functions(ink('portagents_signals')),original('KIT'),load);
  for(const [group,methods] of Object.entries(api))
    for(const [key,fn] of Object.entries(methods))
      provide('KIT.world.'+group+'.'+key,fn,{partial:key!=='pcm'});
}

export function installPhases({ink,load,provide}){
  provide('KIT.world.materialPhases.prepare',phases(functions(ink('portagents_phases')),
    value=>load('KIT.procedural.data.freeze')(value)),{partial:false});
}

export function installMouth({ink,load,provide}){
  const api=mouth(ink('portagents_mouth'),load);
  for(const [key,fn] of Object.entries(api))
    provide('KIT.world.mouthAlignment.'+key,fn,{partial:key==='pronounce'});
}

export function installCels({ink,load,provide}){
  const api=cels(ink('portagents_cels'),load);
  for(const [key,fn] of Object.entries(api))
    provide('KIT.world.mouthCels.'+key,fn,{partial:true});
}

export function installPhonemes({ink,load,provide}){
  provide('KIT.world.inputPhonemes.compile',phonemes(ink('portagents_phonemes'),load),{partial:true});
}

export function installPortals({ink,load,provide}){
  const api=portals(ink('portagents_portals'),load);
  for(const [key,fn] of Object.entries(api))
    provide('KIT.world.portals.'+key,fn,{partial:false});
}

export function installRecords({ink,load,provide}){
  const {port,history,materials}=records(ink('portagents_records'),load);
  for(const key of ['Scalar','Record'])
    provide('KIT.world.graphPorts.operations.sim%2Eworld'+key+'.instantiate',port(key==='Scalar'),{partial:false});
  for(const [group,methods] of Object.entries({history,materials}))
    for(const [key,fn] of Object.entries(methods))
      provide('KIT.world.'+group+'.'+key,fn,{partial:group==='history'||key==='catalog'});
}

export function installModal({ink,provide}){
  for(const [key,fn] of Object.entries(modal(ink('portagents_modal'))))
    provide('KIT.world.modalMesh.'+key,fn,{partial:false});
}

export function installResonance({ink,load,provide}){
  for(const [key,fn] of Object.entries(resonance(ink('portagents_resonance'),load)))
    provide('KIT.world.modalAssets.'+key,fn,{partial:key==='bake'});
}

export function installEventOutputs({ink,load,provide}){
  const api=eventOutputs(ink('portagents_events'),load);
  for(const [group,methods] of Object.entries(api))
    for(const [key,fn] of Object.entries(methods))
      provide('KIT.world.'+group+'.'+key,fn,{partial:false});
}

export function installNavigation({ink,load,provide}){
  const api=navigation(functions(ink('portagents_navigation')),load);
  for(const [group,methods] of Object.entries(api))
    for(const [key,fn] of Object.entries(methods))
      provide('KIT.world.'+group+'.'+key,fn,{partial:key==='create'});
}

export function installKernelSessions({ink,load,original,provide}){
  const api=kernelSessions(functions(ink('portagents_kernels')),load,original);
  for(const [key,fn] of Object.entries(api))
    provide('KIT.world.kernels.'+key,fn,{partial:true});
}

export function installOccupancy({ink,load,provide}){
  provide('KIT.world.occupancy.create',occupancyReader(ink('portagents_occupancy'),load),{partial:true});
}

export function installPresentation({ink,load,provide}){
  const api=presentation(ink('portagents_presentation'),load);
  for(const [key,fn] of Object.entries(api))
    provide('KIT.world.presentationCues.'+key,fn,{partial:true});
}

export function install(studio){
  installPresentation(studio);
  installOccupancy(studio);
  installKernelSessions(studio);
  installNavigation(studio);
  installEventOutputs(studio);
  installResonance(studio);
  installModal(studio);
  installRecords(studio);
  installPortals(studio);
  installPhonemes(studio);
  installCels(studio);
  installMouth(studio);
  installPhases(studio);
  installSignals(studio);
  installMeshContacts(studio);
  installVolumes(studio);
  installObservations(studio);
  installIntegrator(studio);
  installScore(studio);
  installMovement(studio);
  installMotion(studio);
  installStream(studio);
  installSupply(studio);
  installFlow(studio);
  installBonds(studio);
  installLifecycle(studio);
  installModels(studio);
  installChanges(studio);
  installInput(studio);
  installInteraction(studio);
  installProcessor(studio);
  installIncidents(studio);
  installCore(studio);
  installOutput(studio);
}
