import {planners} from './portauthor-plans.mjs';
import {numberValue} from './numeric-values.mjs';

const text=value=>typeof value==='string'?value:'';
const own=(obj,key)=>obj!=null&&Object.hasOwn(obj,key);
const record=value=>value!==null&&typeof value==='object'&&!Array.isArray(value);
const xyz=v=>Array.isArray(v)&&v.length===3&&Array.from(v).every(Number.isFinite);
const allowed=(obj,keys)=>record(obj)&&Object.keys(obj).every(key=>keys.includes(key));
const zero=[0,0,0],forward=[0,0,1];
const rest={eye:zero,right:[1,0,0],up:[0,1,0],back:forward};
const zeros=v=>v.map(x=>x===0?0:x);
const dependency=entry=>entry.mirror?.source??entry.parent;
const objects=link=>[...link.solids,...Array.from(link.meshes.values(),entry=>entry.object)];
const named=value=>typeof value==='string'&&value.trim().length>0&&value.length<=256;
const check=(ok,message)=>{if(!ok)throw Error(message)};
function problem(key,field,message){
  const path='instances.'+key+'.'+field;
  return Object.assign(Error('error    '+path+': '+message),{problems:[{level:'error',path,problem:message,hint:''}]});
}

export function prefabServices(I,K,services,records){
  const id=value=>typeof value==='string'&&I.worldName(value);
  const {freeze}=K.procedural.data;
  const clone=records.data.clone,equal=records.world.equal;
  function pose(value){
    if(!value||![value.eye,value.right,value.up,value.back].every(v=>Array.isArray(v)&&v.length===3&&v.every(Number.isFinite)))
      throw new RangeError('Camera lens: pose requires a finite eye and camera axes');
    const camera=Object.fromEntries(Object.keys(rest).map(key=>[key,value[key].slice()]));
    if(!I.validCamera(camera))throw new RangeError('Camera lens: pose axes must be right-handed and orthonormal');
    return camera;
  }
  function argumentsFor(raw={}){
    if(!allowed(raw,['translation','rotation','scale','pivot']))
      throw new TypeError('A solid transform supports translation, rotation, scale and pivot');
    const {translation=zero,rotation=zero,scale=1,pivot=zero}=raw;
    if(![translation,rotation,pivot].every(xyz)||typeof scale!=='number'||!I.validScale(scale))
      throw new RangeError('A transform needs finite XYZ vectors and uniform scale from 0.02 to 20');
    return [translation,rotation,scale,pivot];
  }
  // Frame method closures capture the actual returned arrays. Inherited
  // frames must share the same methods and object identity.
  function unpack(value){
    const basis=value.basis.map(numberValue),scale=numberValue(value.scale),position=value.position.map(numberValue);
    const direction=v=>I.direction(basis,v).map(numberValue);
    const point=v=>I.point(basis,scale,position,v).map(numberValue);
    return {scale,basis,direction,point,mesh:{matrix:value.matrix.map(numberValue),position}};
  }
  const pack=({basis,scale,mesh:{matrix,position}})=>({basis,scale,position,matrix});
  const authored=raw=>unpack(I.authored(...argumentsFor(raw)));
  const origin=transform=>I.origin(...argumentsFor(transform)).map(numberValue);
  const reflection=(p,n)=>unpack(I.reflection(p,n));
  const flipX=()=>reflection(zero,[1,0,0]);
  const inverse=frame=>unpack(I.inverse(pack(frame)));
  const compose=(outer,inner)=>unpack(I.compose(pack(outer),pack(inner)));
  const reflected=frame=>I.reflected(frame.basis);
  const transform=frame=>({translation:zeros(frame.mesh.position),rotation:zeros(I.angles(frame.basis)),scale:frame.scale,pivot:zero.slice()});
  const sameFrame=(a,b)=>I.same(a.mesh.position,b.mesh.position)&&I.same(a.mesh.matrix,b.mesh.matrix);
  function mirrorPlane(value){
    const normalized=allowed(value,['origin','normal'])&&xyz(value.origin)&&xyz(value.normal)&&I.mirrorNormal(value.normal);
    if(!normalized.length)throw new TypeError('A mirror plane needs a finite origin and a nonzero XYZ normal');
    return {origin:value.origin.slice(),normal:zeros(normalized)};
  }
  function read(value){
    const {mode='upright',facing='direction',snapDegrees}=value??{};
    if(!allowed(value,['mode','facing','snapDegrees'])||!I.validRule(text(mode),text(facing),snapDegrees!==undefined,
      typeof snapDegrees==='number'?snapDegrees:NaN))
      throw new TypeError('Use full or upright billboarding, direction or position facing, and an optional angle from 0.001 to 180 degrees');
    return {mode,facing,...(snapDegrees!==undefined&&{snapDegrees})};
  }
  function orient(frame,instance,rule,camera){
    const local=instance?.origin??zero,world=frame.point(local);
    return unpack(I.orient(frame.basis,frame.scale,instance.origin??zero,world,frame.direction(forward.slice()),
      {eye:camera.eye??zero,right:camera.right,up:camera.up??rest.up,back:camera.back},
      rule.facing==='position',rule.mode==='upright',rule.snapDegrees??0));
  }
  function graph(instances){
    const names=Object.keys(instances),index=new Map(names.map((name,i)=>[name,i]));
    const parents=names.map(name=>index.get(dependency(instances[name]))??names.length);
    const [order,cycle]=I.dependencies(parents.map(p=>p===names.length?[]:[p]));
    return {names,index,parents,order,cycle};
  }
  function descendants(instances,root){
    const {names,parents,index}=graph(instances),children=names.map(()=>[]);
    parents.forEach((parent,i)=>children[parent]?.push(i));
    return I.subtree(index.get(root),children).map(i=>names[i]);
  }
  function sources(instances,targets){
    const {names,parents,order}=graph(instances);
    const indices=I.billboardSources(parents,names.map(name=>targets.has(name)),order);
    return new Map(indices.map((i,j)=>[names[j],names[i]]));
  }
  function placements(instances={}, {camera}={}){
    check(record(instances),'Expected an instance map');
    const view=camera===undefined?rest:pose(camera);
    const identity=I.authored(zero,zero,1,zero);
    const nodes=Object.entries(instances).map(([key,entry])=>{
      check(id(key)&&record(entry),'Invalid visual prefab instance '+key);
      if(entry.parent!==undefined&&(!id(entry.parent)||!own(instances,entry.parent)))
        throw problem(key,'parent','Parent must name another visual prefab instance');
      let field='transform',local=null,rule;
      try{
        if(entry.mirror!==undefined){
          field='mirror';
          const mirror=entry.mirror;
          check(Object.keys(entry).length===1&&allowed(mirror,['source','plane']),
            'A live mirror derives its placement and overrides from its source');
          check(id(mirror.source)&&own(instances,mirror.source)&&instances[mirror.source]?.mirror===undefined,
            'A live mirror needs an authored prefab source');
          const plane=mirrorPlane(mirror.plane);
          local=I.reflection(plane.origin,plane.normal);
        }else{
          if(entry.billboard!==undefined){field='billboard';rule=read(entry.billboard);field='transform';}
          check(entry.flipX===undefined||entry.flipX===true,'An independent reflected placement uses flipX: true');
          check(entry.origin===undefined||xyz(entry.origin),'A prefab origin needs a finite local XYZ position');
          if(entry.transform!==undefined)local=I.authored(...argumentsFor(entry.transform));
          if(entry.flipX){
            const flip=I.reflection(zero,[1,0,0]);
            local=local?I.compose(local,flip):flip;
          }
        }
      }catch(error){throw problem(key,field,error.message)}
      return {mirror:!!entry.mirror,placed:!!local,local:local??identity,face:camera!==undefined&&!!rule,
        origin:entry.origin??zero,byPosition:rule?.facing==='position',upright:rule?.mode==='upright',step:rule?.snapDegrees??0};
    });
    const {names,parents,order,cycle}=graph(instances);
    const placement=I.solve(nodes.map((node,i)=>({parent:parents[i],...node})),order,view);
    const result=new Map();
    for(const i of order){
      const {source,value,valid}=placement[i];
      if(!valid)throw problem(names[i],'transform','World transform exceeds numeric precision');
      result.set(names[i],source===i?unpack(value):result.get(names[source])??null);
    }
    if(cycle.length)throw problem(names[cycle.at(-1)],'parent',
      'Prefab parent cycle (including mirror links): '+cycle.map(i=>names[i]).join(' -> '));
    return result;
  }
  function checkProvenance(row,mesh=false){
    const keys=['prefab','instance','revision','library','model',...(mesh?['member','meshRevision']:[])];
    check(allowed(row,keys)&&I.provenance(text(row.prefab),text(row.instance),typeof row.revision==='number'?row.revision:0,
      row.library===undefined||!!text(row.library),row.model===undefined||id(row.model),!!mesh,text(row.member),!!text(row.meshRevision)),
      'Invalid prefab source provenance');
  }
  function select(scene,{kind,ids,layer,includeHidden}={}){
    const prefabs=scene.instances??{},assets=scene.assetParts??{};
    if(kind!==undefined&&!['prefab','asset-part'].includes(kind))throw new TypeError('Choose prefab or asset-part instances');
    if(ids!==undefined&&(!Array.isArray(ids)||!Array.from(ids).every(named)))throw new TypeError('Instance IDs need an array of names');
    if(includeHidden!==undefined&&typeof includeHidden!=='boolean')throw new TypeError('Include hidden must be a boolean');
    if(layer!==undefined&&kind==='asset-part')throw new TypeError('Scene layers select visual prefab placements');
    const layout=layer!==undefined||includeHidden===false?services.sceneLayers.prepare(scene):undefined;
    const scope=layer===undefined?null:new Set(layout.branch(layer,{includeHidden}));
    const explicit=ids!==undefined;
    const candidates=explicit?[...new Set(ids)].sort().map(key=>({key,prefab:own(prefabs,key),asset:own(assets,key)})):
      [...Object.keys(prefabs).sort().map(key=>({key,prefab:true,asset:false})),
       ...Object.keys(assets).sort().map(key=>({key,prefab:false,asset:true}))];
    const codes=I.selection(candidates.map(({key,prefab,asset})=>({prefab,asset,
      visible:scope?scope.has(key):includeHidden!==false||layout.isVisible(key)})),kind??'',!!scope,explicit);
    let frames;
    const results=[];
    for(const [i,code] of codes.entries()){
      const instance=candidates[i].key;
      if(code===3)throw new RangeError('Unknown scene instance '+instance);
      if(code===4)throw new RangeError('Instance '+instance+' is ambiguous. Choose prefab or asset-part');
      if(code===1){
        frames??=placements(prefabs);
        const row=prefabs[instance],owner=row.mirror?prefabs[row.mirror.source]:row;
        const local=owner?.origin??zero,frame=frames.get(instance);
        results.push({instance,instanceKind:'prefab',target:frame?frame.point(local):local.slice()});
      }else if(code===2){
        results.push({instance,instanceKind:'asset-part',target:K.sceneGraph.transform(assets[instance].transform).position});
      }
    }
    return results;
  }
  function prefabSelection(scene,request){
    const saved=request.selection;
    if(saved!==undefined&&(request.instances!==undefined||saved?.format!=='ink-studio/tileset-component-selection'||
      saved.version!==1||saved.domain!=='instances'||!Array.isArray(saved.instances)||
      !Array.from(saved.instances).every(row=>row?.instanceKind==='prefab'&&id(row.instance))))
      throw new TypeError('Choose a saved prefab instance selection or an explicit list of instances');
    const ids=saved===undefined?request.instances:saved.instances.map(row=>row.instance);
    if(!Array.isArray(ids)||!I.choice(ids.length,new Set(ids).size,Array.from(ids).every(id)))
      throw new TypeError('Select 1–512 distinct prefab instance IDs');
    return select(scene,{kind:'prefab',ids});
  }
  function assetSocket(scene,env,instance,binding){
    if(!own(scene.assetParts,instance))return;
    const entries=env?.assetPartImports?.[instance]?.part?.bindings??{};
    const row=own(entries,binding)&&entries[binding];
    if(I.socket(!!row,text(row?.kind),text(row?.status)))return row.resolved.position;
  }
  function anchor(scene,env,{instance,instanceKind,anchor}){
    const row=select(scene,{kind:instanceKind,ids:[instance]})[0];
    if(anchor===undefined)return row;
    const target=row.instanceKind==='asset-part'?assetSocket(scene,env,instance,anchor):
      services.objectPoints.resolve(scene,env,{kind:'object-point',instance,id:anchor}).target;
    if(!target)throw new RangeError('No bound instance socket '+instance+'/'+anchor);
    return {...row,target};
  }
  function tilesetRequirements(definition,meshes){
    const uses=[];
    const put=(name,binding)=>uses.push({name,explicit:binding===undefined,review:!!binding?.review,
      face:binding?.domain==='faces',format:text(binding?.data?.format),version:binding?.data?.version===1});
    for(const name of definition.usesTilesets??[])put(name);
    for(const row of Object.values(meshes??{})){
      if(row.directionalUV)put(row.directionalUV.tileset);
      for(const material of row.materials??[])if(material.texture?.tileset)put(material.texture.tileset);
      for(const binding of row.bindings??[]){
        const name=binding.data?.selection?.tileset;
        if(name)put(name,binding);
      }
      for(const bake of row.bakes??[])if(bake.maps.texture?.tileset)put(bake.maps.texture.tileset);
    }
    const slots=new Map();
    for(const {name} of uses)if(!slots.has(name))slots.set(name,slots.size);
    const keys=[...slots.keys()];
    const selected=I.requirements(keys.length,uses.map(({name,...row})=>({slot:slots.get(name),...row})));
    if(!selected.length)return definition.usesTilesets;
    const names=selected.map(i=>keys[i]);
    if(names.length===1)return names;
    const codes=names.map(name=>{
      if(name===undefined)return [65536];
      const value=`${name}`;
      return Array.from({length:value.length},(_,i)=>value.charCodeAt(i));
    });
    return I.sheetOrder(codes).map(i=>names[i]);
  }
  function indexedTargets(scene,before,after,mapAddress=(instance,table,name)=>[instance,name]){
    if(scene.parameterBindings===undefined)return [];
    const {targets}=K.parameters.prepare(scene.parameterBindings);
    const groups=I.indexed(targets.map(({path:[table,index]})=>({table:text(table),key:String(index)})));
    const order=(links,table,remap)=>[
      ...(scene[table]??[]).map((_,i)=>[null,i]),
      ...[...links].flatMap(([instance,link])=>Object.keys(link.resolved[table]).map(name=>
        remap?mapAddress(instance,table,name):[instance,name]))
    ];
    return groups.flatMap(({table,rows})=>{
      const left=order(before.instances,table,true),right=order(after.instances,table,false);
      const paths=rows.map(i=>targets[i].path);
      return I.moved(paths.map(([,index])=>equal(left[index],right[index]))).map(i=>
        ({reason:'indexed-parameter-target-moved',path:[...paths[i]]}));
    });
  }
  function review(source,before,after){
    const result=[];
    for(const [id,raw] of Object.entries(source.instances??{})){
      const instance=raw.mirror?source.instances[raw.mirror.source]:raw, {prefab}=instance;
      const from=source.prefabs?.[prefab]??before?.[prefab],to=source.prefabs?.[prefab]??after?.[prefab];
      if(!from||!to||!(from.generation||to.generation)||equal(from,to))continue;
      const generation=K.procedural.model.compare(from,to);
      const rows=(instance.overrides??[]).map(edit=>{
        const path=records.world.selector(edit.path),[table,key]=path;
        return {path,entry:generation.sections[table]?.[key],exists:own(to[table],key)};
      });
      const {statuses,ok}=I.review(generation.ok,rows.map(({entry,exists})=>({status:entry?.status??'',exists})));
      const overrides=rows.map(({path,entry},i)=>({path:[...path],status:statuses[i],
        ...(entry?.descendants&&{descendants:entry.descendants})}));
      result.push({instance:id,prefab,generation,overrides,ok});
    }
    return result;
  }
  const {planReparent,planMirror,plan}=planners(I,services,{id,own,record,equal,clone,freeze,expand:K.authoring.scenePrefabs.expand,
    objects,descendants,sources,reflected,compose,flipX,transform,authored,placements,inverse,sameFrame,mirrorPlane,read});
  return {sceneInstances:{select,prefabSelection,assetSocket,anchor},scenePrefabs:{placements,origin,checkProvenance,planMirror,planReparent,tilesetRequirements,indexedTargets,review},
    prefabBillboards:{read,orient,plan},pose,inverse};
}
