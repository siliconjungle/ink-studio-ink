import {point} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';
import {rememberLattice,checkedLattice} from './geometry-lattice.mjs';

// Publish the actual Studio handle. Native interval tracing, lattice grids and
// consumers outside this installer look up that exact function in private maps.
// Never substitute an equivalent closure or retain a field after it is released.
export function signedFields(I,{KIT},{A,types,color},lattice){
  const native=KIT.procedural.sceneGraph;
  const plans=new WeakMap();
  const empty=Object.freeze({objectId:'',materialId:'',color:null});
  let nextSlot=2;
  function remember(field,plan,slots=new Map()){
    if(plan.work<16||lattice){
      plans.set(field,{plan,slots});
      rememberLattice(lattice,field,plan);
    }
    return field;
  }

  function shape(kind,{center=[0,0,0],radius=.7,half=[.6,.6,.6],round=0,
      major=.68,minor=.19,length=1,rotation=[0,0,0]}={}){
    const field=native.shape(kind,{center,radius,half,round,major,minor,length,rotation});
    const dims=kind==='box'?half:kind==='torus'?[major,minor,0]:[radius,kind==='sphere'?0:length,0];
    let plan=I.sdfPrimitive(kind,point(dims),kind==='box'?round||0:0);
    if(center.some(Boolean)||rotation.some(Boolean))
      plan=I.sdfTransform(plan,types.local({position:center,rotation}));
    return remember(field,plan);
  }
  function transformSDF(source,{bounds,...pose}={}){
    const field=native.transformSDF(source,{bounds,...pose}),data=plans.get(source);
    return data?remember(field,I.sdfTransform(data.plan,types.local(pose)),data.slots):field;
  }
  function boundSDF(source,domain){
    const field=native.boundSDF(source,domain),data=plans.get(source);
    return data?remember(field,I.sdfBound(data.plan),data.slots):field;
  }
  function tagSDF(source,{objectId='',materialId='',color:tint}={}){
    const field=native.tagSDF(source,{objectId,materialId,color:tint}),data=plans.get(source);
    if(!data)return field;
    const slot=nextSlot++,slots=new Map(data.slots);
    const rgb=tint===undefined?null:Object.freeze(color(Array.isArray(tint)?tint.slice(0,3):tint));
    slots.set(slot,Object.freeze({objectId,materialId,color:rgb}));
    const plan=I.sdfTag(data.plan,{objectId,materialId,pigment:rgb?slot:0,fixed:data.plan.tagged?1:slot});
    return remember(field,plan,slots);
  }
  function combineSDF(sources,{operation='union'}={}){
    const field=native.combineSDF(sources,{operation}),items=sources.map(source=>plans.get(source));
    if(!items.every(Boolean))return field;
    const program=I.sdfCombine(items.map(data=>data.plan),operation);
    return remember(field,program,new Map(items.flatMap(data=>Array.from(data.slots))));
  }

  function sdfSampler(source,time=0){
    const data=plans.get(source);
    if(!data)return native.sdfSampler(source,time);
    if(!Number.isFinite(time))throw new TypeError('Signed distance sampling needs a field and finite time');
    const {plan}=data;
    if(plan.work>=16)return checkedLattice(source,time);
    let remaining=120e6;
    return (x,y,z)=>{
      remaining=I.sdfCharge(remaining,plan.work);
      if(remaining<0)throw new RangeError('Signed field exceeds its sampling work budget');
      const value=Number.isFinite(x)&&Number.isFinite(y)&&Number.isFinite(z)?
        numberValue(I.sdfEvaluate(plan,{x,y,z}).value):source(x,y,z,time);
      if(!Number.isFinite(value))throw new RangeError('Signed distance sample must be finite');
      return value;
    };
  }
  function sdfTags(source,time=0){
    const data=plans.get(source);
    if(!data)return native.sdfTags(source,time);
    const {plan,slots}=data;
    if(!plan.tagged)return null;
    let remaining=120e6;
    return (x,y,z)=>{
      remaining=I.sdfCharge(remaining,plan.work);
      if(remaining<0)throw new RangeError('Signed field exceeds its attribute sampling work budget');
      if(!Number.isFinite(x)||!Number.isFinite(y)||!Number.isFinite(z))return native.sdfTags(source,time)(x,y,z);
      const {paint}=I.sdfEvaluate(plan,{x,y,z});
      if(!paint.fixed)return empty;
      if(paint.fixed!==1)return slots.get(paint.fixed);
      return {objectId:paint.objectId,materialId:paint.materialId,color:slots.get(paint.pigment)?.color??null};
    };
  }
  function sdfTagCatalog(sources,fallback=''){
    if(typeof fallback!=='string'||!Array.isArray(sources)||!sources.every(s=>plans.has(s)))
      return native.sdfTagCatalog(sources,fallback);
    const table=key=>I.sdfCatalog(sources.flatMap(s=>plans.get(s).plan[key]).sort(),fallback);
    const index=ids=>new Map(ids.map((id,i)=>[id,i]));
    const objects=table('objects'),materials=table('materials');
    return {objects,materials,objectIndex:index(objects),materialIndex:index(materials)};
  }
  Object.assign(A,{shape,transformSDF,boundSDF,tagSDF,combineSDF,sdfSampler,sdfTags,sdfTagCatalog});
  // Large fields must pass the charged sampler even during slice rendering.
  return source=>plans.get(source)?.plan.work<16?plans.get(source):undefined;
}

export function fieldNodes(A,specs,prefix,provide){
  const has=(spec,key)=>Object.hasOwn(spec.inputs??{},key)||Object.hasOwn(spec.params??{},key);
  const param=(type,value)=>({type,default:value});
  const size=n=>param('number',n);
  const dims={
    sphere:{radius:size(.7)},box:{half:param('vec3',[.6,.6,.6]),round:size(0)},
    torus:{major:size(.68),minor:size(.19)},capsule:{radius:size(.32),length:size(1)},
    cylinder:{radius:size(.55),length:size(1)}
  };
  const run=fn=>(inputs,ctx)=>({value:fn(inputs,ctx)});
  const runners={
    shape:run(({kind,options})=>A.shape(kind,options)),
    primitive:run(({kind,...dimensions})=>A.shape(kind,dimensions)),
    bound:run(({source,min,max})=>A.boundSDF(source,{min,max})),
    transform:run(({source,options,...pose})=>A.transformSDF(source,{...pose,...options})),
    attributes:run(({source,...settings})=>A.tagSDF(source,settings)),
    combine:run(({sources,options})=>A.combineSDF(sources,options)),
    boolean:run(({a,b,operation})=>A.combineSDF([a,b],{operation})),
    sample({source,position},{time}){
      const tags=A.sdfTags(source,time)?.(...position);
      return {value:A.sdfSampler(source,time)(...position),objectId:tags?.objectId??'',
        materialId:tags?.materialId??'',color:tags?.color??[1,1,1],hasColor:!!tags?.color};
    }
  };
  const descriptor=(name,inputs,fn=runners[name])=>({
    description:specs['sdf.'+name].description,inputs,outputs:{value:'field'},run:fn
  });
  const specialize={
    primitive(spec){
      const def=Object.hasOwn(spec.inputs??{},'kind')?spec.inputs.kind:spec.params?.kind;
      const kind=def===undefined?'sphere':def&&typeof def==='object'&&!Array.isArray(def)&&
        Object.hasOwn(def,'value')?def.value:def;
      if(typeof kind!=='string'||!Object.hasOwn(dims,kind))throw new RangeError('SDF primitive needs a literal shape kind');
      const {center,rotation}=specs['sdf.primitive'].inputs;
      return descriptor('primitive',{kind:param('string',kind),center,rotation,...dims[kind]});
    },
    bound(spec){
      return has(spec,'bounds')?{inputs:{source:'field',bounds:'record'},outputs:{value:'field'},
        run:run(({source,bounds})=>A.boundSDF(source,bounds))}:descriptor('bound',specs['sdf.bound'].inputs);
    },
    transform(spec){
      return descriptor('transform',specs['sdf.transform'].inputs,run(({source,options,...pose})=>
        A.transformSDF(source,{...options,...Object.fromEntries(Object.entries(pose).filter(([key])=>has(spec,key)))})));
    },
    attributes(spec){
      const inputs=specs['sdf.attributes'].inputs;
      if(has(spec,'color'))return descriptor('attributes',inputs);
      const {color,...rest}=inputs;
      return descriptor('attributes',rest);
    }
  };
  for(const group of ['operations','sdfOperations']){
    const register=(name,key,fn)=>provide(prefix+group+'.sdf%2E'+name+'.'+key,fn,{partial:true});
    for(const [name,fn] of Object.entries(runners))register(name,'run',fn);
    for(const [name,fn] of Object.entries(specialize))register(name,'specialize',fn);
  }
}
