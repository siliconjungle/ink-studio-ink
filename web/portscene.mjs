import {installConstruction} from './portscene-construction.mjs';
import {installServices} from './portscene-services.mjs';
import {scene} from './portscene-mesh.mjs';
import {raster} from './portscene-raster.mjs';
import {fields} from './portscene-field.mjs';
import {cameras} from './portscene-camera.mjs';
import {worlds} from './portscene-world.mjs';
import {facets} from './portscene-facets.mjs';
import {signedFields,fieldNodes} from './portscene-sdf.mjs';
import {voxelNodes} from './portscene-voxels.mjs';
import {paperNodes} from './portscene-paper.mjs';
import {textileNodes} from './portscene-textile.mjs';

export function install({ink,provide,original,load,compiledModule}){
  installConstruction({ink,provide,load,original});
  installServices({ink,provide,load});
  const I=ink('portscene_core');
  const host={load,KIT:original('KIT'),AreaLights:{prepare:(...args)=>load('AreaLights.prepare')(...args)}};
  const adapters=scene(I,host), {A}=adapters;
  adapters.fieldPlan=signedFields(I,host,adapters,compiledModule?.('geometry_lattice'));
  cameras(I,host,A);
  adapters.facets=facets(I,host,adapters);
  worlds(I,host,adapters);
  adapters.pixels=raster(I,host,adapters);
  fields(I,{...host,CameraLens:original('CameraLens'),SceneOptics:original('SceneOptics')},adapters);
  const prefix='KIT.procedural.sceneGraph.';
  fieldNodes(A,host.KIT.procedural.sceneGraph.sdfOperations,prefix,provide);
  // Independence from Studio alone is insufficient. Keep algorithms with
  // JS control flow (e.g. brick sampling)
  // partial, including their graph entry points.
  const complete=new Set(['scrambleIndices','triangulate','extrudeImage','sliceStack','clip','light','lightOptions','spritePose','compileSpritePose','skinSprite',
    'transform','camera','bindSprite','mesh','box','tube','measure','merge','object','sdfExtent','rasterFrame']);
  for(const [name,fn] of Object.entries(A))provide(prefix+name,fn,{partial:!complete.has(name)});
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
    provide(path(name)+'run',fn,{partial:!['geo','rig','scene'].includes(group)||!complete.has(direct)});
  }
  const value=(name,fn)=>run(name,(inputs,ctx)=>({value:fn(inputs,ctx)}));
  voxelNodes(I,host,adapters,value,{provide,ink});
  paperNodes(I,host,adapters,value);
  textileNodes(I,host,value);
  value('scene.diorama',({definition,parameters},{time,seed})=>{
    // Keep opaque objects, symbol keys and callback identity in the host.
    // Ink applies the two different spread orders from the pinned graph.
    const table=[['seed',seed],['time',time]];
    function slots(raw){
      const ids=[];
      if(raw!=null)for(const key of Reflect.ownKeys(Object(raw))){
        if(Object.prototype.propertyIsEnumerable.call(raw,key))ids.push(table.push([key,raw[key]])-1);
      }
      return ids;
    }
    const order=I.sceneLayers(slots(definition),slots(parameters),0,1);
    const record=ids=>Object.fromEntries(ids.map(i=>table[i]));
    return load('KIT.diorama.build')(record(order.source),{parameterInputs:record(order.parameters)});
  });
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
    provide(path(name)+'specialize',specialize,{partial:!complete.has(name.split('.')[1])});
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
