import {scene} from './portscene-mesh.mjs';
import {raster} from './portscene-raster.mjs';
import {fields} from './portscene-field.mjs';
import {cameras} from './portscene-camera.mjs';
import {worlds} from './portscene-world.mjs';
import {facets} from './portscene-facets.mjs';

export function install({ink,provide,original,load}){
  const I=ink('portscene_core');
  const host={load,KIT:original('KIT'),AreaLights:original('AreaLights')};
  const adapters=scene(I,host), {A}=adapters;
  cameras(I,host,A);
  worlds(I,host,adapters);
  facets(I,host,adapters);
  adapters.pixels=raster(I,host,adapters);
  fields(I,{...host,CameraLens:original('CameraLens'),SceneOptics:original('SceneOptics')},adapters);
  const prefix='KIT.procedural.sceneGraph.';
  const independent=new Set(['mesh','box','tube','triangulate','measure','transform','merge','clip',
    'scrambleIndices','object','extrudeImage','sliceStack','bindSprite','compileSpritePose',
    'spritePose','skinSprite','camera','sdfExtent','rasterFrame']);
  for(const [name,fn] of Object.entries(A))provide(prefix+name,fn,{partial:!independent.has(name)});
  provide(prefix+'operations.scene%2Ecamera.run',({options},ctx)=>({value:A.camera(options)}));
  provide(prefix+'operations.scene%2EcameraTrack.run',({definition,options},ctx)=>{
    const sample=A.cameraTrack(definition,{time:ctx.time,...options});
    return {value:sample.camera,sample};
  },{partial:true});

  // Preserve option precedence and descriptor sharing for specialized graph nodes.
  const path=name=>prefix+'operations.'+name.replace('.','%2E')+'.';
  function run(name,fn){
    const [group,method]=name.split('.');
    const direct=name==='rig.pose'?'spritePose':method;
    provide(path(name)+'run',fn,{partial:group==='sdf'||!independent.has(direct)});
  }
  const value=(name,fn)=>run(name,(inputs,ctx)=>({value:fn(inputs,ctx)}));
  function geometry(name,keys,build){
    const {inputs}=host.KIT.procedural.sceneGraph.operations[name];
    function specialize(spec){
      return {inputs:{...inputs},outputs:{value:'mesh'},run:({options,...given},ctx)=>{
        const settings={...options};
        for(const key of keys){
          const use=spec ? Object.hasOwn(spec.inputs??{},key)||Object.hasOwn(spec.params??{},key)
            : Object.hasOwn(given,key);
          if(use)settings[key]=given[key];
        }
        return {value:build(given,settings)};
      }};
    }
    run(name,specialize().run);
    provide(path(name)+'specialize',specialize);
  }
  geometry('geo.box',['center','half'],(_,settings)=>A.box(settings));
  geometry('geo.tube',['radius','sides'],({start,end},settings)=>A.tube(start,end,settings));
  geometry('geo.transform',['position','rotation','scale'],({source},settings)=>A.transform(source,settings));
  value('geo.mesh',({source})=>A.mesh(source));
  value('geo.triangulate',({rings,options})=>A.triangulate(rings,options));
  value('geo.merge',({sources})=>A.merge(sources));
  value('geo.clip',({source,planes,options})=>A.clip(source,planes,options));
  run('geo.measure',({source})=>{
    const value=A.measure(source),{min,max}=value.bounds;
    return {value,min,max,center:max.map((n,i)=>I.center(min[i],n)),size:max.map((n,i)=>I.width(min[i],n))};
  });
  run('geo.scrambleIndices',({source,options},{seed})=>A.scrambleIndices(source,{seed,...options}));
  run('geo.extrudeImage',({source,options})=>A.extrudeImage(source,options));
  run('geo.sliceStack',({slices,options})=>A.sliceStack(slices,options));
  value('scene.light',({kind,options},{node})=>A.light(kind,{id:node,...options}));
  value('scene.object',({source,options},{node})=>A.object(source,{id:node,...options}));
  value('scene.world',({objects,meshes,options},{seed})=>A.world(objects,{seed,...options,meshes}));
  value('rig.bindSprite',({source,bones,options})=>A.bindSprite(source,bones,options));
  value('rig.pose',({tracks,options},{time})=>A.spritePose(tracks,options.time??time));
  run('rig.skinSprite',({source,bind,pose,motion,options})=>
    A.skinSprite(source,bind,pose,Object.keys(motion).length?{...options,motion}:options));
  function bounds({source}){
    const {min,max}=A.sdfExtent(source);
    return {value:max.map((n,i)=>I.width(min[i],n)),min,max,center:max.map((n,i)=>I.center(min[i],n))};
  }
  const repeat=({source,...options},ctx)=>({value:A.repeatSDF(source,options)});
  const symmetry=({source,...options},ctx)=>({value:A.symmetrySDF(source,options)});
  for(const group of ['operations','sdfOperations']){
    const base=prefix+group+'.sdf%2E';
    provide(base+'bounds.run',bounds);
    provide(base+'repeat.run',repeat,{partial:true});
    provide(base+'symmetry.run',symmetry,{partial:true});
  }
  run('sdf.slices',({source,options},ctx)=>A.sdfSlices(source,{time:ctx.time,...options}));
  run('sdf.facets',({source,options},ctx)=>A.facetedSDF(source,{time:ctx.time,...options}));
  run('sdf.mesh',({source,options},ctx)=>({value:A.sdfMesh(source,{time:ctx.time,...options,onModelingWork:ctx.recordWork})}));
  run('sdf.render',({source,camera,lights,options},ctx)=>A.renderSDF(source,{time:ctx.time,...options,camera,lights}));
}
