import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsky/ecology.mjs';
import {installEcology} from '../web/portsky-ecology.mjs';
const {near,report}=suite('ecology');
const load=path=>path.split('.').reduce((o,k)=>o[k],original);
const before=original.KIT.ecology,after={processes:{}};
installEcology({ink:name=>{assert.equal(name,'portsky_ecology');return I;},load,provide(path,fn){
  assert.equal(load(path).length,fn.length,path);
  const dest=path.includes('.processes.')?after.processes:after;
  dest[path.split('.').at(-1)]=fn;
}});
function compare(name,run){near(run(before),run(after),name,0);}
function invalid(run){
  assert.throws(()=>run(before),e=>{
    assert.throws(()=>run(after),{name:e.name,message:e.message});
    return true;
  });
}
const p=[.5,0,.5],style=[{field:'heat',color:[.4,.8,.1],opacity:.3},{field:'fuel',weight:.3,opacity:0}];
function scene(e,fire=false){
  const processes=[e.processes.diffusion({id:'steam',field:'heat'}),{id:'rain',step(ctx){ctx.add('heat',1,ctx.random()*.1);}}];
  if(fire)processes.push(e.processes.fire({seed:-5}));
  return e.create({width:5,height:4,step:.1,processes,channels:{heat:{},fuel:{}},materials:{tree:{fuel:.9,heat:.2},bush:{heat:.8}},
    materialAt:(x,z)=>x>2||z>3?'bush':'tree',heightAt:(x,z)=>x*.5-z*.2});
}
for(const fire of [false,true])compare('simulation',e=>{
  const sim=scene(e,fire);
  const contact=e.contacts(sim,{read:()=>[{type:'ignite',p,radius:1,values:{heat:.9}},null]});
  contact.update();
  sim.update(.2);
  const snapshot=sim.snapshot(),changes=sim.changes(),events=sim.drainEvents();
  sim.update(.15);
  const next=sim.snapshot();
  sim.restore(snapshot);
  sim.update(.15);
  const restored=sim.snapshot();
  const samples=[sim.sample(p),sim.sample([-1,0,0]),sim.cell([5,0,0]),sim.cellsInDisc(p,1.6),sim.stats];
  sim.reset();
  return [snapshot,changes,events,next,restored,samples,sim.snapshot()];
});
compare('appearance',e=>{
  const sim=scene(e),lamps=e.lights(sim,{max:4});
  return [lamps,e.lights(sim,false),e.lights(sim,{max:0}),e.appearance(sim,p,[.1,.4,1],{style,lights:lamps,alpha:.3}),
    e.appearance(sim,[-10,0,0],[.5,.5,.5])];
});
const atlas=()=>({width:2,height:2,pixels:new Uint8Array(16).fill(220),
  vertices:new Float32Array([0,0,0,0,0,2,0,0,2,0,0,0,2,0,2])});
compare('mapping',e=>[e.atlasPoints(atlas()),e.atlasPoints(atlas(),{point:(u,v,x,y)=>x===y?null:[u,x,v]})]);
compare('bind',e=>{
  const sim=scene(e),texture=atlas(),calls=[];
  const stage={N:1,D:new Float32Array(16),base:new Float32Array(16),W:{},repaint:i=>calls.push(i),systems:[],painters:[]};
  stage.D.set(p);
  const binding=e.bind(stage,sim,{splats:[{ids:[0]}],style,textures:[{atlas:texture}],lights:true});
  stage.systems.push(binding);stage.painters.push(binding);
  binding.update();
  const rgba=[.5,.4,.2,1];
  binding.paint(0,rgba);
  const pixels=texture.pixels.slice(),dirty=e.atlasUpdates(texture,0),lights=binding.lights;
  assert.throws(()=>e.bind(stage,sim,{splats:[{ids:[0]}]}));
  binding.dispose();
  return [rgba,pixels,dirty,lights,calls,texture.pixels,e.atlasUpdates(texture,texture.revision),stage.systems,stage.painters];
});
invalid(e=>e.create({}));
invalid(e=>e.lights(scene(e),{max:99}));
invalid(e=>e.appearance(scene(e),p,p,{style:[{field:'bad'}]}));
invalid(e=>e.processes.diffusion({}));
invalid(e=>e.processes.fire({seed:NaN}));
invalid(e=>e.contacts(scene(e),{read:()=>[1,2],max:1}).update());
invalid(e=>e.atlasPoints(atlas(),{maxVisits:1}));
invalid(e=>e.bind({},scene(e)));
compare('batched contacts and retry',e=>{
  const log=[];
  let fail=true;
  const sim=e.create({width:1031,height:1,step:.1,channels:{heat:{}},processes:[{
    id:'test',contact(ctx,c){log.push(c.id);ctx.add('heat',1024,ctx.random()*.001);},
    step(ctx){if(fail){fail=false;throw Error('retry');}ctx.add('heat',1030,.1);}
  }]});
  for(let i=0;i<49;i++)sim.contact({type:'tap',id:'r'+i,time:((i*17)%9)*.025,p,values:{heat:i/50}});
  const before=sim.snapshot();
  assert.throws(()=>sim.update(.1),/retry/);
  const failed=sim.snapshot();
  sim.update(0);
  const changed=sim.changes(1);
  sim.update(.1);
  return [log,before,failed,changed,sim.changes(2),sim.snapshot()];
});
report();
