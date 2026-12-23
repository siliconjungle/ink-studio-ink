import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portauthor/packages.mjs';
import {installPackages} from '../web/portauthor-packs.mjs';

const {near,report}=suite('family selection, catalog edits, look bindings and bundle dependencies');
const A=original.KIT.authoring,api={},covered=new Set();
function compare(label,fn,expected){
  let left;
  try{left=expected();}
  catch(error){assert.throws(fn,{name:error.name,message:error.message},label);return;}
  const right=fn();
  near(left,right,label,0);
  assert.deepEqual(left,right,label);
  assert.equal(Object.isFrozen(left),Object.isFrozen(right),label);
  covered.add(label);
  return right;
}
function catalogSummary(catalog){
  const {packs,families,looks,materials,environments,environmentImages}=catalog;
  return {packs,families,looks,materials,environments,environmentImages,
    image:catalog.getEnvironmentImage('sky/sun'),material:catalog.getMaterial('city/stone'),
    look:catalog.getLook('city/cold'),env:catalog.getEnvironment('city/dawn'),
    family:catalog.get('city/lamp'),owner:catalog.owner('city/lamp')};
}
const installed=installPackages(I,key=>original[key],(path,fn,{partial})=>{
  const [,,domain,name]=path.split('.'),ref=name?A[domain][name]:A[domain];
  assert.equal(fn.length,ref.length,path);
  assert.equal(partial,name!=='override');
  const wrap=(method,args)=>name==='create'?catalogSummary(method(...args)):name?method(...args):method(...args).export();
  (api[domain]??={})[name??'build']=(...args)=>compare(path,()=>wrap(fn,args),()=>wrap(ref,args));
},A.data,A);
const {assetPacks:P,looks:L}=api;
const family=id=>({id,kind:'lamp',version:1,bounds:{min:[-1,0,-1],max:[1,3,1]},tags:['street'],
  requiredSockets:['hook'],sockets:{hook:{p:[0,2,0],dir:[0,1,0]}},
  variants:[{id:'broken',weight:0,recipe:{type:'mesh'}},{id:'blue',weight:2,recipe:{type:'box'}},
    {id:'amber',recipe:{type:'cylinder'}}]});
const lamps=['base/lamp','city/lamp','winter/lamp'].map(family);
const initial={format:'ink-studio/asset-families',version:1,families:lamps};
api.assets.build();api.assets.build(JSON.stringify(initial));
for(const patch of [{version:0},{bounds:{min:[1,2,3],max:[0,0,0]}},{sockets:{}},{sockets:{hook:{p:[0,0,0],dir:[0,0,0]}}},
  {variants:[]},{variants:[lamps[0].variants[0]]},{variants:[null]},{variants:[...lamps[0].variants,lamps[0].variants[1]]}])
  api.assets.build({...initial,families:[{...lamps[0],...patch}]});
const registries=[A.assets(initial),installed.assets(initial)];
const both=(name,...args)=>compare(name,()=>registries[1][name](...args),()=>registries[0][name](...args));
both('get','missing');both('list',{tag:'street'});both('compatible','base/lamp','city/lamp');
for(let i=0;i<50;i++)both('choose','city/lamp','district-'+i,i*97);
both('choose','city/lamp','door',32,'amber');both('choose','city/lamp','door',1,'missing');
both('load',{...initial,families:[family('extra/lamp'),{...lamps[1],label:'bad'}]});
assert.equal(both('get','extra/lamp'),null);
const map={'base/lamp':'city/lamp','city/lamp':'winter/lamp'};
for(const replacements of [map,{...map,'winter/lamp':'base/lamp'},{'base/lamp':'bad'},false,'bad'])
  both('resolve',{environment:{assetReplacements:replacements}},'base/lamp');
function replace(reg,pending=false){
  const log=[],doc={pending:()=>pending,snapshot:()=>({environment:{}}),
    transact(label,fn){log.push(label);return fn()},setEnvironment(value){log.push(value)}};
  reg.replace(doc,'base/lamp','city/lamp');
  return log;
}
for(const pending of [true,false])assert.deepEqual(...registries.map(r=>replace(r,pending)));
const appearance={id:'city/cold',label:' Blue hour ',params:{mix:.4},
  stack:{name:'Twilight',steps:[],amount:{$param:'mix'}},palette:{palette:['#102030','#334455']}};
const definition=L.definition(appearance,'city');
assert.equal(definition.label,'Blue hour');
for(const patch of [{id:'bad'},{params:{'bad name':5}},{params:{}},{order:Infinity},{palette:{bad:1}},{bad:true}])
  L.definition({...appearance,...patch},'city');
const env={id:'city/dawn',label:'Dawn',settings:{skyEnvironment:false,look:{horizonBands:{
  camera:{yaw:[0,360],pitch:[-70,70]},bands:[{id:'east',radius:15,height:[-2,4],image:{asset:'sky/sun',revision:1}}]}}}};
const pack=(id,contents)=>({id,format:'ink-studio/asset-pack',version:1,revision:1,title:' '+id+' ',...contents});
const city=pack('city',{families:[lamps[1]],replacements:{'base/lamp':'city/lamp'},looks:[appearance],
  materials:[{id:'city/stone',label:'Stone',friction:{dry:1,wet:.5}}],environments:[env]});
const sky=pack('sky',{environmentImages:[{id:'sky/sun',width:1,height:1,pixels:[255,192,128,255]}]});
const base=pack('base',{families:[lamps[0]]});
const winter=pack('winter',{families:[lamps[2]],replacements:{'city/lamp':'winter/lamp'}});
const packs=[winter,base,sky,city];
const parsed=P.manifest(JSON.stringify(city));
assert.equal(parsed.title,'city');
assert.equal(installed.assetPacks.manifest(parsed),parsed);
for(const patch of [{revision:0},{version:2},{id:'UPPER'},{looks:[appearance,appearance]},{replacements:{'base/lamp':'unknown'}},
  {families:[lamps[0]]},{materials:[city.materials[0],city.materials[0]]}])P.manifest({...city,...patch});
P.manifest(pack('empty',{}));
assert.deepEqual(P.bundle(packs,['winter']).packs.map(x=>x.id),['winter','base','sky','city']);
P.bundle(packs);P.bundle(packs,[]);P.bundle([city],['city']);P.bundle([base,city],['base']);
P.bundle([...packs,city]);P.bundle(packs,['base','base']);P.bundle(packs,['bad']);
P.bundle([city,{...sky,revision:2}]);
const revised=P.reviseFamily(city,'city/lamp',{label:'Lantern'});
assert.equal(revised.families[0].version,2);
P.reviseFamily(city,'city/lamp',{tags:['street']});P.reviseFamily(city,'city/lamp',{kind:'no'});
P.reviseLook(city,appearance.id,{label:'Winter'});P.reviseLook(city,appearance.id,{id:'wrong'});
P.reviseEnvironment(city,env.id,{label:'Twilight'});P.reviseEnvironment(city,env.id,{extra:0});
P.merge([base,city,{...sky,revision:3}],P.bundle([revised,base,sky,winter]));
P.merge(packs,{...city,title:'changed'});P.merge([],JSON.stringify(base));
P.create();P.create({packs});P.create({packs:[city]});
const catalogs=[A.assetPacks.create({packs}),installed.assetPacks.create({packs})];
function compile(c,ids){
  const active=c.compile(ids);
  return {missing:active.missing,map:active.replacements,lamp:active.resolve('base/lamp'),
    choice:active.choose('base/lamp','porch',123,'missing'),absent:active.choose('absent')};
}
for(const ids of [undefined,['city','winter','absent'],['winter'],['city','city'],['Invalid']])
  compare('compile',()=>compile(catalogs[1],ids),()=>compile(catalogs[0],ids));
const catalog=catalogs[0],binding={asset:appearance.id,strength:.7,params:{mix:.8}};
for(const value of [false,undefined,appearance.id,binding,{...binding,revision:2},{...binding,params:{other:1}},
  {...binding,params:{mix:false}},{...binding,strength:2},{...binding,palette:false}])L.bind(value,catalog);
for(const value of [false,undefined,'other/id',null,2,{params:{mix:.1}},{inputs:{params:{c:1}}},{asset:'other/id'}])
  L.override({...binding,inputs:{params:{a:1}}},value);
L.override('city/cold',{params:{mix:.3}});
L.scene({asset:binding},catalog);L.scene({asset:{...binding,stage:'lit'}},catalog);
L.scene({renderStages:[{asset:binding,stage:'lit'}]},catalog);L.scene({targets:'wrong'},catalog);
L.material({color:0x123456},binding,catalog);L.material({},false,catalog);
const finding={id:'city/amber',label:'Amber',palette:{reference:{source:'rgb',swatches:[
  {color:'#003355',pixels:50},{color:'#222222',includedPixels:0},{color:[1,.5,0],pixels:10}]}}};
const saved=L.paletteFinding(finding);
assert.equal(saved.palette.palette.length,2);
L.paletteFinding({...finding,palette:{...finding.palette,indices:[1,1]}});
L.paletteFinding({...finding,palette:[]});
P.savePaletteLook(finding);P.savePaletteLook(finding,city);P.savePaletteLook({...finding,id:appearance.id},city);
const entity=(id,patch={})=>({id,seed:1,type:'box',parent:null,anchor:null,styleRef:null,parameters:{},overrides:{},...patch});
const doc={format:'ink-studio/authoring',version:1,id:'square',seed:1,nextId:6,
  styles:{default:{finish:'matte'},wood:{grain:.2,roughness:.8},paint:{roughness:.5},sign:{extends:'paint',border:1}},
  environment:{styleRef:'default'},entities:{
    base:entity('base',{styleRef:'wood'}),roof:entity('roof',{styleRef:'paint',parent:'base'}),
    post:entity('post',{styleRef:'sign',parent:'base',appearance:{border:3}}),
    flag:entity('flag',{anchor:{host:'roof',surface:'front',uv:[.2,.4]},parent:'post',appearance:{roughness:.1}})
  }};
const resolved=api.styles.resolve(doc,'flag');
assert.equal(resolved.roughness,.1);
assert.equal(resolved.border,3);
api.styles.resolve({snapshot:()=>doc},'post');
api.styles.resolve(doc,'missing');api.styles.resolve(doc);
const palette={palette:[{$param:'sky'},'#223344'],reserved:[{$param:'accent'}]};
const nested=L.definition({id:'city/nested',label:'Nested',palette,params:{sky:'#111111',accent:'#123456'}},'city');
const bound=L.bind(nested.id,{getLook:()=>({look:nested,revision:1})});
assert.deepEqual(bound.palette.palette,['#111111','#223344']);
L.definition({...nested,params:{}},'city');
assert.equal([...covered].filter(k=>k.startsWith('KIT.')).length,16);
report();
