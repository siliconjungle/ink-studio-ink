import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/porttype/core.mjs';
import {installCore as install,install as registerAll} from '../web/porttype.mjs';

const {near,report,random,vec}=suite('print, engraving, stippling and typography');
const get=path=>path.split('.').reduce((v,k)=>v[k],original);
const ports=new Map(),partial=new Set();
install({ink:key=>{assert.equal(key,'porttype_core');return I;},original:get,load:get,provide(path,fn,options){
  if(options?.partial)partial.add(path);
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
for(const key of ['ScreenPrint','Engraving.print','KIT.engraving.print','KIT.screenPrint']){
  for(const method of ['mark','shade','separate','pack','prepare','preset'])assert.equal(ports.get(key+'.'+method),ports.get('ScreenPrint.'+method));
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
      if(typeof p==='object')assert.equal(data,ports.get(key+'.pack')(ports.get(key+'.prepare')(p)));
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
  const painted=compare('Stippling.paint',palette,color,v);
  assert.equal(ports.get('Stippling.prepare')(palette).palette.indexOf(painted),
    palette.palette.indexOf(original.Stippling.paint(palette,color,v)));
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
for(const key of ['ScreenPrint','Engraving.print','KIT.engraving.print','KIT.screenPrint']){
  compare(key+'.prepare');
  compare(key+'.prepare',false);
  compare(key+'.prepare','cmyk');
  const p=compare(key+'.prepare',recipes[5]);
  assert.ok(Object.isFrozen(p)&&Object.isFrozen(p.plates[0].range));
  assert.equal(p,ports.get(key+'.prepare')(p));
  assert.equal(p,ports.get(key+'.prepare')(recipes[5]));
  compare(key+'.preset');
  compare(key+'.preset','mono',{spacing:3});
  invalid(key+'.preset','not-a-recipe');
  invalid(key+'.prepare',{plates:[{range:[0,0]}]});
  invalid(key+'.prepare',{plates:[{id:'a'},{id:'a'}]});
}
compare('Stippling.prepare');
compare('Stippling.prepare',true);
const preparedProfile=compare('Stippling.prepare',profile);
assert.equal(ports.get('Stippling.prepare')(profile),preparedProfile);
assert.equal(ports.get('Stippling.prepare')(preparedProfile),preparedProfile);
invalid('Stippling.prepare',{light:[0,0,0]});
invalid('Stippling.prepare',{density:10});
for(const key of ['Engraving','KIT.engraving']){
  compare(key+'.prepare');
  compare(key+'.prepare','woodcut');
  const opts={resolution:32,along:[0.4,0.5,0.6],across:[1,1,0],screenPrint:'mono'};
  const prepared=compare(key+'.prepare',opts);
  assert.equal(prepared,ports.get(key+'.prepare')(opts));
  assert.equal(prepared,ports.get(key+'.prepare')(prepared));
  invalid(key+'.prepare',{along:[0,1,0]});
  invalid(key+'.prepare',{brushwork:true,screenPrint:true});
  invalid(key+'.maps',false);
  for(const style of original.Engraving.styles){
    const def={resolution:32,style,seed:128};
    const maps=ports.get(key+'.maps')(def);
    assert.deepEqual(maps,get(key+'.maps')(def));
    assert.equal(maps,ports.get(key+'.maps')({...def,scale:2}));
    checked.add(key+'.maps');
  }
}
for(const direction of ['axis','contour','curvature']){
  const def={brushwork:{direction,axis:[1,2,3],probe:0.2},seed:2999};
  compare('Engraving.prepare',def);
  for(let i=0;i<12;i++)compare('Engraving.shade',def,vec(3,2),normal,rgb,
    {footprint:i*0.03,restTangent:i%2?vec():undefined});
}
function world(){
  const data=new Float32Array(16*6),normals=new Float32Array(18),curveStations=new Float32Array(42);
  for(let i=0;i<6;i++){
    data.set([i,1,2,1],16*i);
    normals.set([1,i,3],3*i);
  }
  data[11]=32;
  data[27]=16;
  normals.fill(0,15);
  data.set([1,1,0,-161291.375],92);
  curveStations.set([1,0,0],39);
  return {count:6,data,renderMetadata:{normals},curveStations};
}
function mutate(key,a,b,...args){
  near(get(key)(a,...args),ports.get(key)(b,...args),key);
  assert.deepEqual(b,a);
  checked.add(key);
}
for(const prefix of ['Engraving','KIT.engraving']){
  const key=prefix+'.';
  const layout=compare(key+'layout',3,[true],new Uint16Array([1,0]),new Float32Array(6),new Float32Array(12));
  const w={count:3,engraving:layout};
  assert.ok(Object.isFrozen(layout));
  invalid(key+'layout',0,[],new Uint16Array(1),new Float32Array(3),new Float32Array(6));
  invalid(key+'layout',1,[],new Uint16Array([1]),new Float32Array(3),new Float32Array(6));
  compare(key+'validate',w);
  compare(key+'validate',{});
  invalid(key+'validate',{count:1,engraving:layout});
  compare(key+'subset',w,[2,1,0,0]);
  invalid(key+'subset',w,[-1]);
  compare(key+'join',[{count:2},w,w]);
  compare(key+'join',[]);
  const a=world(),b=world();
  mutate(key+'bindMany',a,b,[['all',{brushwork:{direction:'contour'}}],[[1,2],true]]);
  mutate(key+'bind',a,b,[1,4],false);
  mutate(key+'update',a,b,1,'hatching');
  invalid(key+'update',a,0,true);
  invalid(key+'bind',a,[6],true);
  invalid(key+'bindMany',{},[]);
}
const chart={chart:{projection:'cylinder'},spacing:0.6};
compare('KIT.screenPrint.chart',chart);
compare('KIT.screenPrint.chart',false);
compare('KIT.screenPrint.chart','mono');
invalid('KIT.screenPrint.chart',{chart:{bogus:true}});
const wa=world(),wb=world();
mutate('KIT.screenPrint.bind',wa,wb,'all',chart);
mutate('KIT.screenPrint.update',wa,wb,1,{spacing:0.4,chart:{radius:2}});
invalid('KIT.screenPrint.update',wa,2,{});
const font=original.Typography.font({unitsPerEm:10,ascender:8,descender:-2,lineGap:1,
  glyphs:{A:{advance:7,commands:[['M',0,0],['Q',4,12,6,0],['L',3,1],['Z']]},
    '?':{advance:2},' ':{advance:3}},kerning:{'A,A':-0.4}});
const text='AA \tA\r\n😀';
const options={align:'center',tracking:0.13,size:4};
const run=compare('Typography.layout',text,font,options);
compare('KIT.typography.layout',text,{font,...options});
compare('KIT.typography.layout','Ab');
compare('Typography.layout','',font);
invalid('Typography.layout','a',{});
invalid('KIT.typography.layout','a',{font,align:'bad'});
for(const key of ['Typography.','KIT.typography.']){
  const loops=compare(key+'outline',font,'A');
  assert.equal(loops,ports.get(key+'outline')(font,'A'));
  assert.ok(Object.isFrozen(loops[0][0]));
  invalid(key+'outline',{},'a');
  compare(key+'raster',font,' ');
  for(const samples of [1,2,4])compare(key+'raster',font,'A',{samples,color:0x6f2aa0,pixelsPerEm:16});
  invalid(key+'raster',font,'A',{samples:3});
  compare(key+'pose',run);
  const curve={length:4,frame:d=>({p:new Float32Array([d,0,1]),T:[1,0,0],N:[0,1,0],B:[0,0,1]})};
  for(const wrap of [true,false])compare(key+'pose',run,0.5,{path:curve,offset:-1,wrap,fit:true,
    scale:1.7,position:pos,rotation:[0.4,0.2,-0.2],scramble:{seed:5,chars:'A?😀'},
    writeOn:{reverse:true,stagger:0.1},transform:g=>({position:[0,g.index,1],rotation:[1,0,2],scale:[2,3,4],opacity:0.2})});
  invalid(key+'pose',run,0,{transform:()=>({scale:-1})});
  invalid(key+'pose',{});
  const bits=new Map([['A',new Uint8Array([1,1,0,1,0,1,1,1,1])]]);
  const args=[bits,{width:3,height:3,baseline:2}];
  const f=get(key+'bitmapFont')(...args),g=ports.get(key+'bitmapFont')(...args);
  for(const ch of ['A','?']){
    near(f.glyph(ch),g.glyph(ch));
    near(f.has(ch),g.has(ch));
    near(original.Typography.raster(f,ch),ports.get(key+'raster')(g,ch));
  }
  // Exhaust all 3x3 masks including islands, shared corners and holes.
  for(let mask=0;mask<512;mask++){
    const ch=String.fromCodePoint(0xe000+mask);
    bits.set(ch,Array.from({length:9},(_,i)=>mask>>i&1));
    near(f.glyph(ch),g.glyph(ch));
  }
  checked.add(key+'bitmapFont');
  invalid(key+'bitmapFont',{});
}
const dependencies=new Set(['KIT.screenPrint.bind','Stippling.sample']);
for(const key of ['Engraving','KIT.engraving'])for(const name of ['bind','bindMany','join','shade'])dependencies.add(key+'.'+name);
for(const key of ['Typography','KIT.typography'])
  for(const name of ['layout','pose','raster','outline','bitmapFont'])dependencies.add(key+'.'+name);
assert.deepEqual(partial,dependencies);
assert.equal(checked.size,76);
assert.equal(checked.size,ports.size);
// Check the whole prefix for collisions without starting the Studio bridge or
// loading the other compiled modules. Each module has its own parity suite.
const paths=new Map(),modules=new Set();
registerAll({ink:name=>{modules.add(name);return name==='porttype_core'?I:{};},original:get,load:get,
  provide(path,fn,options={}){
    assert.equal(typeof get(path),'function',path);
    assert.equal(typeof fn,'function',path);
    assert.ok(!paths.has(path),path);
    paths.set(path,!!options.partial);
  }});
assert.equal(paths.size,100);
assert.equal([...paths.values()].filter(Boolean).length,38);
assert.deepEqual(modules,new Set(['porttype_core','porttype_font','porttype_geometry','porttype_grid','porttype_ascii']));
compare('Typography.strokes',[[new Float32Array([1,2]),new Float32Array([2,3]),new Float32Array([3,4])]],0.65);
compare('ScreenPrint.prepare',{plates:[{order:2},{order:-1},{order:-1}]});
invalid('ScreenPrint.shade',{spacing:.001},[1,2],rgb,{footprint:1e6});
const mixed=[[new Uint16Array([0,0]),new Float32Array([0,0]),[2.5,3],new Int16Array([4,5])]];
for(const progress of [0,.21,.67,1])compare('Typography.strokes',mixed,progress);
invalid('Typography.strokes',[[],[[1,1],[1,2]]]);
for(const align of ['left','right','center']){
  const multiline='\nA\r\nAA\r\n\t\n';
  const testRun=compare('Typography.layout',multiline,font,{align,tracking:-.15,kerning:true});
  for(const t of [0,.01,.3,1.1])compare('Typography.pose',testRun,t,{
    writeOn:{start:.01,stagger:.08},scramble:{chars:'ABC😀',rate:5},position:[.3,2,-1],rotation:[.3,.2,.1]});
}
const strange=original.Typography.font({unitsPerEm:13,ascender:9,descender:-3,glyphs:{Q:{
  advance:13,commands:[['M',-2,1],['L',8,7],['L',-1,6],['L',10,-2],['Z'],
    ['M',0,2],['L',5,4],['L',2,4],['Z']]}}});
for(const samples of [1,2,4]){
  const options={samples,padding:0,color:0x01325a,pixelsPerEm:23};
  compare('Typography.raster',strange,'Q',options);
  const large={...options,pixelsPerEm:240};
  assert.deepEqual(ports.get('Typography.raster')(strange,'Q',large),original.Typography.raster(strange,'Q',large));
}
report();
