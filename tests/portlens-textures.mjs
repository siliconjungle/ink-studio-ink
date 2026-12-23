import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portlens/textures.mjs';
import {installTextures} from '../web/portlens.mjs';
const {near,report}=suite('Splat transfers, contact strips and light maps');
const api={},ref=original.KIT.rendering;
installTextures({load:p=>p.split('.').reduce((o,k)=>o[k],original),ink:key=>{assert.equal(key,'portlens_textures');return I;},provide(path,fn,{partial=false}={}){
  const [, ,group,name]=path.split('.');
  assert.equal(typeof ref[group][name],'function');
  assert.equal(partial,['edgeAntialias','lightMap'].includes(group));
  api[group]={[name]:fn};
}});
const data=new Float32Array(16384);
function packets(render,args){
  const calls=[];
  render.splats.upload({TEXTURE_2D:8,RGBA:4,FLOAT:1,texSubImage2D(...a){
    assert.equal(a[8],data);a[8]=null;calls.push(a);
  }},data,...args);
  return calls;
}
for(const stride of [1,7,16,undefined])for(const first of [0,1,7,11,16,511])
  for(const last of [first,first+1,first+13,1024])
    near(packets(ref,[first,last,stride]),packets(api,[first,last,stride]),'upload',0);
for(const render of [api,ref]){
  for(const args of [[-1,0],[1,0],[0,1025],[0,64,0],[.5,14]])
    assert.throws(()=>packets(render,args),RangeError);
}
function grid(render){
  const g=render.contactGrid.create(),out=[];
  for(const args of [[-1],[0,1,2,3,1,0,.0001,2,1],[0,1,2,3,0,1,1,2,0]])
    assert.equal(g.pin(...args),false);
  for(let i=0;i<12;i++){
    g.rows.set([-50+i*9,3,i*4,i*1.7],4*i);
    g.strength[i]=i===1?0:.2*i+.5;
    assert(g.pin(i,i*3,-5,-i*7,i,-i*.2,i+.2,i+1,[1,-1,-2][i%3]));
  }
  g.load.set([1,2,3,4]);
  for(const args of [[12,12,4],[3,12,3,1],[0,12,0,32],[4,2,0],[0]]){
    assert.equal(g.finish(...args),g.cells);out.push([...g.cells]);
  }
  for(const args of [[13],[0,13],[3,2,4],[.1]])assert.throws(()=>g.finish(...args),RangeError);
  return [[...g.pins],...out,[...render.contactGrid.create().finish(0,12)]];
}
near(grid(ref),grid(api),'contact masks',0);
function maps(render){
  const calls=[],snapshots=[];
  const gl=id=>new Proxy({TEXTURE0:40,createTexture(){return id;}},{get(obj,key){
    return obj[key]??(key===key.toUpperCase()?key:(...args)=>calls.push([id,key,...args.map(a=>a instanceof Uint8Array?[...a]:a)]));
  }});
  const a=gl(1),b=gl(2),make=render.lightMap.create;
  assert.throws(()=>make({step:0}),RangeError);
  const map=make({step:.125,dx:3,dz:-1});
  const field={x:-5,z:2,y:4,width:3,height:2,light:[1,0,14,10,128,4],colour:[2,1.5,.1],index:0};
  assert.throws(()=>map.install([{...field,width:0}]),RangeError);
  assert.throws(()=>map.bind(a,2));
  for(const list of [[field,{...field,index:1,z:3,x:-6,y:99,colour:[1,0,3]}],[field],[]]){
    map.install(list);
    for(const filter of [undefined,i=>i===1,()=>false,()=>true]){
      const active=map.mix(filter);
      snapshots.push([active,map.version,map.active,map.x,map.z,map.width,map.height,map.pixels?[...map.pixels]:null]);
      if(active){map.bind(a,2);map.bind(a,4);map.bind(b,1);map.bind(b,1);}
    }
  }
  map.dispose();
  return {calls,snapshots};
}
near(maps(ref),maps(api),'maps',0);
function targets(render){
  const log=[];
  let complete=false;
  const gl=new Proxy({TEXTURE0:24,createTexture(){return 8;},createFramebuffer(){return 9;},
    checkFramebufferStatus(){return complete?'FRAMEBUFFER_COMPLETE':0;}},{get(obj,key){
    return obj[key]??(key===key.toUpperCase()?key:(...args)=>log.push([key,...args]));
  }});
  const program=(v,f)=>{assert.equal(f,ref.edgeAntialias.fragment);log.push(['program',v]);return {p:2,u:{u_edgeSource:3}};};
  const make=render.edgeAntialias.create;
  assert.throws(()=>make(gl,program,1,5,-1),RangeError);
  const aa=make(gl,program,1,5);
  for(const size of [[0,1],[1.5,2],[2,2],[2,2],[4,2],[4,2],[4,8]]){
    const framebuffer=aa.target(...size);
    log.push(['target',framebuffer]);
    if(framebuffer)aa.present(...size);
    if(size[0]===2)complete=true;
  }
  aa.dispose();aa.dispose();aa.target(4,8);aa.dispose();
  return log;
}
near(targets(ref),targets(api),'targets',0);
report();
