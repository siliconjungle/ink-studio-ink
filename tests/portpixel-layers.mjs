import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as portpixel_layers} from '../build/portpixel/layers.mjs';
import {functions as portpixel_stamp} from '../build/portpixel/stamp.mjs';
import {installLayers} from '../web/portpixel-layers.mjs';
const {near,report}=suite('pixel layer stack');
const api={},ref=original.KIT.pixelLayerStack,seen=new Set();
installLayers({ink:name=>({portpixel_layers,portpixel_stamp})[name],provide(path,fn,{partial}){
  const name=path.split('.').at(-1);assert.equal(partial,false);
  assert.equal(typeof ref[name],'function');api[name]=fn;
}});
function check(name,run){
  let a;
  try{a=run(ref[name],ref);}catch(e){assert.throws(()=>run(api[name],api),{name:e.name,message:e.message});return;}
  const b=run(api[name],api);near(a,b,name,0);seen.add(name);return b;
}
const call=(name,...args)=>check(name,f=>f(...args));
for(const p of [[0,0],[-1000000,1000000],[.5,0],[1,NaN],[1],null])call('validOffset',p);
const layers=[{id:'base'},{id:'light',opacity:.75,clip:'base'},{id:'g',kind:'group'},
  {id:'m',kind:'mask',parent:'g'},{id:'sub',kind:'group',parent:'g',clip:'m'},
  {id:'outside'},{id:'ink',parent:'sub'},{id:'v',parent:'g',clip:'sub'},{id:'r',kind:'reference'}];
for(const list of [layers,[{id:'g',kind:'group',locked:true},{id:'sub',parent:'g'}],[],[{id:'a',parent:'b'}],[{id:'a',offset:[2.2,1]}]]){
  check('prepare',f=>{const {rows,children}=f(list);return {rows:[...rows],children:[...children]};});
}
for(const layer of ['sub','g','base','missing'])call('descendants',api.prepare(layers),layer);
for(const [type,layer] of [['merge-down','light'],['merge-down','base'],['flatten','all'],['flatten-group','g'],
  ['flatten','base'],['flatten-group','sub'],['unknown','g']])call('mergePlan',layers,{type,layer});
call('mergePlan',[{id:'locked',locked:true}],{type:'flatten',layer:'x'});
const colors=[0x010203,0x32ae9e,0xff01a1,0xeeeebb];
const cels={base:{slots:[1,1,2,3,2,3]},light:{slots:[0,-2,null,1,0,3],alpha:[32,112,83,24,255,0]},
  m:{slots:[2,3,2,2,-1,0],alpha:[100,120,0,255,64,38]},ink:{slots:[3,1,1,3,1,-2]},
  outside:{slots:[-1,-1,-2,-1,-1,-1]},v:{slots:[1,2,-2,1,-1,null],celOpacity:158},r:{slots:[0,null,null,null,null,0]}};
for(const blend of ['normal','overlay','add','multiply','screen']){
  for(const references of [false,true]){
    const list=layers.map(r=>['light','g','v'].includes(r.id)?{...r,blend}:r);
    const raster=check('compose',(f,service)=>{
      const trace=[],calls=[];
      const {layerSources,...out}=f(3,2,colors,service.prepare(list),id=>{calls.push(id);return cels[id];},{capture:true,trace,references});
      return {...out,sources:[...layerSources],trace,calls};
    });
    call('image',raster,colors);
    check('bake',f=>{
      const calls=[];const result=f(raster,colors,(...args)=>{calls.push(args);return args[0];},true);
      return {calls,result};
    });
    for(let i=0;i<6;i++)check('inspect',(f,service)=>f(service.prepare(list),colors,id=>{
      const c=cels[id];return {slot:c.slots[i],alpha:c.alpha?.[i],celOpacity:c.celOpacity};
    },{references}));
  }
}
for(const list of [[{id:'base',protect:true},{id:'light'}],[{id:'base',visible:false},{id:'light',clip:'base'}],[{id:'base'}]]){
  check('compose',(f,s)=>f(3,2,colors,s.prepare(list),id=>cels[id]));
}
for(const capture of ['ink','light',true,false]){
  for(const visible of [true,false]){
    const list=layers.map(row=>row.id==='g'?{...row,visible,locked:true,opacity:.4}:row);
    check('compose',(f,s)=>{
      const calls=[],trace=[];
      const {layerSources,...image}=f(3,2,colors,s.prepare(list),id=>{calls.push(id);return cels[id];},{trace,capture});
      return {image,sources:[...layerSources??[]],trace,calls};
    });
  }
}
assert.equal(seen.size,8);
report();
