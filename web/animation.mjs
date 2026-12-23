import {xpbd} from './physics-xpbd.mjs';
import {math} from './geometry.mjs';
import {motionMatching} from './animation-matching.mjs';
import {motion} from './animation-motion.mjs';
import {character} from './animation-character.mjs';
import {animationEvents} from './animation-events.mjs';
import {animationMachine} from './animation-machine.mjs';
import {motionLayers} from './animation-layers.mjs';
import {cameraImpulses} from './animation-camera.mjs';
import {actions} from './animation-acts.mjs';
import {reactionPlayers} from './animation-reactions.mjs';
import {installLandmarks} from './animation-landmarks.mjs';
import {contactSurfaces} from './animation-contact-surfaces.mjs';
import {authoredContacts,inspectPoses} from './animation-contacts.mjs';
import {bones} from './animation-bones.mjs';
import {puppets} from './animation-puppet.mjs';
import {correctives} from './animation-correctives.mjs';
import {viewPoses} from './animation-view-poses.mjs';
import {timecode} from './animation-timecode.mjs';
import {timeDomains} from './animation-domains.mjs';
import {blocking} from './animation-blocking.mjs';
import {motionReview} from './animation-review.mjs';
import {sequences} from './animation-sequence.mjs';
import {routes} from './animation-route.mjs';
import {stateGraph} from './animation-states.mjs';
import {frameSystems} from './animation-frames.mjs';
import {motionFx} from './animation-fx.mjs';
import {timeline} from './animation-timeline.mjs';
import {retarget} from './animation-retarget.mjs';
import {bindKernel} from './animation-parameters.mjs';
import {signatures} from './animation-signatures.mjs';

import {surfaces} from './animation-surface.mjs';
import {poses,clips} from './animation-pose.mjs';
import {presentation} from './animation-presentation.mjs';
import {timing} from './animation-timing.mjs';
import {noodles} from './animation-noodle.mjs';
import {deformation} from './animation-deform.mjs';
import {spine} from './animation-spine.mjs';
import {skeleton} from './animation-rig.mjs';

export function install({ink,provide,load,original}){
  const take=timecode(ink('animation_timecode'),original);
  for(const [name,fn] of Object.entries(take))provide('KIT.procedural.takeTime.'+name,fn);
  const domains=timeDomains(ink('animation_domains'),ink('animation_raised'),take,load);
  for(const [name,fn] of Object.entries(domains))provide('KIT.timeDomains.'+name,fn);
  provide('KIT.spine',spine(ink('animation_spine')));
  const setFrames=(world,frames)=>load('SplatFootprints.setFrames')(world,frames);
  const R=ink('animation_rig'),rig=skeleton(R,setFrames);
  provide('KIT.rig',rig);
  provide('KIT.rig.fromGroups',rig.fromGroups);
  const geometry=math(ink('geometry_math'));
  const {kf}=geometry;
  const D=ink('animation_deform'),T=ink('animation_timing');
  const anim=timing(T,D);
  const P=ink('animation_pose');
  Object.assign(anim,presentation(ink('animation_presentation'),load),poses(P,T,anim,load),
    character(ink('animation_character')));
  anim.clip=clips(P,T,anim,load);
  const E=ink('animation_events');
  provide('KIT.anim.route',routes(ink('animation_route'),E));
  provide('KIT.anim.stateGraph.create',stateGraph(ink('animation_states'),E,load));
  provide('KIT.anim.timeline.create',timeline(ink('animation_timeline'),E,anim,load));
  provide('KIT.anim.retarget.create',retarget(ink('animation_retarget'),E,anim,load));
  const events=animationEvents(E,load);
  for(const [name,fn] of Object.entries(events))
    provide('KIT.anim.animationEvents.'+name,fn);
  const graph=animationMachine(ink('animation_machine'),E,anim,events,load);
  provide('KIT.anim.machine',graph.machine);
  provide('KIT.anim.animationGraph.create',graph.create);
  const overrides=motionLayers(ink('animation_layers'),E,anim,load);
  provide('KIT.anim.motionLayers.mix',overrides.mix);
  provide('KIT.anim.motionLayers.create',overrides.create);
  const camera=cameraImpulses(ink('animation_camera'),E);
  for(const path of ['KIT.cameraImpulses','CameraImpulses'])
    for(const [name,fn] of Object.entries(camera))provide(path+'.'+name,fn);
  const bindings={P:load('KIT.acts.PERFORMANCE'),get F(){return load('KIT.acts.FEEL');}},raised=ink('animation_raised');
  const story=blocking(ink('animation_blocking'),raised,anim,load);
  provide('KIT.anim.poseShelf.create',story.shelf);
  provide('KIT.anim.poseBlocking.create',story.create);
  provide('KIT.anim.poseBlocking.heldClip',story.heldClip);
  provide('KIT.anim.motionReview.create',motionReview(ink('animation_review'),anim));
  provide('KIT.anim.sequence.create',sequences(ink('animation_sequence'),E,anim,story,load));
  for(const [path,signature] of Object.entries(signatures))
    provide('KIT.'+path,bindKernel(raised,signature,bindings));
  for(const [name,fn] of Object.entries(actions(ink('animation_acts'),anim,load)))
    provide('KIT.acts.'+name,fn);
  for(const [name,fn] of Object.entries(reactionPlayers(ink('animation_reactions'),load)))
    provide('KIT.acts.'+name,fn);
  for(const [name,fn] of Object.entries(anim))
    provide('KIT.anim.'+name,fn);
  const deform={...deformation(D,geometry),...noodles(ink('animation_noodle'),T,anim,geometry.V)};
  Object.assign(deform,surfaces(ink('animation_surface'),R,T,D,deform,setFrames));
  deform.inspectPoses=inspectPoses;
  const {pool,frameSplats}=frameSystems(ink('animation_frames'),deform);
  provide('KIT.pool',pool);
  provide('KIT.frameSplats',frameSplats);
  provide('KIT.frameSplats.capture',frameSplats.capture);
  provide('KIT.anim.motionFx.create',motionFx(ink('animation_fx'),E,geometry.V,deform,frameSplats,load));
  for(const [name,fn] of Object.entries(deform))provide('KIT.deform.'+name,fn);
  installLandmarks({ink,provide,load},deform);
  const contact=contactSurfaces(ink('animation_contact_surfaces'),deform,load);
  for(const [name,fn] of Object.entries(contact))provide('KIT.anim.contactSurfaces.'+name,fn);
  provide('KIT.anim.contacts.project',contact.project);
  provide('KIT.anim.contacts.create',authoredContacts(ink('animation_contacts'),raised,contact,deform,geometry,load));
  const skinning=bones(ink('animation_bones'),deform,load);
  for(const [name,fn] of Object.entries(skinning))provide('KIT.bones.'+name,fn);
  const corrective=correctives(ink('animation_correctives'),skinning,load);
  provide('KIT.poseCorrectives.bind',corrective.bind);
  provide('KIT.poseCorrectives.forWorld',corrective.forWorld);
  for(const [name,fn] of Object.entries(corrective.kernel))provide('KIT.poseCorrectives.kernel.'+name,fn);
  const views=viewPoses(ink('animation_view_poses'),skinning);
  for(const [name,fn] of Object.entries(views))provide('KIT.viewPoses.'+name,fn);
  provide('KIT.puppet',puppets(ink('animation_puppet'),deform,skinning,geometry,load));
  const matching=motionMatching(ink('animation_matching'));
  for(const [name,fn] of Object.entries(matching))provide('KIT.motionMatching.'+name,fn);
  const movement=motion(ink('animation_motion'),{kf,matching,xpbd:xpbd(ink('physics_xpbd'))});
  for(const [name,fn] of Object.entries(movement))provide('KIT.'+name,fn);
}
