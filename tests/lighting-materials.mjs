import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/lighting/materials.mjs';
import {installMaterials} from '../web/lighting-materials.mjs';

const {near,calls,random,vec,report}=suite('Material controls, optical rows and PBR projection');
const load=path=>path.split('.').reduce((o,k)=>o[k],original);
const methods=new Map();
installMaterials({load,provide(path,fn,options={}){
  assert.equal(typeof load(path),'function',path);
  assert.ok(!methods.has(path));
  assert.equal(!!options.partial,/\.(resolve|inspect|update)$/.test(path));
  methods.set(path,fn);
}},I);
const branch=root=>Object.fromEntries([...methods].filter(([k])=>k.startsWith(root+'.')).map(([k,v])=>[k.slice(root.length+1),v]));
const before=original.MaterialControls,after=branch('KIT.material'),check=calls(before,after);
for(const [key,fn] of Object.entries(after))assert.equal(branch('MaterialControls')[key],fn);
const normalized=check('describe',{roughness:[0,.3],color:'#123456',coating:{color:[1,0,.5]}});
for(const obj of [normalized,normalized.roughness,normalized.color,normalized.coating,normalized.coating.color])assert.ok(Object.isFrozen(obj));
assert.equal(after.describe(normalized),normalized);
const ramp=[3,2,0];
assert.equal(check('apply',ramp,normalized).r,ramp);
const plain={r:ramp};
assert.equal(check('resolve',plain),plain);
for(const input of [null,[],{extra:0},{roughness:[1]},{ior:NaN},{ior:'1'},{thickness:0},
  {coating:null},{coating:{color:'#fff'}},{color:[0,-1,0]},{absorption:33},{transmission:Infinity}]){
  assert.throws(()=>before.describe(input),expected=>{
    assert.throws(()=>after.describe(input),{name:expected.name,message:expected.message});
    return true;
  });
}
for(const controls of [{},{ior:1,roughness:0},{metalness:1,transmission:1,coating:false},
  ...Array.from({length:32},()=>({roughness:[random(),random()],metalness:random(),ior:1+random()*3,
    absorption:32*random(),transmission:random(),coating:{weight:random(),roughness:random(),ior:1+random()*3}}))]){
  check('inspect',controls);
  for(const [packed,entry] of [[true,0x80ff23],[false,0x8061cf],[true,[0,90,255]],[false,[1,.25,0]]]){
    const options={packed,palette:[entry]};
    const input={r:ramp,controls,top:{controls:{color:'#9c0088'}},
      surface:{layers:{'control-reflection':{power:3}}},model:{extra:true}};
    const mapped=check('resolve',input,options);
    check('inspect',input,options);
    near(before.resolve(before.resolve(input,options),options),after.resolve(mapped,options),'repeated resolve');
  }
}
function world(api){
  const count=514,surfaceData=new Float32Array(count*8);
  surfaceData[0]=surfaceData[513*8]=1;
  return {count,surfaces:[{settings:api.resolve({controls:{coating:{ior:2}},albedo:'#113344'}).surface}],
    data:new Float32Array(count*16),surfaceData,anim:{rows:new Uint8Array(2)}};
}
const a=world(before),b=world(after);
for(const [patch,options] of [[{transmission:.8,absorption:2,coating:{weight:.3}}],[{metalness:1}],[{roughness:1},{replace:true}]]){
  near(before.update(a,1,patch,options),after.update(b,1,patch,options),'update');
  near(a,b,'world');
}
assert.throws(()=>after.update(b,0,{}),TypeError);
b.surfaceData.fill(0);
assert.throws(()=>after.update(b,1,{}),RangeError);
assert.equal(b.materialRevision,3);

const pbr=calls(original.KIT.pbr,branch('KIT.pbr'));
const projection={id:0,origin:[1,2,3],u:[1,0,0],v:[0,1,0],normal:[0,0,1],
  reach:.25,weight:.75,feather:.2,roughness:.1,metalness:.75};
const plan={materials:[{roughness:-1,metalness:.2},{roughness:.3,metalness:-1}],
  projections:[projection,{...projection,id:2,feather:0,roughness:-1,metalness:1}]};
for(const id of [0,1,2,3])for(const x of [.999,1,1.1,1.5,2,2.001])for(const z of [2.749,2.75,3,3.25,3.251])
  pbr('finish',plan,id,[x,2.3,z],.8,.15);
pbr('finish',plan,1,[1.2,2.5,3]);
pbr('finish',{...plan,projections:[{...projection,origin:[1.01,2.03,3]}]},1,new Float32Array([1.1,2.5,3]));
for(let i=0;i<20;i++){
  pbr('footprint',...vec(2,120),random()*5,(x,y)=>[x,y]);
  pbr('restPoint',[vec(4),vec(4),vec(4)],vec());
}
report();
