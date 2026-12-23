import {surface} from './portlens-surface.mjs';
import {textures} from './portlens-textures.mjs';
import {pipeline} from './portlens-pipeline.mjs';
import {director} from './portlens-director.mjs';
import {shotLighting} from './portlens-shot.mjs';
import {quality,shadows} from './portlens-quality.mjs';
import {temporal} from './portlens-history.mjs';
import {pigments} from './portlens-paint.mjs';
import {anchorGeometry} from './portlens-anchors.mjs';
import {contours} from './portlens-contour.mjs';
import {rasterGraph} from './portlens-raster.mjs';
import {renderer} from './portlens-path.mjs';
import {lightingRoom} from './portlens-room.mjs';
import {headless} from './portlens-headless.mjs';
import {captures,directAtlas} from './portlens-capture.mjs';
import {transport} from './portlens-transport.mjs';
import {graphUtilities} from './portlens-graph.mjs';
import {effects} from './portlens-effects.mjs';
import {lightFields} from './portlens-fieldsolve.mjs';
import {inspection} from './portlens-inspect.mjs';
import {gait} from './portlens-gait.mjs';
import {scan} from './portlens-scan.mjs';
import {stages,contract} from './portlens-stages.mjs';
import {rig,graph,outputs,controller,bindRig} from './portlens-frames.mjs';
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
import {bounce,rules} from './portlens-bounce.mjs';
import {emission} from './portlens-emission.mjs';
import {rendering} from './portlens-render.mjs';
import {media} from './portlens-media.mjs';

export function installCamera({ink,provide,original}){
  const I=ink('portlens_core'),S=ink('portlens_scalar');
  const lens=camera(I,S);
  for(const [key,fn] of Object.entries(lens))provide('CameraLens.'+key,fn);
  const stage=staging(I,S,lens,ink('portlens_targets'));
  for(const [key,fn] of Object.entries(stage))
    provide('KIT.cameraStaging.'+key,fn,{partial:false});
}

export function installOptics({ink,provide,original},volumeLight){
  const I=ink('portlens_optics');
  function group(prefix,api,partials=[]){
    for(const [key,fn] of Object.entries(api))provide(prefix+'.'+key,fn,{partial:partials.includes(key)});
  }
  const filter=detail(I);
  const {plane,planeDistance,reflectedView,captureView,probe,prepare,view,sampler}=
    reflections(I,filter,ink('portlens_sampler'));
  const optics=volumes(I,volumeLight??original('VolumeLight'));
  group('SceneOptics',{plane,planeDistance,reflectedView,captureView,...optics},['trace']);
  group('SceneExposure',exposure(I,optics));
  group('ReflectionProbes',{probe,prepare,view,sampler});
  group('KIT.reflection',{plane,reflectedView,captureView,probe});
  group('KIT.reflection.detail',filter);
  group('KIT.reflection.proxy',proxy(I));
}

export function installMedia({ink,provide,original},areaAPI){
  const api=media(ink('portlens_media'),original('KIT.optical'),areaAPI??original('AreaLights'));
  const partials=['fog','sphere','box','shaft'];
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
  const api=areas(I,cookieAPI);
  for(const [key,fn] of Object.entries(api))
    provide('AreaLights.'+key,fn,{partial:false});
  for(const [key,fn] of Object.entries(emitters(I,api)))
    provide('KIT.lightEmitters.'+key,fn,{partial:false});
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
  register('VolumeLight',{lighting});
  provide('VolumeLight.addLocal',base.addLocalLight);
  provide('VolumeLight.history',base.volumeHistory);
  provide('VolumeLight.occluder',base.occluder);
  provide('VolumeLight.spotWeight',shared.spotWeight);
  return base.addLocalLight;
}
export function installCaustics({ink,provide}){
  const geometric=caustics(ink('portlens_caustic'));
  for(const path of ['LightCookies.geometric','KIT.lightEmitters.cookies.geometric','KIT.lightEmitters.caustic'])
    provide(path,geometric,{partial:false});
}

export function installIntegration({ink,provide},addLocal){
  const integrate=integration(ink('portlens_integrate'),addLocal);
  provide('VolumeLight.integrate',integrate,{partial:true});
  return {integrate};
}
export function installBounce({ink,provide}){
  const I=ink('portlens_bounce');
  for(const [name,fn] of Object.entries(bounce(I)))provide('BounceProbes.'+name,fn);
  for(const [name,fn] of Object.entries(rules(I)))provide('ContributionRules.'+name,fn);
}
export function installEmission({ink,original,provide},areaAPI){
  const api=emission(ink('portlens_emission'),ink('portlens_targets'),areaAPI);
  for(const [name,fn] of Object.entries(api))
    provide('EmissiveFinishes.'+name,fn,{partial:name==='applyGlow'});
}
export function installRendering({ink,provide}){
  for(const [group,api] of Object.entries(rendering(ink('portlens_render'))))
    for(const [key,fn] of Object.entries(api))provide('KIT.rendering.'+group+'.'+key,fn);
}
export function installFrames({ink,original,provide,load=original}){
  const I=ink('portlens_frames'),K=ink('portlens_motion');
  const lens=camera(ink('portlens_core'),ink('portlens_scalar'));
  const api=rig(I,K,lens);
  for(const [key,fn] of Object.entries(api))provide('KIT.cameraRig.'+key,fn);
  const stage=staging(ink('portlens_core'),ink('portlens_scalar'),lens,ink('portlens_targets'));
  const controls=controller(I,load,lens,stage,api.blend);
  provide('KIT.cameraControl',controls.control,{partial:true});
  provide('KIT.cameraRig.bind',bindRig(I,load),{partial:true});
  for(const [key,fn] of Object.entries(controls))
    provide('KIT.cameraRig.'+key,fn,{partial:true});
  for(const [key,fn] of Object.entries(graph(I,K)))provide('KIT.renderGraph.'+key,fn,{partial:key==='replay'});
  for(const [key,fn] of Object.entries(outputs(I,original('KIT.renderOutputs.is'))))
    provide('KIT.renderOutputs.'+key,fn,{partial:true});
}
export function installStages({ink,original,provide,load=original}){
  const I=ink('portlens_stages'),api=stages(I,load);
  const core=ink('portlens_core'),scalar=ink('portlens_scalar'),lens=camera(core,scalar);
  const stage=staging(core,scalar,lens,ink('portlens_targets'));
  for(const [key,fn] of Object.entries(api))
    provide('RenderStages.'+key,fn,{partial:['prepare','plan','optics','finish'].includes(key)});
  for(const [key,fn] of Object.entries(contract(I,load,api,lens,stage)))
    provide('KIT.renderContract.'+key,fn,{partial:!['options','clock','compatibility','requirePortable','hasStages','materialData'].includes(key)});
}
export function installScan({ink,provide}){
  for(const [key,fn] of Object.entries(scan(ink('portlens_scan'),ink('portlens_targets'))))
    provide('KIT.renderGraph.'+key,fn,{partial:key==='selection'});
}
export function installGait({ink,provide}){
  const api=gait(ink('portlens_gait'),ink('portlens_performance'));
  for(const [key,fn] of Object.entries(api))provide('KIT.performanceMotion.'+key,fn);
}
export function installInspection({ink,provide,load}){
  const api=inspection(ink('portlens_inspect'),ink('portlens_composite'),ink('portlens_targets'),load);
  for(const [key,fn] of Object.entries(api))
    provide('KIT.inspection.'+key,fn,{partial:['plan','anchor','compose'].includes(key)});
}
export function installLightFields({ink,provide}){
  const api=lightFields(ink('portlens_fieldsolve'),ink('portlens_bake'));
  for(const [key,fn] of Object.entries(api))provide('KIT.rendering.lightField.'+key,fn);
}
export function installEffects({ink,load,provide}){
  provide('KIT.renderGraph.effects.render',effects(ink('portlens_effects'),ink('portlens_effectmath'),load),{partial:true});
}
export function installGraphUtilities({ink,load,provide}){
  for(const [key,fn] of Object.entries(graphUtilities(ink('portlens_graph'),load)))
    provide('KIT.renderGraph.'+key,fn);
}
export function installTransport({ink,load,provide}){
  for(const [key,fn] of Object.entries(transport(ink('portlens_transport'),load)))
    provide('studio.'+key,fn,{partial:true});
}
export function installCaptures({ink,load,provide}){
  for(const [key,fn] of Object.entries(captures(ink('portlens_capture'),load)))
    provide('studio.'+key,fn,{partial:true});
}
export function installHeadless({ink,load,provide}){
  for(const [key,fn] of Object.entries(headless(ink('portlens_headless'),ink('portlens_capture'),load)))
    provide('studio.'+key,fn,{partial:true});
}
export function installRoom({ink,load,provide}){
  provide('studio.createLightingRoom',lightingRoom(ink('portlens_room'),load),{partial:true});
}
export function installRenderer({ink,load,original,provide}){
  const api=renderer(ink('portlens_path'),ink('portlens_headless'),load,original('studio.render'));
  for(const [key,fn] of Object.entries(api)) provide('studio.'+key,fn,{partial:true});
}
export function installAtlas({ink,load,provide}){
  const api=directAtlas(ink('portlens_atlas'),ink('portlens_signals'),ink('portlens_capture'),load);
  for(const [key,fn] of Object.entries(api))
    provide('KIT.cameraAtlas.'+key,fn,{partial:key==='create'||key==='raster'});
}
export function installRaster({ink,provide,load}){
  for(const [key,fn] of Object.entries(rasterGraph(ink('portlens_raster'),load)))
    provide('KIT.renderGraph.'+key,fn,{partial:key==='scheduleTable'||key==='windowFrame'});
}
export function installPacing({ink,provide}){
  const I=ink('portlens_pacing');
  provide('KIT.rendering.framePacing.create',function create(levels=[1296000,991440,756000,576000]){
    const pixels=Array.from(levels);
    if(!pixels.length||pixels.some((n,i)=>!Number.isSafeInteger(n)||n<1||i>0&&n>=pixels[i-1]))
      throw new RangeError('Pixel budgets must be positive integers, highest first');
    let state=I.initial();
    return {
      sample(now,playing){state=I.sample(state,Number(now),!!playing,pixels.length);},
      get pixels(){return pixels[state.quality.level];}
    };
  });
  provide('KIT.rendering.spatialGrade.mask',name=>{
    const {kind,field,space,interpolation}=I.mask();
    return {type:kind,field,path:[name],space,interpolation};
  });
}
export function installContours({ink,load,provide}){
  const api=contours(ink('portlens_contour'),ink('portlens_signals'),load);
  for(const [key,fn] of Object.entries(api))
    provide('KIT.contour.'+key,fn,{partial:!['levels','bands'].includes(key)});
}
export function installAnchorGeometry({ink,load,provide}){
  for(const [key,fn] of Object.entries(anchorGeometry(ink('portlens_anchors'),load)))
    provide('KIT.materialisation.'+key,fn,{partial:true});
}
export function installPigments({ink,load,provide}){
  for(const [key,fn] of Object.entries(pigments(ink('portlens_paint'),load)))
    provide('KIT.paint.'+key,fn,{partial:true});
}
export function installHistory({ink,load,provide}){
  for(const [key,fn] of Object.entries(temporal(ink('portlens_history'),load)))
    provide('KIT.renderGraph.'+key,fn,{partial:true});
}
export function installQuality({ink,load,provide}){
  const I=ink('portlens_quality');
  for(const [key,fn] of Object.entries(quality(I,load)))
    provide('KIT.passQuality.'+key,fn,{partial:key==='prepare'||key==='planRows'});
  for(const [key,fn] of Object.entries(shadows(I,load)))
    provide('KIT.shadowArt.'+key,fn,{partial:key==='allows'||key==='bind'});
}
export function installShot({ink,load,provide}){
  const api=shotLighting(ink('portlens_shot'),ink('portlens_lightmath'),load);
  for(const [key,fn] of Object.entries(api))
    provide('KIT.shotLighting.'+key,fn,{partial:key!=='shade'&&key!=='needsCasters'});
}
export function installDirector({ink,load,provide}){
  provide('KIT.cameraRig.compile',director(ink('portlens_director'),ink('portlens_frames'),load),{partial:true});
}
export function installPipeline({ink,load,provide,original}){
  const api=pipeline(ink('portlens_pipeline'),load,original('KIT.renderGraph.prepare'));
  for(const [key,fn] of Object.entries(api))provide('KIT.renderGraph.'+key,fn,{partial:true});
}
export function installTextures({ink,provide,load}){
  const {upload,grid,lightMap,edgeAntialias}=textures(ink('portlens_textures'),load);
  provide('KIT.rendering.edgeAntialias.create',edgeAntialias,{partial:true});
  provide('KIT.rendering.splats.upload',upload);
  provide('KIT.rendering.contactGrid.create',grid);
  provide('KIT.rendering.lightMap.create',lightMap,{partial:true});
}
export function installSurface({ink,load,provide}){
  provide('KIT.materialisation.anchors.splats',surface(ink('portlens_surface'),load),{partial:true});
}
export function install(studio){
  installSurface(studio);
  installTextures(studio);
  installPipeline(studio);
  installDirector(studio);
  installShot(studio);
  installQuality(studio);
  installHistory(studio);
  installPigments(studio);
  installAnchorGeometry(studio);
  installContours(studio);
  installPacing(studio);
  installRaster(studio);
  installAtlas(studio);
  installRenderer(studio);
  installRoom(studio);
  installHeadless(studio);
  installCaptures(studio);
  installTransport(studio);
  installGraphUtilities(studio);
  installEffects(studio);
  installLightFields(studio);
  installInspection(studio);
  installGait(studio);
  installScan(studio);
  installStages(studio);
  installFrames(studio);
  installRendering(studio);
  installBounce(studio);
  installCaustics(studio);
  const cookieAPI=installCookies(studio);
  const areaAPI=installArea(studio,cookieAPI);
  installEmission(studio,areaAPI);
  const addLocal=installFields(studio,cookieAPI,areaAPI);
  const volumeLight=installIntegration(studio,addLocal);
  installCamera(studio);
  installOptics(studio,volumeLight);
  installMedia(studio,areaAPI);
}
