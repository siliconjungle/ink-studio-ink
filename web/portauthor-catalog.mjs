import {environmentBindings} from './portauthor-environment.mjs';

const num=x=>typeof x==='number'?x:NaN;
const units=(x,max)=>typeof x==='string'&&x.length<=max?Array.from(x,c=>c.charCodeAt(0)):[];
const object=x=>x!==null&&typeof x==='object'&&!Array.isArray(x);
const hasKeys=(x,keys)=>object(x)&&Object.keys(x).every(k=>keys.includes(k));
const check=(ok,message)=>{if(!ok)throw Error(message)};
const claims=(x,keys)=>!!x&&Object.getPrototypeOf(x)===Object.prototype&&Object.keys(x).every(k=>keys.includes(k));
const pair=x=>typeof x==='number'?[x,x]:hasKeys(x,['dry','wet'])?[num(x.dry),num(x.wet)]:[NaN,NaN];
const label=(s,max)=>typeof s==='string'&&s.trim().length>0&&s.length<=max;

export function installCatalog(I,original,provide,{clone,merge}){
  const {freeze}=original('KIT').authoring.data;
  const namespaced=(id,pack)=>I.name(units(id,97),true,false)&&(pack===undefined||id.startsWith(pack+'/'));
  let materialKeys,layerKeys;
  const materials=()=>materialKeys??=I.materials();
  const layers=()=>layerKeys??=I.layers();
  const valid=(group,key,x,wet)=>I.property(group,key,...pair(x),typeof x!=='number',!!wet);
  const color=x=>I.color(units(x,7));
  const ramp=x=>Array.isArray(x)&&x.length>=1&&x.length<=16&&x.every(color);
  function checkStructural(key,value,wet=true){
    const group=key==='fatigue'||key==='plastic'?I.subfields(key):null;
    check(group&&hasKeys(value,group)&&group.every(k=>valid(key,k,value[k],wet)),'Invalid structural material '+key);
  }
  function checkContactEffects(value){
    const layouts={spray:['count','speed','life','radius','color'],sound:['gain','interval'],shake:['strength','life','frequency']};
    check(hasKeys(value,['rut',...Object.keys(layouts)]),'Invalid material contact effects');
    for(const [kind,spec] of Object.entries(value)){
      const message='Invalid material contact effects '+kind;
      check(kind==='rut'||hasKeys(spec,layouts[kind]),message);
      const args=kind==='spray'?[spec.count,spec.speed??2,spec.life??.34,spec.radius??.035]:
        kind==='sound'?[spec.gain??1,spec.interval??.15]:
        kind==='shake'?[spec.strength,spec.life??.16,spec.frequency??18]:[spec];
      const [x,a,b,c]=args;
      check(I.effect(kind,...pair(x),num(a),num(b),num(c),kind!=='spray'||spec.color===undefined||color(spec.color)),message);
    }
  }
  function definition(input,pack){
    check(hasKeys(input,['id','label',...materials(),'sounds','appearance','contactEffects'])&&
      namespaced(input.id,pack)&&input.id.startsWith(pack+'/')&&label(input.label,100),
      'A physical material needs a name within its asset pack and a label');
    for(const key of materials()){
      if(!Object.hasOwn(input,key))continue;
      const value=input[key],fail='Invalid physical material '+input.id+' '+key;
      if(key==='fatigue'||key==='plastic')checkStructural(key,value);
      else if(!layers().includes(key))check(valid(key,'',value,true),fail);
      else{
        check(hasKeys(value,I.subfields(key))&&I.shape(key,Object.keys(value)),fail);
        for(const [field,x] of Object.entries(value))check(valid(key,field,x,true),fail+'.'+field);
      }
    }
    if(Object.hasOwn(input,'sounds'))check(hasKeys(input.sounds,['step','roll','impact','fracture'])&&
      Object.values(input.sounds).every(x=>I.name(units(x,128),false,true)),'Invalid physical material sound cue on '+input.id);
    if(Object.hasOwn(input,'contactEffects'))checkContactEffects(input.contactEffects);
    if(Object.hasOwn(input,'appearance')){
      const x=input.appearance;
      check(hasKeys(x,['dry','wet'])&&ramp(x.dry)&&(!Object.hasOwn(x,'wet')||ramp(x.wet)&&x.dry.length===x.wet.length),
        'Physical material appearance needs equal-length hex color ramps on '+input.id);
    }
    return freeze({...clone(input),label:input.label.trim()});
  }
  function profile(entry,wetness=0){
    check(I.number(num(wetness),0,1),'Material wetness must be between 0 and 1');
    const {material,pack,revision}=entry,{id,label,sounds,appearance,contactEffects}=material;
    const result={id,label,pack,revision,wetness,...(sounds&&{sounds}),...(appearance&&{appearance}),...(contactEffects&&{contactEffects})};
    const rows=materials().filter(key=>Object.hasOwn(material,key)).map(key=>{
      const x=material[key],nested=layers().includes(key);
      return {key,nested,entries:nested?Object.entries(x):[['',x]]};
    });
    const values=I.profile(rows.map(row=>row.entries.map(([,x])=>typeof x==='number'?
      {constant:true,dry:x,wet:x}:{constant:false,dry:+x.dry,wet:+x.wet})),wetness);
    rows.forEach(({key,nested,entries},i)=>{
      result[key]=nested?Object.fromEntries(entries.map(([field],j)=>[field,values[i][j]])):values[i][0];
    });
    return result;
  }
  let environmentKeys,lookKeys;
  const fields=()=>environmentKeys??=I.fields();
  function rendererSettings(source){
    return Object.fromEntries(I.selected(fields().map(k=>source?.[k]!==undefined)).map(k=>[k,source[k]]));
  }
  function settings(source){
    if(!claims(source,[...fields(),'look'])||source.look!==undefined&&!claims(source.look,lookKeys??=I.lookFields()))
      throw new TypeError('Environment settings must use the portable environment or look fields');
    return source;
  }
  function imageReference(ref){
    const has=!!ref&&Object.hasOwn(ref,'asset');
    const code=I.reference(has,has&&claims(ref,['asset','revision'])&&namespaced(ref.asset),
      has&&ref.revision!==undefined,num(ref?.revision));
    if(code===2)throw new TypeError('An environment image reference needs an asset ID and optional positive pack revision');
    return code?ref:null;
  }
  function references(source){
    const bands=source.look?.horizonBands?.bands;
    if(!Array.isArray(bands))return [];
    const refs=bands.map(band=>imageReference(band?.image));
    return I.references(Array.from(refs,Boolean)).map(i=>refs[i]);
  }
  function aesthetic(value){
    if(!claims(value,['description','tags'])||!label(value.description,400)||!Array.isArray(value.tags)||
      value.tags.length>24||!Array.from(value.tags).every(tag=>I.name(units(tag,48),false,false))||!I.unique(value.tags))
      throw new TypeError('An aesthetic needs a description and unique lowercase tags');
    return {description:value.description.trim(),tags:value.tags.slice()};
  }
  function environment(value,pack){
    if(!claims(value,['id','label','settings','aesthetic'])||!namespaced(value.id,pack)||!label(value.label,100))
      throw new TypeError('An environment needs a namespaced ID, label and settings');
    const authored=settings(value.settings);
    if(!Object.keys(authored).length)throw new TypeError('Environment settings cannot be empty');
    references(authored);
    return freeze({id:value.id,label:value.label.trim(),settings:authored,
      ...(value.aesthetic!==undefined&&{aesthetic:aesthetic(value.aesthetic)})});
  }
  function image(value,pack){
    if(!claims(value,['id','width','height','pixels'])||!namespaced(value.id,pack))
      throw new TypeError('An environment image needs a namespaced ID and RGBA data');
    const {id,width,height,pixels}=value;
    const fail=()=>{throw new RangeError('Invalid environment image dimensions or RGBA bytes: '+id)};
    if(!Array.isArray(pixels)||!I.dimensions(num(width),num(height),pixels.length))fail();
    for(let i=0;i<pixels.length;i+=8192){
      const chunk=pixels.slice(i,i+8192);
      if(!I.pixels(Array.from(chunk,(x,j)=>j in chunk?num(x):0)))fail();
    }
    return freeze({id,width,height,pixels});
  }
  function requireImage(catalog,ref){
    const entry=catalog?.getEnvironmentImage(ref.asset);
    const code=I.lookup(!!entry,!!entry&&ref.revision!==undefined,!!entry&&entry.revision===ref.revision);
    if(code===1)throw Error('Unknown environment image: '+ref.asset);
    if(code===2)throw Error('Environment image '+ref.asset+' requires pack revision '+ref.revision+', installed '+entry.revision);
    return entry;
  }
  function resolveImages(source,catalog){
    if(!references(source).length)return {source,images:[]};
    const look=source.look,horizon=look.horizonBands,used=[],ids=new Map();
    const bands=horizon.bands.map(band=>{
      const ref=imageReference(band?.image);
      if(!ref)return band;
      const {image,pack,revision}=requireImage(catalog,ref);
      if(!ids.has(image.id))ids.set(image.id,ids.size);
      used.push({id:image.id,pack,revision});
      return {...band,image:{width:image.width,height:image.height,pixels:image.pixels}};
    });
    const images=I.images(used.map(row=>ids.get(row.id))).map(i=>used[i]);
    return {source:{...source,look:{...look,horizonBands:{...horizon,bands}}},images};
  }
  const terms=value=>value.toLowerCase().split(/[^\p{L}\p{N}]+/u).filter(Boolean);
  function findAesthetics(catalog,query=''){
    if(typeof query!=='string')throw new TypeError('An aesthetic query must be text');
    const rows=catalog.environments;
    const words=rows.map(({environment})=>{
      if(!environment.aesthetic)return null;
      const {id,label,aesthetic:{tags}}=environment;
      return terms([id,label,...tags].join(' '));
    });
    return I.search(terms(query),Array.from(words,row=>row??[]),Array.from(words,Boolean)).map(i=>{
      const {environment:{id,label,aesthetic:{description,tags}},pack,revision}=rows[i];
      return {id,label,description,tags,pack,revision};
    });
  }
  const physicalMaterials={definition,profile,checkStructural,checkContactEffects};
  const environments={definition:environment,image,references,requireImage,findAesthetics,rendererSettings,
    ...environmentBindings(original,{I,num,merge,freeze,claims,namespaced,settings,resolveImages,rendererSettings})};
  for(const [domain,methods] of Object.entries({physicalMaterials,environments}))
    for(const [name,fn] of Object.entries(methods))
      provide('KIT.authoring.'+domain+'.'+name,fn,{partial:['definition','image','bind','apply','findAesthetics'].includes(name)});
  return {physicalMaterials,environments};
}
