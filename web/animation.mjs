import {xpbd} from './physics-xpbd.mjs';
import {math} from './geometry.mjs';
import {motionMatching} from './animation-matching.mjs';
import {motion} from './animation-motion.mjs';

import {timing} from './animation-timing.mjs';
import {noodles} from './animation-noodle.mjs';
import {deformation} from './animation-deform.mjs';
import {spine} from './animation-spine.mjs';
import {skeleton} from './animation-rig.mjs';

export function install({ink,provide,load}){
  provide('KIT.spine',spine(ink('animation_spine')));
  const rig=skeleton(ink('animation_rig'),(world,frames)=>load('SplatFootprints.setFrames')(world,frames));
  provide('KIT.rig',rig);
  provide('KIT.rig.fromGroups',rig.fromGroups);
  const geometry=math(ink('geometry_math'));
  const {kf}=geometry;
  const D=ink('animation_deform'),T=ink('animation_timing');
  const anim=timing(T,D);
  for(const [name,fn] of Object.entries(anim))provide('KIT.anim.'+name,fn);
  const deform={...deformation(D,geometry),...noodles(ink('animation_noodle'),T,anim,geometry.V)};
  for(const [name,fn] of Object.entries(deform))provide('KIT.deform.'+name,fn);
  const matching=motionMatching(ink('animation_matching'));
  for(const [name,fn] of Object.entries(matching))provide('KIT.motionMatching.'+name,fn);
  const movement=motion(ink('animation_motion'),{kf,matching,xpbd:xpbd(ink('physics_xpbd'))});
  for(const [name,fn] of Object.entries(movement))provide('KIT.'+name,fn);
}
