import {vectorBindings} from './geometry-vectors.mjs';
import {periodicCoordinates,surfaceMotion} from './geometry-motion.mjs';
import {surfaces} from './geometry-surface.mjs';
import {masks} from './geometry-masks.mjs';
import {surfaceMasks} from './geometry-paint.mjs';
import {fields} from './geometry-fields.mjs';
import {routes} from './geometry-routes.mjs';
import {contours} from './geometry-contours.mjs';
import {contacts} from './geometry-contacts.mjs';
import {linkGeometry} from './geometry-recipes.mjs';
import {hermite} from './geometry-hermite.mjs';
import {dualSurfaces} from './geometry-dual.mjs';
import {octree} from './geometry-octree.mjs';
import {transitions} from './geometry-transitions.mjs';
import {analysis} from './geometry-spectral.mjs';
import {waves} from './geometry-waves.mjs';
import {fieldViews} from './geometry-views.mjs';
import {convolution} from './geometry-lic.mjs';
import {fieldOutputs} from './geometry-outputs.mjs';
import {fieldVisuals} from './geometry-visuals.mjs';
import {implicit} from './geometry-implicit.mjs';
import {distances} from './geometry-distance.mjs';
import {planeClipping} from './geometry-planes.mjs';
import {meshClipping} from './geometry-trim.mjs';
import {triangulation} from './geometry-delaunay.mjs';
import {patchSampling} from './geometry-patch.mjs';
import {plans} from './geometry-plans.mjs';
import {sampledFields} from './geometry-sampled.mjs';
import {indexedPaths} from './geometry-paths.mjs';
import {modelParts} from './geometry-model.mjs';
import {modelFur} from './geometry-fur.mjs';
import {sections} from './geometry-sections.mjs';
import {outlines} from './geometry-outlines.mjs';
import {recessedProfiles} from './geometry-recess.mjs';
import {simplifyMeshes} from './geometry-decimate.mjs';
import {fourDimensions} from './geometry-four.mjs';
import {gridDomains} from './geometry-domain.mjs';
import {potentialFields} from './geometry-potential.mjs';
import {flow} from './geometry-flow.mjs';
import {texturedSurface} from './geometry-grid.mjs';
import {interchange} from './geometry-interchange.mjs';
import {kitMesh,proceduralMesh} from './geometry-mesh.mjs';
import {profiles,shapeExtensions} from './geometry-profile.mjs';
import {makeSculpt} from './geometry-sdf.mjs';
import {voxelModels} from './geometry-voxels.mjs';
import {latticeGrid,brickSampler} from './geometry-lattice.mjs';
import {spatial,transforms,worldSpatial} from './geometry-spatial.mjs';
import {point,xyz,axes,rows} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

export function math(I){
  const V = {
    add:(a,b)=>xyz(I.add(point(a),point(b))),
    sub:(a,b)=>xyz(I.sub(point(a),point(b))),
    mul:(v,s)=>xyz(I.mul(point(v),s)),
    dot:(a,b)=>I.dot(point(a),point(b)),
    cross:(a,b)=>xyz(I.cross(point(a),point(b))),
    len:a=>I.len(point(a)),
    norm:(v,f)=>f&&I.len(point(v))<=1e-9?f:xyz(I.unit(point(v))),
    lerp:(a,b,t)=>xyz(I.lerp(point(a),point(b),t)),
    mad:(a,b,s)=>xyz(I.mad(point(a),point(b),s)),
    dist:(a,b)=>I.dist(point(a),point(b)),
    perp:a=>xyz(I.perp(point(a)))
  };
  const M = {
    id:()=>rows(I.id()),
    rot:(axis,a)=>rows(I.rot(point(axis),a)),
    mul:(a,b)=>rows(I.multiply(axes(a),axes(b))),
    app:(m,v)=>xyz(I.app(axes(m),point(v))),
    tr:m=>rows(I.tr(axes(m))),
    axisAngle(m){
      const {axis,angle}=I.axisAngle(axes(m));
      return {axis:xyz(axis),angle};
    },
    aim:(u,v)=>rows(I.aim(point(u),point(v))),
    stretch:(d,s,keep)=>rows(I.stretch(point(d),s,!!keep)),
    cols:(a,b,c)=>rows(I.cols(point(a),point(b),point(c))),
    det:m=>I.det(axes(m)),
    inv:m=>rows(I.inv(axes(m))),
    polar(m){
      const values=rows(m instanceof Float32Array?I.polar32(axes(m)):I.polar(axes(m)));
      return ArrayBuffer.isView(m)?new m.constructor(values):values;
    },
    turnOf:(m,start,n)=>rows(I.turnOf(axes(m),start?axes(start):I.id(),Math.max(0,Math.ceil(n||8))))
  };
  let state,tau;
  const ease={};
  for(const name of ['linear','smooth','in','out','in3','out3','inout3','back','elastic','bounce','step'])
    ease[name]=x=>I.ease(name,x);
  function kf(p,keys){
    if(keys.length<=2)return keys[1];
    const first={time:keys[0],value:keys[1],curve:''},next=[];
    for(let i=2;i<keys.length;){
      const time=keys[i++],value=keys[i++];
      const curve=typeof keys[i]==='string'&&Object.hasOwn(ease,keys[i])?keys[i++]:'smooth';
      next.push({time,value,curve});
    }
    return I.kf(p,first,next);
  }
  function spring(initial,stiff,damp=.5){
    const vector=Array.isArray(initial);
    const pack=x=>vector?x:[x];
    const body={
      x:vector?initial.slice():initial,v:vector?initial.map(()=>0):0,stiff:stiff||60,damp,
      step(target,dt){
        const next=I.spring(pack(body.x),pack(body.v),pack(target),body.stiff,body.damp,dt);
        if(vector)for(const [i,s] of next.entries()){
          body.x[i]=s.x;body.v[i]=s.v;
        }else{body.x=next[0].x;body.v=next[0].v;}
        return body.x;
      },
      kick(dv){
        const next=I.kick(pack(body.v),pack(dv));
        if(vector)for(const [i,v] of next.entries())body.v[i]=v;
        else body.v=next[0];
      }
    };
    return body;
  }
  return {
    V,M,clamp:I.clamp,frac:I.frac,mix:I.mix,get TAU(){return tau??=I.tau();},ease,kf,spring,
    settle:(age,duration,speed,damping)=>numberValue(I.settle(age,duration,speed,damping)),
    seed(n){state=I.seed(n>>>0);},
    rnd(){const draw=I.rnd(state??I.seed(0));state=draw.state;return draw.value;},
    hash:(a,b,c)=>numberValue(I.hash(a===undefined?NaN:a,b||0,c||0)),
    wobble:(t,cycles=2)=>numberValue(I.wobble(t,cycles))
  };
}

export function quaternion(I,V){
  function check(test,why){
    if(!test)throw new TypeError('Quaternion: '+why);
  }
  const valid=(q,n)=>q?.length===n&&(Array.isArray(q)||ArrayBuffer.isView(q))&&Array.from(q).every(Number.isFinite);
  const array=q=>[q.x,q.y,q.z,q.w];
  function input(q){
    check(valid(q,4),'expected four finite components');
    const value={x:q[0],y:q[1],z:q[2],w:q[3]};
    const length=I.magnitude(value);
    check(length>1e-12&&Number.isFinite(length),'rotation must have nonzero finite norm');
    return value;
  }
  function interpolate(fn){
    return (a,b,t)=>{
      const p=input(a),q=input(b);
      check(Number.isFinite(t),'interpolation coordinate must be finite');
      return array(fn(p,q,t));
    };
  }
  function spline(values,options={}){
    const {closed=false,method='squad'}=options;
    check(Object.keys(options).every(k=>k==='closed'||k==='method')&&typeof closed==='boolean'&&
      (method==='squad'||method==='slerp'),'invalid spline settings');
    check(Array.isArray(values)&&values.length>=(closed?3:2)&&values.length<=4096,
      'spline needs 2–4096 rotations (three for a loop)');
    const path=I.spline(Array.from(values,input),closed,method==='squad');
    const sample=u=>{
      check(Number.isFinite(u),'spline coordinate must be finite');
      return I.sample(path,u);
    };
    return Object.freeze({closed,method,count:values.length,
      sample:u=>array(sample(u)),matrix:u=>rows(I.toMatrix(sample(u))),
      snapshot:()=>({rotations:path.keys.map(array),options:{closed,method}})});
  }
  return Object.freeze({
    id:()=>array(I.id()),normalize:q=>array(I.normalize(input(q))),
    nlerp:interpolate(I.nlerp),slerp:interpolate(I.slerp),spline,
    mul:(a,b)=>array(I.mul(input(a),input(b))),inverse:q=>array(I.inverse(input(q))),
    toMatrix:q=>rows(I.toMatrix(input(q))),
    fromMatrix(m){
      check(valid(m,9)&&I.proper(axes(m)),'matrix must be a proper orthonormal rotation');
      return array(I.fromMatrix(axes(m)));
    },
    fromAxisAngle(axis,angle){
      const size=valid(axis,3)?V.len(axis):0;
      check(size>1e-12&&Number.isFinite(size)&&Number.isFinite(angle),'invalid rotation axis or angle');
      return array(I.fromAxisAngle(point(axis),angle));
    },
    rotate(q,p){
      check(valid(p,3),'expected a finite XYZ vector');
      return xyz(I.rotate(input(q),point(p)));
    },
    angle:(a,b)=>I.angle(input(a),input(b))
  });
}

export function install({ink,compiledModule,provide:register,original,load}){
  const inkMasks=compiledModule('geometry_masks'),inkPaint=compiledModule('geometry_paint');
  const compiled=vectorBindings(ink('geometry_vectors'));
  function provide(path,fn,options){
    if(!compiled.has(path))register(path,fn,options);
  }
  for(const [path,fn] of compiled)register(path,fn);
  const kit=math(ink('geometry_math'));
  kit.Q=quaternion(ink('geometry_quaternion'),kit.V);
  const vox=voxelModels(compiledModule('geometry_voxels'),compiledModule('geometry_voxel_samples'));
  for(const [name,fn] of Object.entries(vox))provide('KIT.vox.'+name,fn);
  provide('makeSculpt',makeSculpt(ink('geometry_sdf'),ink('geometry_metadata'),kit,original('makeSculpt'),
    ink('geometry_ground'),vox),{partial:true});
  const profile=ink('geometry_profile');
  const {poly2,JOIN,geometry,revolvePoint}=profiles(profile,d=>load('KIT.svgPath')(d));
  provide('KIT.revolvePoint',revolvePoint);
  provide('KIT.sculpt',shapeExtensions(profile,original('KIT.sculpt'),(...args)=>load('KIT.mesh.solid')(...args)),{partial:true});
  for(const [key,fn] of Object.entries(poly2))provide('KIT.poly2.'+key,fn,{partial:key==='svg'});
  const index=ink('geometry_spatial'),placement=transforms(index,kit.M);
  const mesh=ink('geometry_mesh'),surface=kitMesh(mesh,ink('geometry_field'),ink('geometry_look'));
  Object.assign(surface,interchange(ink('geometry_interchange'),surface));
  const {gltfTransforms,...methods}=surface;
  const data=Object.fromEntries(['clone','freeze','isImmutable'].map(k=>[k,value=>load('KIT.procedural.data.'+k)(value)]));
  const patch=patchSampling(ink('geometry_patch'));
  provide('KIT.procedural.data.hash',patch.hash);
  provide('KIT.procedural.data.hash01',patch.hash01);
  provide('KIT.procedural.geometry.samplePatch',patch.samplePatch);
  const viewMath=ink('geometry_views');
  const views=fieldViews(viewMath,data,load,original('KIT.fieldViews'),convolution(compiledModule('geometry_lic')));
  for(const [name,fn] of Object.entries(views))
    provide('KIT.fieldViews.'+name,fn,{partial:!['source','fromQuery'].includes(name)});
  for(const [name,fn] of Object.entries(fieldVisuals(ink('geometry_visuals'),data,load)))
    provide('KIT.fieldViews.'+name,fn,{partial:name==='stampQuery'});
  provide('KIT.fieldOutputs.create',fieldOutputs(viewMath,ink('geometry_recipes'),data,load),{partial:true});
  for(const [key,fn] of Object.entries(linkGeometry(ink('geometry_links'))))
    provide('KIT.world.linkGeometry.'+key,fn);
  provide('KIT.procedural.contours.march',contours(ink('geometry_contours'),data).march);
  const spectral=ink('geometry_spectral');
  provide('KIT.procedural.fields.spectral.analyze',analysis(spectral));
  for(const [key,fn] of Object.entries(waves(compiledModule('geometry_waves'),spectral,data,load)))
    provide('KIT.procedural.fields.spectral.'+key,fn);
  for(const [key,fn] of Object.entries(contacts(compiledModule('geometry_contacts'),data,load)))
    provide('KIT.procedural.contacts.'+key,fn);
  const footprints=plans(ink('geometry_plans'),ink('geometry_prisms'),data);
  for(const [key,fn] of Object.entries({...routes(compiledModule('geometry_routes'),data),...footprints.routes}))
    provide('KIT.procedural.routes.'+key,fn);
  // Keep the expression factory partial until its named-stream and
  // coordinate chart dependencies are installed.
  provide('KIT.procedural.fields.compile',fields(compiledModule('geometry_fields'),load).compile,{partial:true});
  const procedures=proceduralMesh(mesh,surface,placement.local,data);
  provide('KIT.procedural.geometry.simplifyQEM',simplifyMeshes(ink('geometry_decimate'),data,procedures.builder,load));
  const four=fourDimensions(compiledModule('geometry_four'),compiledModule('geometry_polytopes'),
    ink('geometry_projection'),ink('geometry_slices'),data,procedures.builder);
  for(const [key,fn] of Object.entries(four))provide('KIT.procedural.geometry.fourD.'+key,fn);
  const tetrahedra=implicit(ink('geometry_implicit'),data,procedures.builder);
  const lattices=distances(ink('geometry_distance'));
  const clipping={...planeClipping(ink('geometry_planes')),...meshClipping(ink('geometry_trim'),procedures.builder)};
  const planar={...triangulation(ink('geometry_delaunay'),data),...footprints.geometry,
    ...sections(compiledModule('geometry_sections'),data),
    ...outlines(ink('geometry_monotone'),ink('geometry_exterior'),data)};
  planar.recessedProfile=recessedProfiles(compiledModule('geometry_recess'),compiledModule('geometry_recess_grid'),
    data,procedures.builder,planar.triangulatePolygon);
  const sampled=sampledFields(ink('geometry_sampled'),ink('geometry_sampled_trace'),ink('geometry_sampled_tiles'));
  const indexed=indexedPaths(ink('geometry_paths'),load);
  provide('KIT.procedural.geometry.topology',indexed.topology);
  // distanceAt samples through the shared mesh attribute service.
  provide('KIT.procedural.geometry.meshPaths',indexed.meshPaths,{partial:true});
  const details=modelParts(ink('geometry_skin'),ink('geometry_guides'),ink('geometry_parts'));
  for(const [name,fn] of Object.entries(details.modelSkin))provide('KIT.procedural.geometry.modelSkin.'+name,fn);
  provide('KIT.procedural.geometry.guideModelTopology',details.guideModelTopology);
  provide('KIT.procedural.geometry.analyticModelPart',details.analyticModelPart);
  provide('KIT.procedural.geometry.modelFur',modelFur(ink('geometry_fur')));
  const samples=hermite(ink('geometry_hermite'),procedures.builder);
  for(const [key,fn] of Object.entries(samples))provide('KIT.procedural.geometry.hermite.'+key,fn);
  const space=spatial(index);
  const trajectories=flow(ink('geometry_flow'),data,space);
  const domains=gridDomains(ink('geometry_domain'),data);
  provide('KIT.procedural.fields.potential',potentialFields(ink('geometry_potential'),ink('geometry_constraints'),domains.gridDomain,load));
  const buildTree=octree(ink('geometry_octree'),samples,data,space,brickSampler);
  provide('KIT.procedural.geometry.octree',buildTree);
  const levels=transitions(ink('geometry_transitions'),samples,data,buildTree);
  for(const [key,fn] of Object.entries(levels))provide('KIT.procedural.geometry.'+key,fn);
  const dual=dualSurfaces(ink('geometry_dual'),samples,data,space,
    field=>latticeGrid(field,f=>load('KIT.procedural.geometry.sdfSampling.grid')(f)));
  // Some authored SDFs still supply their optimized lattice sampler via
  // Studio's private registry. Both paths share the same Ink extraction.
  for(const [key,fn] of Object.entries(dual))provide('KIT.procedural.geometry.'+key,fn,{partial:true});
  const texture=texturedSurface(ink('geometry_grid'),kit.V);
  const carriers=surfaces(ink('geometry_surface'),kit,placement,data,texture.grid);
  const transport=ink('geometry_motion');
  const coordinates=periodicCoordinates(transport),motion=surfaceMotion(transport,kit.V,data,carriers.joinData);
  const paint=surfaceMasks(inkPaint,carriers.joinData,coordinates,data);
  for(const [path,set] of [['TexturedSurface',texture],['KIT.procedural.surface',carriers.api],
    ['KIT.procedural.masks',masks(inkMasks,data)],['KIT.procedural.surfaceMasks',paint],
    ['KIT.procedural.periodicCoordinates',coordinates],['KIT.procedural.motion',{...motion,...trajectories,...domains}],
    ['KIT.mesh',methods],['KIT.mesh.gltfTransforms',gltfTransforms],
    ['KIT.procedural.geometry',{...geometry,...procedures,...tetrahedra,...lattices,...clipping,...planar,...sampled}],
    ['KIT.sdf.JOIN',JOIN],
    ['KIT.procedural.spatial',space],
    ['KIT.procedural.transforms',placement],['KIT.world.spatial',worldSpatial(index)]])
    for(const [key,fn] of Object.entries(set))provide(path+'.'+key,fn);
  for(const name of Object.keys(kit)){
    // The original constant is already exposed. Enumerating its getter
    // would load the math runtime before any geometry was requested.
    if(name==='TAU')continue;
    const field=kit[name];
    if(typeof field==='function')provide('KIT.'+name,field);
    else if(typeof field==='object')for(const [key,fn] of Object.entries(field))provide('KIT.'+name+'.'+key,fn);
  }
}
