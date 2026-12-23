import {openPbr} from './portlook-open.mjs';
import {shaders} from './portlook-shaders.mjs';
import {swatches} from './portlook-swatches.mjs';
import {installMaterial} from './portlook-material.mjs';
import {adapters} from './portlook-host.mjs';
import {atlasMethods} from './portlook-atlas.mjs';
import {state} from './portlook-state.mjs';

export function install(studio){
  installCore(studio);
  installState(studio);
  installAtlas(studio);
  installMaterial(studio);
  installSwatches(studio);
  installShaders(studio);
}

export function installAtlas({ink,provide,load,original}){
  const {atlas,placeAtlas,preview,reconstruction}=atlasMethods(ink('portlook_atlas'),load,original);
  const register=(path,fn)=>provide('KIT.sprite.'+path,fn,{partial:path!=='reconstruction.hits'});
  register('atlas',atlas);
  register('placeAtlas',placeAtlas);
  register('celPreview.create',preview.create);
  for(const [key,fn] of Object.entries(reconstruction))register('reconstruction.'+key,fn);
}

export function installState({ink,provide,load,original}){
  const {atlas}=state(ink('portlook_state'),load,original);
  // Private renderer caches, callback dispatch and mesh validation remain host-side.
  for(const [name,fn] of Object.entries(atlas))provide('SpriteSurface.'+name,fn,{partial:name!=='samplingPlan'});
}
export function installCore({ink,provide,load}){
  const {surface,facing,paint,mip,sprite,inputs,scan,artwork,preview,reconstruction,recipes}=adapters(ink('portlook_core'),load,()=>ink('portlook_batch'));
  function register(prefix,methods,partial=[]){
    for(const [name,fn] of Object.entries(methods))
      provide(prefix+'.'+name,fn,{partial:partial.includes(name)});
  }
  register('FacingColors',facing);
  for(const prefix of ['SurfaceLook','KIT.surface']){
    // Dynamic effects, detail kits, policy and repaint are still host services.
    register(prefix,surface,['prepare','shade']);
    register(prefix+'.facingColors',facing);
    register(prefix+'.shadowBandPaint',paint);
  }
  register('KIT.surface',recipes);
  register('LookInputs',inputs);
  register('KIT.sprite',artwork);
  register('KIT.sprite.celPreview',preview);
  register('KIT.sprite.reconstruction',reconstruction);
  register('KIT.sprite.scanlineBudget',scan);
  register('SpriteSurface',sprite);
  register('SemanticTextureMipmaps',mip);
}

export function installSwatches({ink,load,provide}){
  const {lightingRamps,...api}=swatches({...ink('portlook_patterns'),...ink('portlook_swatches')},load);
  for(const [key,fn] of Object.entries(api))provide('KIT.procedural.materials.'+key,fn,{partial:key!=='raster'});
  for(const key of ['suggest','approve'])
    provide('KIT.procedural.materials.lightingRamps.'+key,lightingRamps[key],{partial:true});
}

export function installShaders({ink,load,provide}){
  for(const [key,fn] of Object.entries(shaders(ink('portlook_shaders'),load)))
    provide('KIT.pbr.'+key,fn,{partial:true});
  for(const [key,fn] of Object.entries(openPbr(ink('portlook_material'),load)))
    provide('KIT.procedural.openPbr.'+key,fn,{partial:true});
}
