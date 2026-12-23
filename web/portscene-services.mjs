import {hierarchy} from './portscene-live.mjs';
import {sections} from './portscene-sections.mjs';
import {sparse} from './portscene-sparse.mjs';
import {surface} from './portscene-surface.mjs';

// Lazy construction sees the bound service graph and gives each Studio
// instance its own document indexes, compiled brushes and live bindings.
export function installServices({ink,provide,load}){
  function group(prefix,factory,methods,complete=[]){
    let api;
    for(const name of methods){
      provide(prefix+'.'+name,(...args)=>{
        api??=factory(ink('portscene_services'),load);
        return api[name](...args);
      },{partial:!complete.includes(name)});
    }
  }
  group('KIT.sceneGraph',hierarchy,
    ['transform','compose','inverse','point','reference','create','attach','fromRig','fromDiorama'],['transform','compose','inverse','point','reference']);
  group('KIT.procedural.sectionMeshes',sections,
    ['create','compile','plan','sweep','loft','revolve','revision','anchor'],['create','revision']);
  group('KIT.procedural.sparseVolume',sparse,
    ['create','inspect','sampler','combine','bake','bakeSparse','resample','dense','pack','extract']);
  group('KIT.procedural.surfaceState',surface,
    ['channels','materialChannels','valueOf','prepare','restSampler','correspondence','projection',
      'editBounds','bind','appearance','ramp','window','into','isUv'],
    ['ramp','valueOf','correspondence','editBounds','window','into','isUv']);
}
