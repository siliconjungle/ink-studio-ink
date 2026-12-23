import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcurve/land.mjs';
import {installForms} from '../web/portcurve.mjs';

const {near,report}=suite('portcurve terrain'),api={},seen=new Set();
installForms({
  ink:key=>{assert.equal(key,'portcurve_land');return I;},
  load:path=>path.split('.').reduce((v,k)=>v[k],original),
  provide(path,fn,{partial}){
    const key=path.split('.').at(-1);
    assert.equal(partial,['arch','hoodoo','strata'].includes(key));
    assert.equal(fn.length,original.KIT.form[key].length);
    api[key]=fn;
  }
},'land');

const mat={r:[1,2,3]},at=[0,.1,0],box=[-.5,.5,-.5,.5];
const probes=[at,[.2,.1,.3],[0,.5,0],[.1,.4,-.3],[1,1,1]];
function run(kit,name,invoke){
  const trace=[];
  const record=(method,...args)=>{trace.push([method,...args]);return {id:trace.length};};
  const scene={
    ready:()=>record('ready'),sdf:(x,y,z)=>y-.1*x,heightAt:x=>.1*x,
    template(fn,o){
      fn(scene);
      return {...record('template',o),foot:-.5,samples:[[0,-.5,0],[0,.5,0]]};
    },
    place:(...args)=>record('place',...args),box:(...args)=>record('box',...args),
    solid:(c,r,sd,sm,m,o)=>record('solid',c,r,probes.map(q=>sd(...q)),m,o),
    add(obj,m,o){
      const points=[];
      obj.res=.32;
      obj.sample((...q)=>points.push(q));
      const values=probes.map(([x,y,z])=>[obj.sd(x,y,z),obj.bed?.(y),obj.top?.(x,z),obj.depth?.(x,z)]);
      return record('add',obj.bc,obj.br,points,values,m,o);
    }
  };
  const B={P:[0,1,2,3],born:t=>record('born',t),stick:(...args)=>record('stick',...args)};
  return {result:invoke(kit[name],scene,B),trace};
}
function check(name,invoke){
  seen.add(name);
  near(run(original.KIT.form,name,invoke),run(api,name,invoke),name,0);
}
for(const options of [{from:[0,0],to:[1,1]},{path:[[0,0],[1,0],[1,1],[0,1]],closed:true,top:u=>.4+.1*u,
  missing:.1,openings:[[.2,.5]],rubble:1,ground:x=>x*.1}]){
  check('wall',(fn,S)=>{
    const {at,local,sd,...wall}=fn(S,mat,{h:.9,...options});
    return {wall,stations:[0,.2,.8].map(u=>at(u)),locals:probes.map(q=>local(q[0],q[2])),values:probes.map(q=>sd(...q))};
  });
}
check('strata',(fn,S)=>fn(S,mat,{at,r:.5,cell:0,extent:1,notch:{depth:.3,y:.1},beds:[[.2,.7],[-1,.3]]}));
check('arch',(fn,S)=>fn(S,at,mat,{h:.5,len:.8,w:.25,span:.3,rise:.25,yaw:.5}));
check('hoodoo',(fn,S)=>fn(S,at,mat,{h:.5,r:.1,beds:2}));
for(const settle of [false,true])check('boulders',(fn,S)=>fn(S,mat,{box,n:6,kinds:2,settle,settleOver:.2}));
check('frost',(fn,S,B)=>fn(B,{at,steps:8,seeds:2,cols:[1,2],grow:{start:.2,per:.1},sdf:(x,y,z)=>z}));
check('drifts',(fn,S)=>fn(S,{box,cell:.15,mat,wind:[-.2,.3],reach:.5}));
assert.equal(seen.size,7);
assert.deepEqual(seen,new Set(Object.keys(api)));
report();
