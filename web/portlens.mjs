import {camera} from './portlens-camera.mjs';
import {staging} from './portlens-staging.mjs';
import {reflections,detail,proxy} from './portlens-reflection.mjs';
import {volumes,exposure} from './portlens-optics.mjs';
import {media} from './portlens-media.mjs';

export function installCamera({ink,provide,original}){
  const I=ink('portlens_core'),S=ink('portlens_scalar');
  const lens=camera(I,S);
  for(const [key,fn] of Object.entries(lens))provide('CameraLens.'+key,fn);
  const stage=staging(I,S,lens,original('TargetSelectors'));
  for(const [key,fn] of Object.entries(stage))
    provide('KIT.cameraStaging.'+key,fn,{partial:key==='prepare'||key==='inspect'});
}

export function installOptics({ink,provide,original}){
  const I=ink('portlens_optics');
  function group(prefix,api,partials=[]){
    for(const [key,fn] of Object.entries(api))provide(prefix+'.'+key,fn,{partial:partials.includes(key)});
  }
  const filter=detail(I);
  const {plane,planeDistance,reflectedView,captureView,probe,prepare,view,sampler}=
    reflections(I,original('TargetSelectors'),original('KIT.shadowArt'),original('ColorSpace'),filter);
  const optics=volumes(I,original('VolumeLight'));
  group('SceneOptics',{plane,planeDistance,reflectedView,captureView,...optics},['trace']);
  group('SceneExposure',exposure(I,optics));
  group('ReflectionProbes',{probe,prepare,view,sampler},['probe','prepare','sampler']);
  group('KIT.reflection',{plane,reflectedView,captureView,probe},['probe']);
  group('KIT.reflection.detail',filter);
  group('KIT.reflection.proxy',proxy(I));
}

export function installMedia({ink,provide,original}){
  const api=media(ink('portlens_media'),original('KIT.optical'),original('AreaLights'));
  const partials=['fog','sphere','box','shaft','addLocalLight'];
  for(const [key,fn] of Object.entries(api))provide('SceneOptics.'+key,fn,{partial:partials.includes(key)});
}

export function install(studio){
  installCamera(studio);
  installOptics(studio);
  installMedia(studio);
}
