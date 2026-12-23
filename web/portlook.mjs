import {adapters} from './portlook-host.mjs';
import {atlasMethods} from './portlook-atlas.mjs';
import {state} from './portlook-state.mjs';

export function install(studio){
  installCore(studio);
  installState(studio);
  installAtlas(studio);
}

export function installAtlas({ink,provide,load,original}){
  const {atlas,placeAtlas,preview,reconstruction}=atlasMethods(ink('portlook_atlas'),load,original);
  const register=(path,fn)=>provide('KIT.sprite.'+path,fn,{partial:true});
  register('atlas',atlas);
  register('placeAtlas',placeAtlas);
  register('celPreview.create',preview.create);
  for(const [key,fn] of Object.entries(reconstruction))register('reconstruction.'+key,fn);
}

export function installState({ink,provide,load,original}){
  const {atlas}=state(ink('portlook_state'),load,original);
  // Private renderer caches, callback dispatch and mesh validation remain host-side.
  for(const [name,fn] of Object.entries(atlas))provide('SpriteSurface.'+name,fn,{partial:true});
}
export function installCore({ink,provide,load}){
  const {surface,facing,paint,mip,sprite,inputs,scan,artwork,preview,reconstruction,recipes}=adapters(ink('portlook_core'),load);
  function register(prefix,methods,partial=[]){
    for(const [name,fn] of Object.entries(methods))
      provide(prefix+'.'+name,fn,{partial:partial.includes(name)});
  }
  // Mark shared algorithms partial where the generated host still schedules
  // transforms, deduplicates profiles or walks mutable scene graphs.
  const mixedFacing=['table','pose'];
  register('FacingColors',facing,mixedFacing);
  for(const prefix of ['SurfaceLook','KIT.surface']){
    // Dynamic effects, detail kits, policy and repaint are still host services.
    register(prefix,surface,['prepare','shade','withLightRamps','merge','material','lightRamps']);
    register(prefix+'.facingColors',facing,mixedFacing);
    register(prefix+'.shadowBandPaint',paint,['prepare','normals.prepare']);
  }
  register('KIT.surface',recipes,['preset']);
  register('LookInputs',inputs,['resolve','substitute','session']);
  register('KIT.sprite',artwork,['art','set','gen.tuft','gen.bump','gen.strand','gen.spike','gen.flower']);
  register('KIT.sprite.celPreview',preview,['fromFrames','onion']);
  register('KIT.sprite.reconstruction',reconstruction,['tile']);
  register('KIT.sprite.scanlineBudget',scan);
  register('SpriteSurface',sprite);
  register('SemanticTextureMipmaps',mip,['build','sample','shade']);
}
