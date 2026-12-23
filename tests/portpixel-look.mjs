import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portpixel/look.mjs';
import {functions as G} from '../build/portpixel/grade.mjs';
import {installLook} from '../web/portpixel-look.mjs';

const {near,report,random,number,vec}=suite('pixel look');
const lookup=path=>path.split('.').reduce((a,b)=>a[b],original);
const api=new Map();
installLook({ink:name=>({portpixel_look:I,portpixel_grade:G})[name],original:lookup,
  provide(path,fn){assert.equal(typeof lookup(path),'function');assert.ok(!api.has(path));api.set(path,fn);}});
const used=new Set();
function compare(name,args,invoke=(f,a)=>f(...a)){
  const path=(name.startsWith('look.')?'PixelLook.'+name.slice(5):'KIT.pixel.'+name);
  const ref=lookup(path),fn=api.get(path);
  let value;
  try{value=invoke(ref,args);}catch(e){
    assert.throws(()=>invoke(fn,args),{name:e.name,message:e.message});return;
  }
  near(value,invoke(fn,args),name,0);
  used.add(path);
}
const test=(name,...args)=>compare(name,args);
for(let i=0;i<70;i++){
  const x=Math.floor(number(1e5)),y=Math.floor(number(50)),z=Math.floor(number(20)),l=i%7-2,s=i*987654321;
  test('nest.atom2',x,z,l,s);test('nest.atom3',x,y,z,l,s);
  test('nest.shown2',x,z,l,random(),s);test('nest.shown3',x,y,z,l,random(),s);
  test('worley',...vec(3,15),number(2),s);
  test('unfold',number(2),number(2));
  test('anchorKeep',{detail:i},random());
  test('look.bayerRank',x,y);
  test('look.nearest',vec(),[vec(),vec(),vec()],!!(i%2));
  test('look.ink',vec());
  test('look.gradePalette',vec(10,2));
}
const view=original.KIT.pixel.VIEW,fp=view.fp;
try{
  for(const size of [0,.002,.1,3]){
    view.fp=size;
    for(const value of [0,-1,1,.027,1e-8,Infinity,NaN])test('nest.nestL',value);
  }
}finally{view.fp=fp;}
test('worley',0,1,2,0);test('worley',3,4,5,1);
test('unfold',9,0);test('unfold',0,0);test('anchorKeep',{},0);
for(const o of [{r:[3,2,1]},{r:[],other:true}]){
  compare('plain',[o],(fn,args)=>{
    const {tex,...rest}=fn(...args);
    return [rest,...[-1,0,.33,.75,1,2].flatMap(t=>[tex(1,2,3,4,t),tex(1,2,3,4,t,0,0,0,0,[9,8])])];
  });
}
const pal=[0,0xffffff,0x808080,0x080808,0xff0000,0x0000ff,0x00ff00,...Array.from({length:256},()=>Math.floor(random()*2**24))];
test('grade',pal);test('grade',Uint32Array.from(pal),{cool:.8,warm:0,hueCool:10,hueWarm:330,sat:.6,contrast:.9,keep:[0,3,6]});
test('look.nearest',[0,0,0],[],true);test('look.nearest',[1,1,1],[[1,1,1],[1,1,1]]);
test('look.ink',Float32Array.of(.01,.02,.03));test('look.ink',Uint8Array.of(255,44,0));
const colors=Uint32Array.of(0,0xffffff,0,0x789abc),roles={leaf:[0,2,3,1],'leaf.tip':[1],bad:[4]};
for(const name of [0,4,-1,NaN,'leaf','leaf.shadow','leaf.midtone','leaf.highlight','leaf.2','leaf.02','leaf.tip','bad','#000000','#789ABC','#123456','',null]){
  compare('look.paletteSelector',[colors,roles],(f,args)=>f(...args)(name));
  test('look.roleColor',name,colors,roles);
}
test('look.bindRoles',colors,roles,{dark:'leaf.shadow',bright:'leaf.tip',copy:'leaf'});
test('look.bindRoles',colors,roles);test('look.bindRoles',colors,roles,{'#bad':0});
const tone={width:2,height:2,cutoff:.1,palette:[0,1,2],thresholds:[.25,.5,.75,.9],pattern:'bayer',stops:[[0],[.3],[1]]};
for(const amount of [0,.8])for(const rgb of [[0,0,0],[.3,.2,.1],[.8,.9,.6],[1,1,1]]){
  compare('look.toneIndex',[{...tone,amount},...rgb,-3,4],(fn,args)=>{
    const trace={};return [fn(...args,trace),trace,fn(...args)];
  });
}
assert.equal(used.size,api.size);
report();
