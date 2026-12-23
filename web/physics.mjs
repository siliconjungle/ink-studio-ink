import {review} from './physics-review.mjs';
import {biomeWorld,biomeRecipes,dice} from './physics-world.mjs';
import {stageAttachments} from './physics-stage.mjs';
import {environment} from './physics-environment.mjs';
import {noise,basins,biomes} from './physics-terrain.mjs';
import {particleImpacts,fields,particles} from './physics-particles.mjs';
import {matter} from './physics-matter.mjs';
import {xpbd} from './physics-xpbd.mjs';
import {gravity,colliders,mechanics,fabricContact,contactMotion} from './physics-contacts.mjs';
import {math} from './geometry.mjs';

export function contactSystems(I,kit){
  const collision=colliders(I,kit);
  const fabric=fabricContact(I,kit,collision);
  return {gravity:gravity(I,kit),colliders:collision,mechanics:mechanics(I,kit,collision),
    fabricContact:fabric,contactMotion:contactMotion(I,kit,collision,fabric)};
}

export function install({ink,provide,load}){
  function register(path,group){
    for(const [name,fn] of Object.entries(group))provide(path+'.'+name,fn);
  }
  register('KIT',matter(ink('physics_matter'),()=>load('KIT.rnd')()));
  const solver=xpbd(ink('physics_xpbd'));
  const numeric=math(ink('geometry_math'));
  // Retain deferred constants such as TAU when adding host services. A
  // spread here initializes the math runtime just to enumerate its getters.
  const context=services=>Object.create(numeric,Object.getOwnPropertyDescriptors(services));
  const kit=context({get world(){return load('KIT.world');},get procedural(){return load('KIT.procedural');}});
  const stage=context({xpbd:solver,get grow(){return load('KIT.grow');},get curveSplats(){return load('KIT.curveSplats');}});
  const {cloth,hair,...attachments}=stageAttachments(ink('physics_xpbd'),ink('physics_matter'),stage,
    (...args)=>load('ArtDirection.time')(...args));
  register('KIT.xpbd',{...solver,...attachments});
  register('KIT',{cloth,hair});
  register('KIT.cloth.review',review(ink('physics_xpbd'),numeric));
  const fluid=ink('physics_particles');
  const impacts=particleImpacts(fluid,kit,value=>load('ColorCurves.color')(value));
  const air=fields(fluid,kit,()=>load('KIT.noise3'));
  provide('KIT.noise3',air.noise3);
  register('KIT.flow',air.flow);
  register('KIT.particleImpacts',impacts);
  provide('KIT.particles',particles(fluid,context({particleImpacts:impacts,
    get procedural(){return load('KIT.procedural');},rnd:()=>load('KIT.rnd')()})));
  const world=ink('physics_world');
  provide('KIT.grow.dice',seed=>dice(world,seed));
  // Build after all installers have run. Otherwise the factory would retain
  // old procedural, geometry, or rendering services across future calls.
  let compiler,recipes;
  function biome(){
    return compiler??=biomeWorld(world,load('KIT'),load('makeBuilder'),load('SplatProvenance'));
  }
  provide('KIT.procedural.biomeWorld.create',opts=>biome().create(opts));
  provide('KIT.procedural.biomeWorld.pointLighting',opts=>biome().pointLighting(opts));
  provide('KIT.procedural.biomeRecipes.create',opts=>(recipes??=biomeRecipes(world,load('KIT'))).create(opts));
  const terrain=ink('physics_terrain');
  register('KIT.procedural.fields',noise(terrain));
  register('KIT.procedural.basins',basins(terrain,kit));
  register('KIT.procedural.biomes',biomes(terrain,kit));
  const {coating,...environmentFields}=environment(ink('physics_environment'),kit);
  register('KIT.procedural.environmentFields',environmentFields);
  register('KIT.procedural.environmentFields.coating',coating);
  const contact=contactSystems(ink('physics_contacts'),kit);
  for(const [name,group] of Object.entries(contact))register('KIT.world.'+name,group);
}
