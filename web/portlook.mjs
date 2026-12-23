import {adapters} from './portlook-host.mjs';

export function install({ink,provide,load}){
  const {surface,facing,paint,mip,sprite,inputs,scan,artwork,preview,reconstruction}=adapters(ink('portlook_core'),load);
  function register(prefix,methods,partial=[]){
    for(const [name,fn] of Object.entries(methods))
      provide(prefix+'.'+name,fn,{partial:partial.includes(name)});
  }
  register('FacingColors',facing);
  for(const prefix of ['SurfaceLook','KIT.surface']){
    // These also consult PixelLook, ColorCurves, ColorStack or ColorLUT.
    register(prefix,surface,['merge','material','prepareFacing','prepareDirection','prepareLightingRamp','lightRamps']);
    register(prefix+'.facingColors',facing);
    register(prefix+'.shadowBandPaint',paint);
  }
  register('LookInputs',inputs);
  register('KIT.sprite',artwork);
  register('KIT.sprite.celPreview',preview);
  register('KIT.sprite.reconstruction',reconstruction);
  register('KIT.sprite.scanlineBudget',scan);
  register('SpriteSurface',sprite);
  register('SemanticTextureMipmaps',mip);
}
