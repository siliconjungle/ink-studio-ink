import {installCodec} from './splats-codec.mjs';
import {installFootprints} from './splats-footprints.mjs';
import {splatFields} from './splats-fields.mjs';
import {frames} from './splats-frames.mjs';

export function install(studio){
  const {ink,load,provide}=studio;
  installCodec(studio,ink('splats_codec'));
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
    provide('KIT.splatFields.'+key,(...args)=>fields()[key](...args),{partial:true});
  }
}
