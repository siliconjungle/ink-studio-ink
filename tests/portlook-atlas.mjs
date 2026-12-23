import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portlook/atlas.mjs';
import {installAtlas} from '../web/portlook.mjs';

const {near,report}=suite('portlook-atlas');
const S=original.KIT.sprite,A={celPreview:{},reconstruction:{}},registered=new Map(),tested=new Set();
const lookup=p=>p.split('.').reduce((o,k)=>o[k],original);
installAtlas({ink:n=>{assert.equal(n,'portlook_atlas');return I;},load:p=>registered.get(p)??lookup(p),original:lookup,
  provide(p,f,{partial}){
    assert.equal(partial,p!=='KIT.sprite.reconstruction.hits');assert.equal(typeof lookup(p),'function');
    assert.ok(!registered.has(p));registered.set(p,f);
    const keys=p.split('.').slice(2),key=keys.pop();
    keys.reduce((o,k)=>o[k],A)[key]=(...args)=>{tested.add(p);return f(...args);};
  }});
function check(label,invoke){
  const expected=invoke(S),actual=invoke(A);
  assert.deepStrictEqual(actual,expected,label);
  near(expected,actual,label);
}
function reject(call){
  try{call();}catch(e){return [e.name,e.message];}
  assert.fail('expected rejection');
}
function input(depth=true){
  const pixels=Uint8Array.from({length:96},(_,k)=>k%4===3?255:k*31%256);
  pixels[3]=0;
  const frames=[0,1,2,3].map(i=>({frame:i>>1,yaw:i%2?Math.PI/2:0,rect:{x:(i%2)*3,y:(i>>1)*2,width:3,height:2}}));
  return {metadata:{width:6,height:4,depthRange:[-.2,.4],frames,fps:8,outputPalette:[0xff8800,0x123456],
    clips:[{id:'test',frames:[0,1]}]},images:{color:pixels,normal:pixels,emission:pixels,...(depth&&{depth:pixels})}};
}
const clean=x=>JSON.parse(JSON.stringify(x));
for(const depth of [true,false])check('compiled maps',s=>{
  const source=input(depth),a=s.atlas(source);
  assert.equal(s.atlas(a),a);assert.ok(Object.isFrozen(a));
  const view=a.authoredView(0,0),v=a.select(1,'impostor',[1,0,0]);
  const values=[];
  for(const [x,y] of [[0,0],[1,1],[2,0],[-1,0],[3,1]]){
    const out={color:[0,0,0],normal:[0,0,0],emission:[0,0,0]};
    values.push([a.sample(view,x,y,{depth:true,emission:true},out),out,a.bakedPoint(view,x,y)]);
  }
  const times=[-1,-.125,-.01,0,.1,.125,.25,1,NaN];
  return [clean(a),a.snapshot(),view,v,values,times.map(a.playback('once')),times.map(a.playback({clip:'test'})),
    reject(()=>a.authoredView(0,10)),reject(()=>a.select(3,'card')),reject(()=>a.playback('bad'))];
});
check('place',s=>{
  const atlas=s.atlas(input());
  const p=s.placeAtlas({atlas,at:[1,2,3],objectId:'lamp',materialId:'glass',scale:2,playback:'loop'});
  assert.equal(s.placeAtlas(p),p);
  return [clean(p),p.frameAt(.15),reject(()=>s.placeAtlas({atlas,at:[0,1,0],nativePixels:true})),
    reject(()=>s.placeAtlas({atlas,opacity:2})),reject(()=>s.atlas({}))];
});
check('preview',s=>{
  const views=[];
  const preview=s.celPreview.create({atlas:input(),width:7,height:6,count:4,fps:8,viewAt:(time,i)=>{
    views.push([time,i]);return {yaw:i%2?Math.PI/2:0};
  }});
  return [preview.inspect(0),preview.inspect(1,{neighbors:'frames'}),preview.inspect(3),views,
    reject(()=>preview.inspect(8)),reject(()=>s.celPreview.create({atlas:input(),origin:[]}))];
});
function scene(){
  return {count:3,data:new Float32Array(48),renderMetadata:{objects:['lamp','tree'],objectIds:[0,0,1],
    materials:['wood'],materialIds:[0,0,0],targets:[{}, {part:'leaf',entity:'tree'}],targetIds:[0,0,1]}};
}
check('additional atlas features',s=>{
  const src=input(false);
  src.metadata.cels={holds:[]};
  const atlas=s.atlas(src);
  const native=s.atlas(input());
  const view=native.select(0,'card');
  const out={color:[1,1,1],normal:[0,0,0],emission:[0,0,0]};
  const values=[native.sample(view,1,0,{depth:false,emission:false},out),
    native.sample(view,2,1,{silhouetteOnly:true},out),native.sample(view,0,0,{},out)];
  const typed=s.atlas({metadata:{width:1,height:1,frames:[{rect:{x:0,y:0,width:1,height:1}}]},images:{color:[0,0,0,255]}});
  return [atlas.snapshot(),values,out,typed.select(0,'impostor'),reject(()=>native.select(0,'impostor')),
    reject(()=>s.atlas({metadata:{...src.metadata,cels:undefined,viewBlend:'oops'},images:src.images}))];
});
const camera={eye:[0,0,5],back:[0,0,1],focal:20};
const ray={origin:[0,0,5],direction:[0,0,-1],pixelAt:()=>[0,0]};
check('reprojected, cutout and effect hits',s=>{
  const view={unitsPerPixel:1,pivot:{x:.5,y:.5},rect:{width:1,height:1}};
  const axes={normal:[0,0,1],right:[1,0,0],up:[0,1,0]};
  const values=Float32Array.from([.25,.5,.75,1,0,1,0,-.2,1,1,1,1]);
  const reprojection={view,image:{values,width:1,height:1}};
  const atlas={cutoutImage:()=>true,cutoutSample(v,m,u,w,p,t){
    t.alpha=1;t.depth=.25;t.color[0]=.75;return true;
  },effect:()=>({depth:.3,sample(x,y,out){out[2]=1;return 1;}})};
  const placement={atlas,objectId:3,scale:2,depth:true,emission:true};
  const row={placement,at:[0,0,0],axes,view,phase:0,step:0};
  const plan={rows:[{...row,reprojection},row]};
  const hits=()=>s.reconstruction.hits(plan,{...ray,direction:new Float32Array([0,0,-4])});
  const result=hits();assert.equal(result.length,3);
  values[3]=0;
  return [result,hits(),s.reconstruction.hits(plan,{...ray,pixelAt:()=>null})];
});
for(const projected of [true,false])check('reconstruction',s=>{
  const r=s.reconstruction,world=scene();
  const asset=r.asset({atlas:input(),...(projected?{projectedRange:[2,6]}:{range:[2,8]})});
  assert.equal(r.bind(world,[{object:'lamp',asset,at:[0,0,0],material:'wood'}]),world);
  assert.equal(r.bindParts(world,[{object:'tree',part:'leaf',material:'wood',representation:'splats',
    sprite:{asset,at:[0,0,1],yaw:.25,scale:1.3}}]),world);
  const labels=r.labels(world),result=[];
  for(const mode of ['auto','sprite','geometry']){
    for(const z of [1,5,20]){
      const opts={...camera,eye:[0,0,z],mode};
      const plan=r.resolve(world,opts),native=S.reconstruction.resolve(world,opts);
      assert.deepEqual(plan?.mask,native?.mask);
      if(plan)assert.equal(r.resolve(world,opts).mask,plan.mask);
      result.push([clean(plan),plan?.mask?.codes??null,r.hits(plan,ray),r.hits(plan,{...ray,clip:()=>false})]);
    }
  }
  const ortho=r.resolve(world,{...camera,ortho:true,mode:'sprite',setback:1});
  result.push([clean(ortho),r.hits(ortho,{...ray,direction:[0,0,1]}),r.hits(ortho,{...ray,maxDistance:.01}),
    r.hits(ortho,{...ray,origin:[200,0,5]}),r.hits(ortho,{...ray,direction:[0,0,0]})]);
  const retained=r.resolve(world,{...camera,mode:'sprite',retainGeometry:entry=>entry.part!==undefined});
  const errors=[reject(()=>r.asset({atlas:input(),range:[0,2]})),reject(()=>r.bind(world,[{}])),
    reject(()=>r.bindParts(world,[{}])),reject(()=>r.resolve(world,{...camera,mode:'bad'}))];
  r.bind(world,[]);r.bindParts(world,[]);
  return [labels,result,clean(retained),r.labels(world),errors];
});
check('external state',s=>{
  const world=scene(),r=S.reconstruction;
  r.bind(world,[{object:'lamp',asset:r.asset({atlas:input()}),at:[0,0,0]}]);
  return [s.reconstruction.labels(world),clean(s.reconstruction.resolve(world,camera))];
});
assert.equal(tested.size,9);
report();
