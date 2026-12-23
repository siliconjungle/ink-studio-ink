import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcurve/stone.mjs';
import {installForms} from '../web/portcurve.mjs';

const {near,report}=suite('portcurve mineral and built forms'),api={},seen=new Set();
installForms({
  ink:key=>{assert.equal(key,'portcurve_stone');return I;},
  load:path=>path.split('.').reduce((v,k)=>v[k],original),
  provide(path,fn,{partial}){
    const key=path.split('.').at(-1);
    assert.equal(partial,['flowstone','geode'].includes(key));
    assert.equal(fn.length,original.KIT.form[key].length);
    api[key]=fn;
  }
},'stone');

const p=[.1,.2,-.3],d=[1,2,.2],mat={r:[1,2,3],sss:{strength:.2}},path=[p,d,[.4,2,.2]];
const probes=[p,d,[0,0,0],[.2,.7,.3],[-1,1,-.1]],box=[-1,1,-1,1];
function run(kit,name,invoke){
  const trace=[];
  const record=(method,...args)=>{
    trace.push([method,...args]);
    return {id:trace.length};
  };
  function timing(o){
    return typeof o.born==='function'?{...o,born:probes.map(q=>o.born(...q))}:o;
  }
  const S={
    sdf:(x,y,z)=>Math.min(y,1-y),ready:()=>record('ready'),grp:k=>({g:4,k}),
    template(fn,o){fn(S);return record('template',o);},
    place:(...args)=>record('place',...args),
    convex:(c,planes,m,o)=>record('convex',c,planes,m,timing(o)),
    ball:(...args)=>record('ball',...args),
    tube:(...args)=>record('tube',...args),
    lathe:(c,h,fn,m,o)=>record('lathe',c,h,[0,.15,.5,1].map(fn),m,timing(o)),
    solid(c,r,sd,sample,m,o){
      const points=[];
      sample(.2,(...q)=>points.push(q));
      return record('solid',c,r,probes.map(q=>sd(...q)),points,m,o);
    },
    add(obj,m,o){
      const points=[];
      obj.res=.22;
      obj.sample((...q)=>points.push(q));
      return record('add',obj.bc,obj.br,obj.cells,points,probes.map(q=>obj.sd(...q)),m?.rf?probes.map(q=>m.rf(...q)):m,o);
    }
  };
  return {result:invoke(kit[name],S),trace};
}
function check(name,invoke){
  seen.add(name);
  const expected=run(original.KIT.form,name,invoke),actual=run(api,name,invoke);
  near(expected,actual,name,0);
  return actual;
}
check('crystal',(fn,S)=>fn(S,p,d,mat,{grow:2,glow:1,delay:.5,sides:7,chips:2,seed:23}));
check('crystal',(fn,S)=>fn(S,p,[0,0,0],mat));
check('cluster',(fn,S)=>fn(S,p,d,mat,{n:4,len:[.1,.8],spread:1.5,grow:3}));
check('geode',(fn,S)=>fn(S,p,.65,{n:12,cut:d,grow:3}));
check('columns',(fn,S)=>fn(S,{rad:.7,r:.2,depth:.3,mat,top:(x,z,k)=>x+z*k}));
check('columns',(fn,S)=>fn(S,{rad:.4,where:(x,z)=>x<0,tilt:()=>[.1,0]}));
for(const len of [[.2,.3],[1.3,2.3]]){
  const {trace}=check('drips',(fn,S)=>fn(S,{n:4,y:.5,box,len,mat,grow:2,melt:.2}));
  assert(trace.some(row=>row[0]==='lathe'));
}
check('flowstone',(fn,S)=>fn(S,(x,y,z)=>x,{box:[[-.25,0,-.25],[.25,1,.25]],from:p,mat}));
const ice=check('icicles',(fn,S)=>{
  S.sdf=(x,y,z)=>Math.max(Math.abs(y-1)-.15,Math.abs(x)-.3);
  return fn(S,{n:6,top:2,box:[-.2,.2,-1,1],edge:.8,grow:2,mat});
});
assert(ice.result.length>0);
check('steps',(fn,S)=>fn(S,mat,{at:p,dir:d,jitter:0,n:3}));
check('steps',(fn,S)=>fn(S,mat,{at:p}));
check('fence',(fn,S)=>fn(S,mat,{path,gap:.5,broken:0,ground:(x,z)=>x-z}));
check('fence',(fn,S)=>fn(S,mat,{path,broken:1}));
check('pebbles',(fn,S)=>{
  S.sdf=(x,y,z)=>y-.1*x;
  return fn(S,mat,{path,n:12,width:.5});
});
for(const opts of [undefined,{seed:-4,scale:2,crack:.1,depth:.1}])check('mud',fn=>{
  const mud=fn(opts);
  return probes.map(([x,,z])=>[mud.h(x,z),mud.crack(x,z)]);
});
assert.equal(seen.size,11);
assert.deepEqual(seen,new Set(Object.keys(api)));
report();
