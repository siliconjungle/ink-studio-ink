import {installCodec} from './splats-codec.mjs';
import {installFootprints} from './splats-footprints.mjs';
import {splatFields} from './splats-fields.mjs';
import {frames} from './splats-frames.mjs';
import {installProvenance} from './splats-provenance.mjs';
import {installCurve} from './splats-curve.mjs';
import {installDrivers} from './splats-drivers.mjs';
import {strokes} from './splats-strokes.mjs';
import {installAuthor} from './splats-author.mjs';
import {bakedRibbon} from './splats-ribbon.mjs';
import {installEffects} from './splats-effects.mjs';
import {installLod} from './splats-lod.mjs';
import {installDeposition} from './splats-deposition.mjs';
import {installPreview} from './splats-preview.mjs';

export function install(studio){
  const {ink,load,provide}=studio;
  installCodec(studio,ink('splats_codec'));
  installProvenance(studio,ink('splats_provenance'));
  installCurve(studio);
  installDrivers(studio);
  installAuthor(studio);
  installEffects(studio);
  installLod(studio);
  installDeposition(studio);
  installPreview(studio);
  provide('KIT.curveSplats.bakedRibbon',bakedRibbon(ink('splats_ribbon'),load),{partial:true});
  let stroke;
  for(const name of ['surfacePath','carve']){
    provide('KIT.curveSplats.'+name,(...args)=>{
      stroke??=strokes(ink('splats_drivers'),load('KIT.procedural.surface'));
      return stroke[name](...args);
    });
  }
  installFootprints(studio,ink('splats_footprints'));
  const packed=frames(ink('splats_frames'),studio.original('SurfaceLook'));
  for(const [key,fn] of Object.entries(packed))provide('KIT.splatFrames.'+key,fn);
  // Resolve the bound vector and route services after the bridge is assembled.
  let api;
  function fields(){return api??=splatFields(load('KIT'),ink('splats_fields'));}
  provide('KIT.splatEffects.births',function* (clock,time){
    yield* fields().births(clock,time);
  });
  for(const key of ['compile','settings']){
    provide('KIT.splatFields.'+key,(...args)=>fields()[key](...args));
  }
}
