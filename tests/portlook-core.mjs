import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as batch} from '../build/portlook/batch.mjs';
import {functions as I} from '../build/portlook/core.mjs';
import {installCore as install} from '../web/portlook.mjs';

const {report,near,vec}=suite('portlook-core');
const lookup=path=>path.split('.').reduce((o,key)=>o[key],original);
const registry=new Map(),tested=new Set(),partials=new Set();
let comparisons=0,builds=0;
const observed={...batch,chain(...args){builds++;return batch.chain(...args);}};
install({ink(name){if(name==='portlook_batch')return observed;assert.equal(name,'portlook_core');return I;},load:lookup,
  provide(path,fn,{partial}){
    assert.equal(typeof lookup(path),'function',path);
    assert.equal(registry.has(path),false,path);
    assert.equal(typeof partial,'boolean',path);
    assert.equal(partial,/^(SurfaceLook|KIT\.surface)\.(prepare|shade)$/.test(path),path);
    if(/\.(prepareLightingRamp|scanFrame|fromSRGBByte|evaluate|tileWrapIndex)$/.test(path))assert.ok(!partial,path);
    if(partial)partials.add(path);
    registry.set(path,fn);
  }});
function group(prefix){
  function run(name,invoke,exactOnly=true){
    const path=prefix+'.'+name;
    const expected=invoke(lookup(path)),actual=invoke(registry.get(path));
    assert.deepStrictEqual(actual,expected,path);
    if(!exactOnly)near(expected,actual,path);
    comparisons++;
    tested.add(path);
  }
  const check=(name,...args)=>run(name,f=>f(...args));
  const invalid=(name,...args)=>run(name,f=>{
    try{f(...args);}catch(e){return [e.constructor.name,e.message];}
    assert.fail(name+' unexpectedly accepted input');
  });
  return {run,check,invalid};
}
const palette=[0x402010,0x8bccee,0xff00ff],roles={sky:[1],warm:[0,1,2]};
const bands=[{maxAngle:30,color:'#ffaa00'},{maxAngle:55,color:1},{maxAngle:90,color:null}];
const shift={mode:'shift',bands:[{maxAngle:45,steps:-2},{maxAngle:90,steps:1}],ramp:[0,1,2]};
const layer={type:'directionalColor',views:{left:0,right:1,back:2},axes:{right:[1,1,0],front:[1,0,2]},strength:.7,blendAngle:25};
const layers={face:layer};
const F=original.FacingColors;
const direction=F.prepareDirection(layers,i=>[i/3,.7,.4]),profile=F.prepare(shift,palette);
for(const prefix of ['FacingColors','SurfaceLook.facingColors','KIT.surface.facingColors']){
  const {run,check,invalid}=group(prefix);
  for(const x of [null,{},layer,{...layer,views:false},{...layer,views:null}])check('isDirectionalLayer',x);
  run('isDirectionalLayer',f=>{
    let reads=0;
    const result=f({get type(){reads++;return 'directionalColor';},views:{}});
    return {reads,result};
  });
  check('prepare',false);
  check('prepare',{bands},palette);
  check('prepare',shift,palette);
  check('prepare',{...shift,ramp:undefined},palette,{validateOnly:true});
  check('prepare',{bands:[{maxAngle:90,color:'red'}]},palette,{resolveColor:()=>[1,0,0]});
  invalid('prepare',{bands:bands.slice(0,1)},palette);
  invalid('prepare',{bands:[bands[0],bands[0]]},palette);
  invalid('prepare',{...shift,ramp:[]},palette);
  check('prepareDirection',null);
  check('prepareDirection',layers,x=>[x,0,0]);
  check('prepareDirection',{face:{...layer,strength:0}},String);
  invalid('prepareDirection',{a:layer,b:layer});
  invalid('prepareDirection',{a:{...layer,axes:{front:[2,0,0]}}});
  for(const view of [[0,0,0],[0,0,1],[-1,0,-1],[1,1,0],vec(),vec()]){
    for(const p of [null,profile,F.prepare({bands},palette)])for(const separate of [true,false]){
      run('shade',f=>{
        const base=[.1,.25,.3,1],out=separate?new Float32Array(4):base;
        const result=separate?f(p,base,[0,0,1],view,out):f(p,base,[0,0,1],view);
        assert.equal(result,out);
        return {base,out};
      });
    }
    for(const p of [null,direction,{...direction,width:0}])run('shadeDirection',f=>{
      const c=[.2,.5,.1,1];assert.equal(f(p,c,view),c);return c;
    });
  }
  const world={count:4,surfaces:[{settings:{facingColors:shift,layers}},{settings:{layers}},{settings:{}}],
    surfaceData:new Float32Array(32),data:new Float32Array(64),pix:new Uint8Array(32),
    anim:{rig:{bid:[1,1,2,3]}}};
  for(let i=0;i<4;i++)world.surfaceData.set([i<2?1:i,.1,1,.2],i*8);
  world.pix[8]=1;world.data[43]=12;
  const table=[world,s=>s.facingColors&&profile,s=>s.layers&&direction];
  check('table',{});check('table',...table);
  check('table',world,()=>null);
  const large={...world,count:517,surfaceData:new Float32Array(517*8),pix:new Uint8Array(517*8),anim:{rig:{bid:new Uint16Array(517)}}};
  for(let i=0;i<large.count;i++){
    large.surfaceData.set([i%4,1,0,.5],8*i);large.pix[i*8]=i%2;large.anim.rig.bid[i]=i%5;
  }
  check('table',large,...table.slice(1));
  check('table',{...world,anim:undefined,surfaces:[world.surfaces[0],,world.surfaces[0]]},...table.slice(1));
  check('table',world,table[1]);
  check('pose',{posed:[]});
  run('pose',f=>{
    const binding=F.table(...table),calls=[];
    const result=f(binding,world,7,(w,t)=>i=>{
      calls.push([w===world,t,i]);
      return {normal:[1,0,0],worldCovector:v=>{calls.push(v);return v.map(n=>-n);}};
    });
    return {result,calls,data:binding.data};
  });
}

const stroke={points:[[0,0,0],[1,2,0],[1,2,0]],radius:1,bias:.7};
const normal={points:stroke.points,radius:1,normal:[0,2,1],strength:.5};
for(const prefix of ['SurfaceLook','KIT.surface']){
  const {run,check,invalid}=group(prefix);
  for(const layer of [null,{},...['projected','colorLut','tint','colorStack','colorCurve','diffuse'].map(type=>({type,stage:'material'}))])check('basePaint',layer);
  for(const layer of [null,{type:'bevel',strength:0},{type:'bevel',strength:0,drive:{strength:0}},
    {type:'detailKit',pattern:{recipe:'crevice-moss'}},{type:'detailKit',pattern:{recipe:'crevice-moss',crevices:'joints'}}])
    for(const name of ['hasBevel','needsDistance'])check(name,{layers:{a:layer}});
  const base={a:{x:1,y:2},b:[1,2],lightingRamp:{role:'warm'}},changes={a:{x:3},lightingRamp:{stops:[[0,0],[1,1]]}};
  check('merge',base,changes);check('merge',null,undefined);
  run('merge',f=>{
    const a={type:'tint',list:[{a:1}],child:{x:3},lightingRamp:{role:'warm',positions:[0,1]}};
    const r=f(a,{child:{y:4},lightingRamp:{weights:[0,1]},sparse:[,1]});
    return [r,Object.keys(r),r.list===a.list,r.list[0]===a.list[0],r.child===a.child];
  });
  invalid('merge',{type:'colorLut',lut:42},{});
  invalid('merge',{type:'colorStack',stack:42},{});
  check('material',{surface:base},changes);check('material',[1,2,3],base);check('material',null);
  check('prepareFacing',{facingColors:{bands:[{maxAngle:90,color:'sky'}]}},palette,roles);
  check('prepareFacing',{facingColors:{...shift,ramp:undefined}},palette,roles,[0,1,2]);
  check('prepareDirection',{layers},palette,roles);check('prepareDirection',{},palette);
  invalid('prepareDirection',{layers:{a:{...layer,views:{left:99}}}},palette);
  const ramp={stops:[[0,'#ffaa11'],[1,[1,.7,0]]],weights:[0,1]};
  for(const definition of [ramp,{role:'warm'},{role:'warm',positions:[0,.3,1],weights:[0,.2,1]}])
    run('prepareLightingRamp',f=>{
      const {tint,amount,positions,interpolation}=f(definition,palette,roles,'sun','specular');
      return {positions,interpolation,samples:[-1,0,.2,.7,1,2].map(t=>[tint(t),amount?.(t)])};
    });
  invalid('prepareLightingRamp',{...ramp,weights:[1,1]},palette,roles,'sun','specular');
  invalid('prepareLightingRamp',ramp,palette,roles,'sun','other');
  check('lightRamps',false);check('lightRamps',{metal:{rim:ramp}});
  invalid('lightRamps',{metal:{rim:{stops:[[0,1],[1,2]]}}});
  for(const v of [[-1,0,0],[1,.0001,0],[0,1,1]])run('prepareLightTrack',f=>{
    const sample=f([[0,1,0,0],[2,...v],[4,0,0,1]]);
    return [-1,0,.25,1,1.9,2,2.5,4,9].map(sample);
  },false);
  invalid('prepareLightTrack',[[1,0,0,0]]);
  run('prepareLightTrack',f=>{
    const read=f([[0,0,1,0],[1,0,-1,0]]);
    return [read(.5),read(Infinity),read(-Infinity)];
  });
  run('prepareLightTrack',f=>{
    try{f([[0,0,1,0]])(NaN);}catch(e){return [e.name,e.message];}
    assert.fail('NaN key time');
  });
  const paint=group(prefix+'.shadowBandPaint');
  paint.check('stroke',stroke);paint.check('normals.stroke',normal);
  paint.invalid('stroke',{...stroke,radius:0});paint.invalid('normals.stroke',{...normal,normal:[0,0,0]});
  paint.check('level',.4,.8);paint.check('level',2,.4,-1);paint.check('level',.2,.5,.6);
  const points=[[0,0,0],[1,2,.96],[.5,1,1],[0,2,0],[9,9,9]];
  for(const list of [[],[stroke,{...stroke,bias:-.2,softness:.5}]])paint.run('prepare',f=>{
    const read=f(list),rows=[0,0,0,0];return {values:points.map(read),index:read.pack(rows),rows};
  });
  paint.run('normals.prepare',f=>{
    const read=f([normal,{...normal,normal:null,softness:.8}]),base=[1,0,0];
    return points.map(p=>{const result=read(p,base);return [result,result===base];});
  });
}

{
  const {run,check,invalid}=group('SpriteSurface');
  const row={first:0,end:3,affine:true,vertexSnap:.25,bounds:[0,0,2,4]};
  const atlas={width:3,height:5,vertices:new Float32Array(15),projectionRanges:[row]};
  check('projectionPlan',{});check('projectionPlan',atlas);
  invalid('projectionPlan',{...atlas,width:2});
  invalid('projectionPlan',{...atlas,projectionRanges:[row,row]});
  const spec={u:'repeat',v:'mirror',repeats:[.5,2],offset:[-1,1]};
  check('tileWrap',{});run('tileWrap',f=>{
    const rule=f(spec);return [rule,Object.isFrozen(rule),Object.isFrozen(rule.repeats),rule.offset===spec.offset];
  });
  invalid('tileWrap',{offset:[0,4097]});invalid('tileWrap',{repeats:[0,1]});
  const rect={x:3,y:-8,width:1,height:7};
  check('tileWrapRegion',rect,spec);
  check('tileWrapPoint',original.SpriteSurface.tileWrapRegion(rect,spec),2.5,8);
  for(const mode of [0,1,2,3])for(const n of [-22,-1,0,2.5,3,8,11,40])check('tileWrapIndex',n,3,5,mode);
  invalid('tileWrapIndex',0,0,2,4);
  check('tilesetMaterial');check('tilesetMaterial',{emissiveGain:64,minFilter:'linear'});
  invalid('tilesetMaterial',{alphaCutoff:-.1});invalid('tilesetMaterial',{emissiveGain:65});
}
{
  const M=original.SemanticTextureMipmaps;
  const {run,check,invalid}=group('SemanticTextureMipmaps');
  const bytes=Uint8Array.from({length:60},(_,i)=>(i*87+11)%256);
  bytes[3]=0;
  const indices=Uint8Array.from({length:15},(_,i)=>i%3);
  const input={width:5,height:3,pigment:bytes};
  const config={protect:[palette[1]],variance:2};
  const scan={pixels:bytes,sourceView:[0,0,1,0]};
  const full={...input,scan,indices,palette,normal:bytes,emission:bytes,metalness:indices,roughness:indices};
  check('settings',false);check('settings',true);check('settings',config);
  invalid('settings',{light:[0,0,0]});invalid('settings',{protect:[1,1]});
  check('scanFrame');check('scanFrame',false,.25);invalid('scanFrame',true,2);
  check('texture',input);check('texture',{...input,indices,palette,coverage:indices});
  invalid('texture',{...input,indices,palette:[]});
  for(let i=-1;i<=256;i++)check('fromSRGBByte',i);
  for(const n of [[0,0,0],[1,2,3],[.1,.1,.1],new Float32Array([.2,.1,.5])]){
    check('filterNormal',n,.4);check('filterNormal',n,0,0);
  }
  const mutable={width:16,height:16,pigment:Uint8Array.from({length:1024},(_,i)=>i),
    normal:new Uint8ClampedArray(1024).fill(193),roughness:new Uint8Array(256).fill(83)};
  const before=builds;
  run('build',build=>{
    const first=build(mutable);
    first.levels[0].rgba.fill(0);
    return build(mutable);
  });
  assert.equal(builds-before,1,'two builds reuse a single decoded chain');
  for(const map of ['pigment','normal','roughness']){
    mutable[map][7]^=123;
    check('build',mutable);
    check('build',{...mutable,[map]:new Uint8Array([0,...mutable[map]]).subarray(1)});
  }
  check('build',mutable,{variance:.3});
  check('build',{...mutable,roughness:.4});
  check('build',{...mutable,roughness:.5});
  check('build',{...mutable,width:32,height:8});
  const large=Uint8Array.from({length:4100*4},(_,i)=>i*17);
  check('build',{width:100,height:41,pigment:large});
  check('texture',{width:100,height:41,indices:large.slice(0,4100).map(v=>v%3),palette});
  check('build',input);check('build',full,config);
  check('build',{...input,normal:bytes,metalness:0,roughness:1,emission:bytes.slice(0,45)});
  invalid('build',input,config);invalid('build',{...full,scan:{...scan,sourceView:[0,0,0,0]}});
  const rule=M.settings(true);
  for(const chain of [M.build(input),M.build(full,config)])for(const footprint of [0,1,1.5,2,3,100]){
    check('levelAt',chain,footprint);
    for(const [u,v] of [[0,0],[-1,3],[.56,.4],[1,1]]){
      check('sample',chain,u,v,footprint);
      const texel=M.sample(chain,u,v,footprint);
      for(const options of [undefined,{daylight:false},{sun:{direction:[0,0,1],intensity:.7,ambient:.1},
        appearance:.5,scan:chain.scan,position:[0,0,0],irradiance:[.2,.1,0],highlight:[0,0,.1]}])
        run('shade',f=>f(texel.color,[0,0,1],[0,0,1],texel,rule,options),false);
    }
  }
}
{
  const {run,check,invalid}=group('LookInputs');
  const time={source:'time',keys:[[0,.25],[1,2],[4,0]]};
  const signal={source:'signal',port:'lamp',path:['v',0]};
  const query={source:'query',field:'pose',target:[0,1,2],args:{a:1},keys:[[0,'a'],[1,'b']],interpolation:'step'};
  const values={x:3,mode:'a'},inputs={strength:time,params:{x:signal,mode:query}};
  const stack={amount:.5,layers:[{param:{$param:'x'}}]};
  check('validate',inputs,values);invalid('validate',inputs,{});
  check('validateDriver',query,'b');check('validateDriver',time,0);
  for(const d of [{source:'query',field:'look/no'},{source:'signal'},{source:'time',keys:[[1,0],[1,1]]},
    {source:'time',keys:[[-1e308,0],[1e308,1]]}])invalid('validateDriver',d,0);
  run('substitute',f=>{
    const original=[stack,{constant:1}],out=f(original,values);
    return [out,out[1]===original[1],f(out,values)===out];
  });
  invalid('substitute',{$param:'missing'},values);
  run('substitute',f=>{
    const token={nested:[]},hold={plain:1},source={hold,a:[,hold,{x:{$param:'token'}}],b:[NaN]};
    const result=f(source,{token});
    return [result,0 in result.a,result.hold===hold,result.a[1]===hold,result.a[2].x===token,result.b===source.b];
  });
  for(const t of [-1,0,.3,1,1.5,5])check('sample',time,0,{time:t});
  check('sample',query,'a',{read:()=>true});
  check('sample',signal,5,{read:()=>({v:[NaN]})});
  check('sample',signal,5,{query:()=>({probe:()=>({status:'ok',value:{v:[0]}})})});
  const snapshot=calls=>()=>{calls.push('query');return {probe(...args){
    calls.push(args);return {status:'ok',value:args[0]==='pose'?1:{v:[.7]}};
  }};};
  invalid('session',Infinity);
  run('session',f=>{
    const calls=[],s=f(.5,snapshot(calls));
    return [s.time,s.read(signal),s.read({...signal}),s.read(query),s.query()===s.query(),calls];
  });
  check('resolve',{},null);
  run('resolve',f=>{
    const calls=[],s=original.LookInputs.session(.5,snapshot(calls));
    const b={inputs,values,strength:.5,stack,palette:{name:{$param:'mode'}},swatches:palette,mask:{$param:'x'}};
    const first=f(b,s);return [first,f(b,s)===first,f({...b,palette:false,maskOverride:0},s),calls];
  });
}
{
  const {run,check,invalid}=group('KIT.sprite');
  const S=original.KIT.sprite;
  const art=S.art('..+..\n.###.\n.-o-.',{key:{o:{pal:6}}});
  check('art','  .+.\n  ##.\n  ...',{hang:true,sink:1});
  check('art','x.*-+o',{key:{x:-50,o:{pal:42}}});
  invalid('art','');invalid('art','x');invalid('art','########');
  check('show',art);check('show',{w:7,h:1,cells:[1,6,7,8,9,10,18],hang:true});
  check('tint',art,[3,4,5],1);check('tint',[art,art],[6,9]);
  for(const name of ['tuft','bump','strand','spike','flower']){
    check('gen.'+name);
    for(const seed of [-1,0,1,2,17,4294967295,5.3])check('gen.'+name,{seed,h:4,w:6,lean:.4,blades:3,pal:11,len:6,leaves:1});
  }
  for(const name of ['grass','leafy','ivy','needles','meadow'])check('set',name,{n:12,pal:[3,4],seed:21});
  invalid('set','missing');
  for(const seed of [-21,3,17,25,1003,70000]){
    for(const name of ['grass','leafy','ivy','needles','meadow'])check('set',name,{n:16,seed,pal:[4,9]});
    for(const h of [2,3,4,5,6,9]){
      for(const name of ['tuft','spike','strand','flower'])check('gen.'+name,{h,len:h,lean:.15,seed,blades:5});
      for(const w of [1,2,3,4,6,7])run('gen.bump',f=>{
        try{return f({seed,w,h});}catch(e){return [e.name,e.message];}
      });
    }
  }
  for(const text of ['   .#..   \n    +.','...\n. .\n...','..\n. .\n+..\n.....','  *\n   +\n  #']){
    for(const hang of [false,true])check('art',text,{hang});
  }
  const budget=group('KIT.sprite.scanlineBudget');
  budget.check('prepare',{});budget.invalid('prepare',{limit:513});budget.invalid('prepare',null);
  const sprites=[{id:'a',top:-2,bottom:6},{top:0,bottom:4},{top:2,bottom:6},{top:3,bottom:7,priority:2}];
  for(const frame of [undefined,-3,0,2,8])for(const limit of [0,2,8])budget.run('evaluate',f=>{
    const {report,allows}=f(sprites,{height:6,time:.25,frame,budget:{limit,rotate:frame!==undefined,holdFrames:2}});
    return [report,Array.from({length:48},(_,i)=>allows(Math.floor(i/8)-1,i%8-1))];
  });
  budget.invalid('evaluate',[sprites[0],sprites[0]],{height:10});budget.invalid('evaluate',[]);
}
{
  const {check,invalid,run}=group('KIT.sprite.celPreview');
  const a=Uint8Array.of(0,0,0,0,255,0,0,255),b=Uint8Array.of(1,2,3,0,24,33,122,53),c=Uint8Array.of(4,8,12,96,0,0,0,0);
  check('onion',a,b,c);check('onion',b,a,b,{opacity:1,changesOnly:false});
  const chunk=Uint8Array.from({length:2052},(_,i)=>i*17%256);
  const changed=chunk.slice();changed[1024]=99;changed[2051]=0;
  check('onion',chunk,changed,chunk);
  check('onion',changed,chunk,changed,{changesOnly:false,opacity:.35});
  run('fromFrames',f=>f({width:513,height:1,frames:[chunk,chunk,changed]}).inspect(0));
  check('onion',c,null,c);invalid('onion',a,c,c,{opacity:-1});
  invalid('fromFrames',{width:1,height:1,frames:[a]});
  run('fromFrames',f=>{
    const frames=[a,b,b,c],preview=f({frames,width:2,height:1,start:-1,fps:23});
    const {inspect,...description}=preview;
    const first=inspect(1);first.rgba.fill(0);
    return [description,Object.isFrozen(preview),first,inspect(1),inspect(1,{neighbors:'frames'}),inspect(0),inspect(3,{previous:false})];
  });
}
{
  const {check,invalid,run}=group('KIT.sprite.reconstruction');
  for(const phase of [0,1,45,63,-2]){
    const row={phase,step:33};
    for(let y=-3;y<5;y++)for(let x=-4;x<4;x++){
      check('sprite',row,x+.5,y-.25);
      check('alpha',.5,row,x,y);
    }
  }
  check('light');check('light',true,false);check('light',{});
  check('light',{ambient:.5},{direction:t=>[t,2,1]},3);
  invalid('light',{direction:[0,0,0]});invalid('light',{direction:[1,2]});
  invalid('light',{intensity:5});
  run('tile',f=>{
    const calls=[],view={rect:{width:3,height:2}},atlas={
      sample(v,x,y,channels,out){
        calls.push([v===view,x,y,channels]);
        Object.assign(out,{color:[.3,.1,x],normal:[0,1,0],hasNormal:!x,emission:[.1,.3,.4],hasEmission:!!y,alpha:.7,depth:x+y});
        return x!==2;
      },
      effect(){return {depth:.2,sample(x,y,rgb){rgb[0]=x;rgb[1]=y;return y ? .7 : 0;}};}
    };
    const row={view,placement:{atlas}},image=f(row);
    return [image,f(row)===image,calls];
  });
}
{
  // Exercise uneven footprints, zero coverage and the indexed tie-break.
  const {check,run}=group('SemanticTextureMipmaps');
  const M=original.SemanticTextureMipmaps;
  const rng=suite('look-random').random;
  const bytes=n=>Uint8Array.from({length:n},()=>Math.floor(rng()*256));
  for(const [width,height] of [[1,1],[2,1],[1,7],[6,5],[7,9],[16,16],[65,3],[129,1]]){
    const count=width*height,pigment=bytes(count*4);
    const input={width,height,pigment,normal:bytes(count*4),roughness:bytes(count),
      emission:bytes(count*3),metalness:bytes(count),scan:{pixels:bytes(count*4),sourceView:[1,2,3,1]}};
    check('build',input);
    check('build',{...input,pigment:new Uint8Array(count*4)});
    check('build',{...input,indices:bytes(count).map(n=>n%3),palette},{protect:[palette[0],palette[2]]});
    const chain=M.build(input);
    for(let j=0;j<8;j++){
      const args=[chain,rng(),rng(),1+4*rng()];
      check('sample',...args);
      const sample=M.sample(...args);
      const normal=vec(),view=vec(),position=vec();
      run('shade',f=>f(sample.color,normal,view,sample,chain.rule,{appearance:.6,scan:chain.scan,position}),false);
    }
  }
  check('build',{width:2,height:1,pigment:new Uint8Array(8).fill(255),indices:Uint8Array.of(1,0),palette});
  check('levelAt',{levels:[1,2]},Infinity);
  check('levelAt',{levels:[1,2]},NaN);
  check('filterNormal',[1e-8,0,0],0);
  check('filterNormal',[1e-9,0,0],-.1,0);
}
for(const prefix of ['SurfaceLook','KIT.surface']){
  const {check,invalid,run}=group(prefix);
  const settings={id:'steel',layers:{sun:{type:'diffuse'},rim:false}};
  check('withLightRamps',settings);
  check('withLightRamps',settings,{steel:{sun:{stops:[[0,0],[1,1]]},rim:{}}});
  invalid('prepare',{layers:{bad:{type:'bad'}}});
  invalid('prepare',{layers:{diffuse:{type:'diffuse'}}});
  const finish={opacity:{facing:1,grazing:.6},layers:{
    a:{type:'tint',color:[.7,.2,.5],strength:.5,blend:'multiply'},
    b:{type:'specular',roughness:[.22,.33],color:'#aabbcc',strength:.85},
    c:{type:'sheen',color:'#ccddff',strength:.18}
  }};
  run('prepare',f=>JSON.parse(JSON.stringify(f(finish))));
  run('shade',f=>{
    const prepared=lookup(prefix+'.prepare')(finish);
    const sample={position:[.2,0,.1],normal:[0,1,0],view:[.2,1,.3]};
    return f(prepared,sample,[.2,.4,.8]);
  });
}
const presets=group('KIT.surface');
presets.invalid('preset','not-a-material');
for(const name of original.KIT.surface.presets)presets.check('preset',name,[1,2,3],{seed:5});
assert.equal(registry.size,96);
assert.equal(partials.size,4);
assert.deepEqual(tested,new Set(registry.keys()));
console.log({paths:registry.size,partial:partials.size,comparisons});
report();
