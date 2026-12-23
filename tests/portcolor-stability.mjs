import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcolor/stability.mjs';
import {stability} from '../web/portcolor-stability.mjs';

const {near,vec,random,report}=suite('art-stability');
const after=stability(I);
assert.equal(Object.keys(after).length,12);
for(const before of [original.ArtStability,original.KIT.artStability]){
  const covered=new Set();
  function compare(key,run){
    near(run(before[key]),run(after[key]),key,0);
    covered.add(key);
  }
  function rejects(key,...args){
    const message=fn=>{try{fn(...args);}catch(e){return [e.name,e.message];}assert.fail(key);};
    near(message(before[key]),message(after[key]),key,0);
  }
  const definition={snap:true,resolve:'clusters',protect:['head',2],dither:'world',threshold:.45,
    targets:[{object:'head',dither:'object'},{object:'head',material:2,dither:'view'},{material:'2',spacing:1}]};
  const config=before.prepare(definition);
  for(const args of [[undefined],[true],[definition],[definition,false],[definition,{snap:false},'screen']]){
    compare('prepare',fn=>{
      const p=fn(...args);return p&&{...p,protect:[...p.protect],anchorSpaces:[...p.anchorSpaces]};
    });
  }
  rejects('prepare',{targets:[{}]});rejects('pattern',{spacing:0});
  const project=(x,y,z)=>[x+y,z-y];
  const point=[1.11,-.8,.33],sample={patternPosition:[3,2,1],position:[4,5,6],worldPosition:point,ditherView:project};
  for(const dither of ['screen','object','view','world']){
    const d={dither,spacing:.125,origin:[-1,2,0]};
    compare('pattern',fn=>fn(d));
    for(const s of [sample,{},undefined,{...sample,patternPosition:null,ditherView:null}]){
      compare('samplePoint',fn=>fn(d,s));
      compare('sampleCoordinates',fn=>fn(d,s,6,3,.5));
    }
    for(const scale of [0,.25,1])for(const pos of [null,point,[0,Infinity,1]]){
      compare('coordinates',fn=>[fn(d,pos,7,2,scale,project),fn(d,pos,7,2,scale)]);
    }
  }
  for(const view of [new Float32Array(16),...Array.from({length:14},()=>vec(16))]){
    compare('viewProjection',fn=>fn(view)(...point));
    compare('snapView',fn=>fn(view,3.2,point));
  }
  for(const m of ['2',2,3,undefined])compare('matching',fn=>fn(config,'head',m));
  const pos=Float32Array.from(vec(18)),passes={position:pos,normal:pos,objectPosition:pos,objects:[null,'head'],materials:[0,2],
    depth:[2,3,Infinity,1,2,3],objectId:[1,0,1,0,0,0],materialId:[1,0,0,1,0,0],ditherView:project,
    ditherRest:new Map([[0,point]]),ditherFootprint:(p,s)=>[p,s],emission:Float32Array.from({length:18},(_,i)=>i===17?.4:0)};
  for(let p=0;p<6;p++){
    compare('ditherCoordinates',fn=>[fn(config,passes,p,1,2),fn(null,passes,p,1,2,config.rules[0])]);
    compare('protectedPixel',fn=>[fn(config,passes,p),fn(null,null,p)]);
    compare('placement',fn=>{
      const r=fn(config,passes,p,2,4,.25);
      return [r.pixel,r.inherited,r.sample&&{...r.sample,footprint:r.sample.footprint('world')}];
    });
  }
  const bytes=n=>Uint8Array.from({length:n},()=>random()*256);
  const native={w:3,h:2,passes,color:bytes(18)},palette=[[.1,.2,.3],[1,1,0],[.9,.2,.4],[.1,1,.4]];
  const samples={w:6,h:4,color:bytes(72),passes:{coverage:Float32Array.from({length:24},()=>random())}};
  for(const resolve of ['native','coverage','clusters'])for(const mode of ['plain','tone','grade','local']){
    for(let pixel=0;pixel<6;pixel++)compare('resolve',fn=>{
      const traces=[];
      const inspect={pixel,scene:(...args)=>traces.push(args),local:(...args)=>traces.push(args)};
      const options={inspect};
      if(mode==='local')options.local={at:[1,0,1,1,1,1],output:{packed:[0,0xffaabb,0xaabbcc,0xffffff]},constraints:[{anchor:config.rules[0]}]};
      if(mode==='tone')options.tone={palette:[1,2,3,4]};
      if(mode==='grade')options.grade=Float32Array.from(palette.flat());
      const look={...original.PixelLook,localIndex:()=>1,toneIndex:(_t,r,g)=>r>g?2:3};
      const out=fn(native,{...samples,alpha:pixel%2},{...config,resolve},palette,look,.14,options);
      return [out,traces];
    });
  }
  for(const indices of [[1,2,1,2,3],[1,2,1,2,2],[1,2,2,2,1]])compare('resolve',fn=>{
    const log=[];
    const look={...original.PixelLook,toneIndex:(_t,r,g,b,x,y,trace)=>{
      trace.dither={call:log.length};
      log.push([r,g,b,x,y]);
      return indices[log.length-1];
    }};
    const inspect={pixel:0,scene:(...args)=>log.push(args)};
    const out=fn({w:1,h:1,color:native.color,passes:{}},
      {w:2,h:2,color:samples.color,passes:{coverage:[.5,.5,.5,.5]}},
      {...config,resolve:'coverage',dither:'screen',protect:new Set()},palette,look,0,{inspect,tone:{palette}});
    assert.equal(log.length,6);
    return [out,log];
  });
  assert.equal(covered.size,12);
}
report();
