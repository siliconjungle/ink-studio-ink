import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcurve/growth.mjs';
import {installForms} from '../web/portcurve.mjs';

const {near,report}=suite('portcurve growth'),api={},seen=new Set();
installForms({
  ink:key=>{assert.equal(key,'portcurve_growth');return I;},
  load:path=>path.split('.').reduce((v,k)=>v[k],original),
  provide(path,fn,{partial}){
    assert(path.startsWith('KIT.grow.'));
    const key=path.split('.').at(-1);
    assert.equal(partial,['leaves','vine'].includes(key));
    assert.equal(fn.length,original.KIT.grow[key].length);
    api[key]=fn;
  }
},'growth');

const p=[.1,.5,.2],d=[1,.2,.3],up=[0,1,0],mat={r:[1,2,3]};
function run(kit,name,invoke){
  const trace=[];
  const record=(method,...args)=>{trace.push([method,...args]);return {id:trace.length};};
  const S={
    sdf:(x,y,z)=>y-.1*x,heightAt:x=>.1*x,ready:()=>record('ready'),
    grp:k=>({g:4,k}),template(fn,o){fn(S);return record('template',o);},
    place:(...args)=>record('place',...args),
    add(obj,m,o){return record('add',obj.bc,obj.br,obj.sd(...p),m,o);},
    solid(c,r,sd,sample,m,o){
      const points=[];
      sample(.25,(...q)=>points.push(q));
      return record('solid',c,r,points,[p,d,up,[0,0,0]].map(q=>sd(...q)),m,o);
    },
    tube(path,r,a,m,o){
      return record('tube',path,r,a,m,{...o,born:o.born?.(...p,.5)});
    }
  };
  return {result:invoke(kit[name],S,record),trace};
}
function check(name,invoke){
  seen.add(name);
  const a=run(original.KIT.grow,name,invoke),b=run(api,name,invoke);
  near(a,b,name,0);
  return b.result;
}
for(const opts of [undefined,{facets:5,beds:{n:3},squash:[.6,1,.5],settle:true,chip:.4}])
  check('rock',(fn,S)=>fn(S,p,.4,mat,opts));
for(const opts of [{r:.3,lean:.6},{pts:[[0,-.3,0],[.1,-.3,.1]],sink:0}])
  check('settle',(fn,S)=>fn(S,(x,y,z)=>Math.hypot(x,y,z)-.3,p,opts));
const grown=check('creep',(fn,S)=>fn(S,{from:p,dir:d,steps:12,depth:1,branch:.3,seed:9}));
assert(grown.nodes.length&&grown.paths.length);
check('creep',(fn,S)=>fn(S,{from:p,steps:5,on:{sd:S.sdf},stop:q=>q[0]>.4}));
check('spread',(fn,S)=>{
  const field=fn(S,{from:[[0,0,0],{p:p.slice()}],steps:4,ok:x=>x>=0});
  return {pts:field.pts,query:[p,d,[0,0,0]].map(q=>[field.when(...q),field.has(...q),field.has(...q,.4)])};
});
check('leaves',(fn,S)=>{
  const put=fn(S,mat,{kinds:2,sway:.1});
  put(p,d,up,.5);
  put(p,up,up,.2,0);
  put(d,p,up,.4);
});
for(const cheap of [true,false])check('vine',(fn,S)=>fn(S,grown,mat,mat,{cheap,leaves:1,grow:.3}));
for(const cheap of [true,false])for(const leaves of [0,.43,1]){
  check('vine',(fn,S)=>fn(S,grown,mat,mat,{cheap,leaves,grow:.3,seed:-125}));
}
check('vine',(fn,S)=>fn(S,grown,mat,mat,{leaves:1}));
check('leaves',(fn,S)=>{
  const place=fn(S,mat,{kinds:4,wide:.42,fold:0});
  for(let i=0;i<8;i++)place(p,[i,.2,-.4],up,.3);
});
check('species',(fn,S,record)=>{
  const species=fn({seed:11,vary:{a:[1,2],b:[-.1,.3]},make(scene,at,v,k,extra){
    return record('make',at,v.a,v.b,v.rnd(),k,extra);
  }});
  const places=[p,d].map((q,i)=>({p:q,n:up,s:i+.5,yaw:i}));
  const {a,b,rnd}=species.draw(p);
  return [a,b,rnd(),species.grow(S,d),species.sow(S,places),species.sow(S,places,{instances:2})];
});
assert.equal(seen.size,7);
assert.deepEqual(seen,new Set(Object.keys(api)));
report();
