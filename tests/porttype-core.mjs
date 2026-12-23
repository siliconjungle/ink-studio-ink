import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/porttype/core.mjs';
import {install} from '../web/porttype.mjs';

const {near,report,random,vec}=suite('print, engraving, stippling and typography');
const get=path=>path.split('.').reduce((v,k)=>v[k],original);
const ports=new Map();
install({ink:key=>{assert.equal(key,'porttype_core');return I;},original:get,provide(path,fn){
  assert.equal(typeof get(path),'function');
  assert.ok(!ports.has(path));
  ports.set(path,fn);
}});
const checked=new Set();
function compare(path,...args){
  const before=get(path)(...args),after=ports.get(path)(...args);
  near(before,after,path);
  checked.add(path);
  return after;
}
function invalid(path,...args){
  let error;
  try{get(path)(...args);}catch(e){error=e;}
  assert.ok(error,path);
  assert.throws(()=>ports.get(path)(...args),e=>e.name===error.name&&e.message===error.message);
}
const rgb=[0.4,0.25,0.81],uv=[-0.67,1.12],pos=[1,2,-3],normal=[2,1,3];
const S=original.ScreenPrint;
const recipes=[true,false,S.preset(),S.preset('cmyk'),{space:'screen',spacing:7},
  {seed:4294967295,lighting:0.4,dotGain:-0.1,exposure:0.7,plates:[
    {channel:'red',shape:'diamond',angle:0.45,blend:'knockout',range:[0.1,0.8],invert:true},
    {channel:'green',shape:'line',gamma:0.5,frequency:2,offset:[1,-2]},
    {channel:'blue',enabled:false}]}];
for(const key of ['ScreenPrint','Engraving.print','KIT.engraving.print']){
  for(const method of ['mark','shade','separate','pack'])assert.equal(ports.get(key+'.'+method),ports.get('ScreenPrint.'+method));
  for(const shape of S.shapes)for(const area of [0,0.3,0.97,1]){
    compare(key+'.mark',shape,0,0,area);
    compare(key+'.mark',shape,-0.71,1.38,area,0.6);
  }
  for(const p of recipes){
    compare(key+'.separate',p,rgb,{light:0.3});
    compare(key+'.shade',p,uv,rgb,{light:0.71,screen:[2,4],footprint:0.005});
    if(p){
      const data=compare(key+'.pack',p);
      assert.deepEqual(data,S.pack(p));
      if(typeof p==='object')assert.equal(data,ports.get(key+'.pack')(S.prepare(p)));
    }
  }
}
for(let i=0;i<32;i++){
  compare('ScreenPrint.mark',S.shapes[i%3],...vec(4,1).slice(0,2),random(),random());
  compare('ScreenPrint.shade',recipes[5],vec(2,30),[random(),random(),random()]);
}
compare('ScreenPrint.separate',undefined,rgb);
compare('ScreenPrint.pack');
invalid('ScreenPrint.pack',false);
invalid('ScreenPrint.mark','unknown',0,0,0);
invalid('ScreenPrint.mark','line',0,0,1,-1);
invalid('ScreenPrint.shade',recipes[4],uv,rgb);
invalid('ScreenPrint.separate',true,new Float32Array(rgb));
invalid('ScreenPrint.separate',true,rgb,{light:2});

for(const key of ['Engraving','KIT.engraving']){
  compare(key+'.light',new Float32Array(normal));
  invalid(key+'.light',[0,0,0]);
  invalid(key+'.light',[0,Infinity,1]);
  compare(key+'.sample',false);
  compare(key+'.shade',false,pos,normal,rgb);
  for(const projection of ['plane','cylinder','sphere','triplanar']){
    const p=original.Engraving.prepare({projection,resolution:32,origin:[0.25,1,0],radius:2});
    compare(key+'.coordinates',p,pos);
    compare(key+'.coordinates',p,new Float32Array(pos));
    compare(key+'.shade',p,pos,normal,rgb);
    compare(key+'.shade',{projection,screenPrint:recipes[5]},pos,normal,rgb,{visibility:0.3,footprint:0.01});
    for(const width of [0,0.031,0.12,1])compare(key+'.sample',p,...uv,0.62,width);
  }
}
invalid('Engraving.sample',true,0,1,NaN);
invalid('Engraving.sample',true,0,1,0,-1);
invalid('Engraving.shade',true,pos,[0,0,0],rgb);

for(const key of ['Typography','KIT.typography']){
  compare(key+'.transform',{matrix:new Float32Array([1,2,3,0,1,0,4,2,1]),position:pos},normal);
  const loops=[[[0,1],[0,1],[3,5]],[[1,2],[3,4],[4,2]]];
  compare(key+'.strokes',loops);
  for(const t of [0,0.4,0.71,1])compare(key+'.strokes',loops,t);
  compare(key+'.strokes',[]);
  invalid(key+'.strokes',loops,2);
}
const palette=original.Stippling.prepare({style:'pointillism',seed:4294967295,palette:['#000000','#ffffff','#ffffff','#ff0000']});
compare('Stippling.hash',pos);
compare('Stippling.paint',true);
for(let i=0;i<40;i++){
  const v=vec(3,1e5);
  compare('Stippling.hash',v,i-10);
  const color=[random()*255,50,90];
  assert.equal(compare('Stippling.paint',palette,color,v),original.Stippling.paint(palette,color,v));
}
const profile={views:[[1,0,0]],zones:[{at:pos,radius:1,strength:0.4}],importance:c=>{
  assert.ok(Object.isFrozen(c)&&Object.isFrozen(c.normal)&&Object.isFrozen(c.position));return 0.6;
}};
compare('Stippling.features',true,{position:pos,normal});
compare('Stippling.features',profile,{position:pos,normal,spacing:1,curvature:0.05,light:0.3});
invalid('Stippling.features',false,{});
invalid('Stippling.features',true,{position:pos,normal:[0,0,0]});
invalid('Stippling.paint',palette,[0,1]);
for(const axis of [normal,[0,1,0],[0,-1,0]]){
  compare('Stippling.measure',true,(x,y,z)=>Math.hypot(x,y,z)-1,pos,axis,0.01);
  compare('Stippling.measure',true,()=>-1,pos,axis,0.1);
}
invalid('Stippling.measure',true,()=>NaN,pos,normal,0.1);
invalid('Stippling.measure',true,null,pos,normal,0.1);
for(const key of ['Typography.flatten','KIT.typography.flatten']){
  const path=[['M',1,1],['L',1,1],['Q',2,20,8,2],['C',7,12,-3,4,1,1],['Z'],
    ['M',2,3],['Q',5,6,2,3],['Z']];
  compare(key,path);
  compare(key,path,0.003);
  compare(key,[]);
  invalid(key,[['M',0,0]]);
  invalid(key,[['L',0,0]]);
  invalid(key,[['M',0,0],['Z']],0);
  invalid(key,[['M',0,0],['C',0,0],['Z']]);
}
const zone='KIT.ascii.zone';
for(const options of [{at:pos,r:2},{at:t=>[t,1,0],grow:1,t0:-1,hold:2,back:3,soft:1,r:5}]){
  const a=get(zone)(options),b=ports.get(zone)(options);
  near(a.soft,b.soft);
  for(const t of [-2,-1,-0.5,0,1,2,3,4,5,6])near(a.at(t),b.at(t),zone);
  checked.add(zone);
}
compare('Engraving.shade',{brushwork:true},pos,normal,rgb);
compare('Engraving.shade',{tone:'hybrid',projection:'sphere',resolution:32},pos,normal,rgb);
compare('Engraving.shade',{tone:'luminance',screenPrint:recipes[4]},pos,normal,rgb,{screen:[2,3]});
const candidates=Array.from({length:80},(_,i)=>({position:vec(3,0.2),normal,group:i%2,detail:random()}));
compare('Stippling.sample',[]);
compare('Stippling.sample',[candidates[0],candidates[0],{...candidates[0],group:3}]);
const result=compare('Stippling.sample',candidates,profile);
assert.ok(result.stats.accepted>12&&result.stats.rejected>0);
assert.ok(Object.isFrozen(result)&&Object.isFrozen(result.marks)&&Object.isFrozen(result.marks[0])&&Object.isFrozen(result.stats));
for(const key of ['maxMarks','maxCandidates','maxChecks'])invalid('Stippling.sample',candidates,{[key]:1});
assert.equal(checked.size,32);
assert.equal(checked.size,ports.size);
report();
