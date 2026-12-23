import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portauthor/catalog.mjs';
import {installCatalog} from '../web/portauthor-catalog.mjs';

const {near,report}=suite('authoring physical materials and environment catalog');
const A=original.KIT.authoring,api={},covered=new Set();
installCatalog(I,key=>original[key],(path,fn,{partial})=>{
  const [,,domain,name]=path.split('.'),ref=A[domain][name];
  assert.equal(fn.length,ref.length,path);
  assert.equal(partial,['definition','image','bind','apply','findAesthetics'].includes(name));
  (api[domain]??={})[name]=(...args)=>{
    let expected;
    try{expected=ref(...args)}
    catch(e){
      assert.throws(()=>fn(...args),{name:e.name,message:e.message},path);
      return;
    }
    const actual=fn(...args);
    near(expected,actual,path,0);
    assert.equal(Object.isFrozen(actual),Object.isFrozen(expected));
    covered.add(path);
    return actual;
  };
},A.data);
const {physicalMaterials:M,environments:E}=api;
const wet={dry:.2,wet:.85},fatigue={endurance:wet,life:10000,exponent:2};
const plastic={yield:wet,creep:1,limit:3};
const contactEffects={rut:wet,spray:{count:wet,color:'#9cB376'},sound:{},shake:{strength:wet}};
const raw={id:'terrain/loam',label:'  Loam ',friction:wet,permeability:3,dryingRate:1,density:1200,damping:3,
  intrinsicPermeability:1e-7,elastic:{youngModulus:1e8,poissonRatio:-.25},thermal:{heatCapacity:100,conductance:wet,expansion:-.3},
  fracture:{energy:wet,parts:4},erosion:{threshold:wet,rate:5},fatigue,plastic,contactEffects,
  sounds:{step:'earth/soft-2.5'},appearance:{dry:['#8b6434'],wet:['#472305']}};
const material=M.definition(raw,'terrain');
assert.notEqual(material.thermal,raw.thermal);
const entry={material,pack:'terrain',revision:5};
for(const amount of [undefined,0,.3,.99,1,1.1,-1,NaN,'0'])M.profile(entry,amount);
assert.equal(M.profile(entry).sounds,material.sounds);
for(const change of [{friction:5},{dryingRate:Infinity},{density:1e-13},{label:' '},{fracture:{energy:1,parts:2.5}},
  {elastic:{poissonRatio:.5}},{thermal:{heatCapacity:3}},{thermal:{specificHeat:2}},{sounds:{step:'👣'}},
  {plastic:{yield:1}},{appearance:{dry:['#aaaaaa'],wet:[]}},{id:'wrong/a'},null])
  M.definition(change?{...raw,...change}:null,'terrain');
for(const x of [contactEffects,{},null,{spray:{count:5,radius:2}},{sound:{gain:5}},{shake:{}},{rut:'bad'},{extra:1}])M.checkContactEffects(x);
for(const x of [true,false,undefined])for(const [k,v] of Object.entries({fatigue,plastic,elastic:{}}))M.checkStructural(k,v,x);
const image={id:'terrain/sun',width:1,height:1,pixels:[255,240,110,255]};
const img=E.image(image,'terrain');
assert.equal(img.pixels,image.pixels);
for(const change of [{pixels:[2,3,4,256]},{pixels:[2,3,'4',5]},{width:1.25},{height:0},{id:'a/b/c'},{extra:true}])
  E.image({...image,...change});
const ref={asset:img.id,revision:2};
const horizon=images=>({look:{horizonBands:{bands:images.map(image=>({image}))}}});
assert.equal(E.references(horizon([null,image,ref,ref]))[1],ref);
for(const bad of [{asset:'A/B'},{...ref,revision:0},{...ref,extra:0}])E.references(horizon([ref,bad]));
E.references({});
const preset={id:'terrain/dawn',label:' Frühlicht 🌅 ',settings:{skyEnvironment:false,skyReflections:'scene'},
  aesthetic:{description:' Golden mist ',tags:['mist','sun-light']}};
const environment=E.definition(preset,'terrain');
for(const change of [{settings:{}},{settings:{bad:1}},{settings:{look:{bad:2}}},{aesthetic:{description:'ok',tags:['same','same']}},
  {aesthetic:{description:'ok',tags:['X']}},{id:'no-slash'},{settings:horizon([ref])}])E.definition({...preset,...change});
const item={environment,pack:'terrain',revision:4},sun={image:img,pack:'terrain',revision:2};
const catalog={environments:[item,{environment:{id:'other/no-tags'}}],
  getEnvironment:id=>id===environment.id?item:null,getEnvironmentImage:id=>id===img.id?sun:null};
for(const q of [undefined,'Frühlicht','SUN LIGHT terrain','mist','golden',3])E.findAesthetics(catalog,q);
assert.equal(E.requireImage(catalog,ref),sun);
E.requireImage(catalog,{...ref,revision:1});E.requireImage(undefined,ref);
E.rendererSettings({...preset.settings,look:{},precipitation:false,sceneExposure:null,asset:'unknown'});
E.rendererSettings();
for(const binding of [undefined,false,environment.id,{asset:environment.id,revision:4,overrides:{skyReflections:'material'}},
  {asset:environment.id,revision:3},'terrain/missing',{asset:environment.id,overrides:{skyReflections:true}}]){
  E.bind(binding,catalog);
  E.apply({id:'valley',look:false},binding,catalog);
}
assert.equal(E.bind(environment.id,catalog).id,environment.id);
const reads=[];
const skyline={...catalog,getEnvironmentImage(id){reads.push(id);return sun}};
const bands=['east','west'].map((id,i)=>({id,image:ref,radius:30+i,height:[-2,7]}));
const binding={asset:environment.id,overrides:{look:{horizonBands:{camera:{yaw:[0,360],pitch:[-60,60]},bands}}}};
const bound=E.bind(binding,skyline);
assert.deepEqual(bound.images,[{id:img.id,pack:'terrain',revision:2}]);
assert.deepEqual(reads,Array(4).fill(img.id));
E.apply({id:'village',skyReflections:'material'},binding,skyline);
assert.deepEqual(reads,Array(8).fill(img.id));
assert.equal(covered.size,12);
report();
