import {camera} from './portlens-camera.mjs';
import {staging} from './portlens-staging.mjs';
import {reflections,detail,proxy} from './portlens-reflection.mjs';
import {volumes,exposure} from './portlens-optics.mjs';
import {cookies} from './portlens-cookies.mjs';
import {overlay} from './portlens-overlay.mjs';
import {areas,emitters} from './portlens-area.mjs';
import {fields,materials} from './portlens-fields.mjs';
import {lightingAPI} from './portlens-lighting.mjs';
import {caustics} from './portlens-caustic.mjs';
import {integration} from './portlens-integrate.mjs';
import {media} from './portlens-media.mjs';

export function installCamera({ink,provide,original}){
  const I=ink('portlens_core'),S=ink('portlens_scalar');
  const lens=camera(I,S);
  for(const [key,fn] of Object.entries(lens))provide('CameraLens.'+key,fn);
  const stage=staging(I,S,lens,original('TargetSelectors'));
  for(const [key,fn] of Object.entries(stage))
    provide('KIT.cameraStaging.'+key,fn,{partial:key==='prepare'||key==='inspect'});
}

export function installOptics({ink,provide,original},volumeLight){
  const I=ink('portlens_optics');
  function group(prefix,api,partials=[]){
    for(const [key,fn] of Object.entries(api))provide(prefix+'.'+key,fn,{partial:partials.includes(key)});
  }
  const filter=detail(I);
  const {plane,planeDistance,reflectedView,captureView,probe,prepare,view,sampler}=
    reflections(I,original('TargetSelectors'),original('KIT.shadowArt'),original('ColorSpace'),filter);
  const optics=volumes(I,volumeLight??original('VolumeLight'));
  group('SceneOptics',{plane,planeDistance,reflectedView,captureView,...optics},['trace']);
  group('SceneExposure',exposure(I,optics));
  group('ReflectionProbes',{probe,prepare,view,sampler},['probe','prepare','sampler']);
  group('KIT.reflection',{plane,reflectedView,captureView,probe},['probe']);
  group('KIT.reflection.detail',filter);
  group('KIT.reflection.proxy',proxy(I));
}

export function installMedia({ink,provide,original},areaAPI){
  const api=media(ink('portlens_media'),original('KIT.optical'),areaAPI??original('AreaLights'));
  const partials=['fog','sphere','box','shaft','addLocalLight'];
  for(const [key,fn] of Object.entries(api))provide('SceneOptics.'+key,fn,{partial:partials.includes(key)});
}

export function installCookies({ink,provide,original,load}){
  const P=ink('portlens_project');
  const api=cookies(ink('portlens_cookies'),P,original('LightCookies'));
  for(const [name,fn] of Object.entries(api)){
    const partial=name==='invalidate';
    for(const prefix of ['LightCookies.','KIT.lightEmitters.cookies.'])provide(prefix+name,fn,{partial});
  }
  provide('KIT.lightEmitters.cookie',api.pattern);
  provide('KIT.cameraStaging.overlay',overlay(P,original('KIT.frameComposite'),
    (...args)=>load('KIT.cameraStaging.guideCommands')(...args)),{partial:true});
  return api;
}

export function installArea({ink,provide,original},cookieAPI){
  const I=ink('portlens_area');
  const api=areas(I,ink('portlens_project'),cookieAPI,original('ColorSpace'));
  for(const [key,fn] of Object.entries(api))
    provide('AreaLights.'+key,fn,{partial:key!=='transmission'});
  for(const [key,fn] of Object.entries(emitters(I,api)))
    provide('KIT.lightEmitters.'+key,fn,{partial:key!=='follow'});
  return api;
}

export function installFields({ink,provide,original},cookieAPI,areaAPI){
  const I=ink('portlens_fields'),shared={};
  const base=media(ink('portlens_media'),original('KIT.optical'),areaAPI,shared);
  const {api,volumeColor}=fields(I,base,shared.common,original);
  const lighting=lightingAPI(I,cookieAPI,original);
  const register=(prefix,group)=>{
    for(const [name,fn] of Object.entries(group))provide(prefix+'.'+name,fn,{partial:true});
  };
  register('KIT.reflection',materials(I,original));
  register('SceneOptics',{...api,lighting:(settings,palette,options)=>lighting(settings,volumeColor,palette,options)});
  register('VolumeLight',{lighting,addLocal:base.addLocalLight,history:base.volumeHistory,occluder:base.occluder});
  provide('VolumeLight.spotWeight',shared.spotWeight);
  return base.addLocalLight;
}
export function installCaustics({ink,provide}){
  const geometric=caustics(ink('portlens_caustic'));
  for(const path of ['LightCookies.geometric','KIT.lightEmitters.cookies.geometric','KIT.lightEmitters.caustic'])
    provide(path,geometric,{partial:true});
}

export function installIntegration({ink,provide},addLocal){
  const integrate=integration(ink('portlens_integrate'),addLocal);
  provide('VolumeLight.integrate',integrate,{partial:true});
  return {integrate};
}
export function install(studio){
  installCaustics(studio);
  const cookieAPI=installCookies(studio);
  const areaAPI=installArea(studio,cookieAPI);
  const addLocal=installFields(studio,cookieAPI,areaAPI);
  const volumeLight=installIntegration(studio,addLocal);
  installCamera(studio);
  installOptics(studio,volumeLight);
  installMedia(studio,areaAPI);
}
