import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcurve/forms.mjs';
import {installForms} from '../web/portcurve.mjs';

const {near,report}=suite('portcurve biological forms'),api={},seen=new Set();
installForms({
  ink:key=>{assert.equal(key,'portcurve_forms');return I;},
  load:path=>path.split('.').reduce((v,k)=>v[k],original),
  provide(path,fn,{partial}){
    const key=path.split('.').at(-1);
    assert.equal(partial,['rosette','shingle','coral'].includes(key));
    assert.equal(fn.length,original.KIT.form[key].length);
    api[key]=fn;
  }
},'forms');

const p=[.2,0,.4],d=[.2,1,-.8],spine=[p,[0,.3,0],[.2,.5,.2],[0,.9,.5]],mat={r:[1,2,3]};
function run(kit,name,invoke){
  const trace=[];
  const record=(method,...args)=>{
    trace.push([method,...args]);
    return {id:trace.length,res:.23,g:42};
  };
  const S={
    sun:d,amb:.3,sky:.2,sunK:.5,
    grp:k=>({g:42,k}),
    template(fn,o){fn(S);return record('template',o);},
    psd:(on,x,y,z)=>Math.hypot(x,z)-.5,
    add(obj,m,o){
      const points=[];
      obj.res=.23;
      obj.sample((...a)=>points.push(a));
      return record('add',obj.bc,obj.br,points,[p,d].map(v=>obj.sd(...v)),obj.along?.(...p),m,o);
    },
    displace(obj,fn,...args){return record('displace',obj,fn(...p),fn(...d),...args);},
    ball(c,r,m,o){return record('ball',c,r,m.rf?[m.rf(...p),m.rf(...d)]:m,o);},
    place:(...args)=>record('place',...args),torus:(...args)=>record('torus',...args),
    tube(pts,r,...args){return record('tube',pts,typeof r==='function'?[0,.1,.75,1].map(r):r,...args);},
    lathe(c,h,fn,...args){return record('lathe',c,h,[0,.5,1].map(fn),...args);}
  };
  const B={P:[0,1,2,3],R:()=>.27,disc:(...args)=>record('disc',...args),stick:(...args)=>record('stick',...args)};
  const result=invoke(kit[name],S,B);
  if(result?.sample){
    const points=[];
    result.sample((...args)=>points.push(args));
    delete result.sample;
    trace.push(points);
  }
  return {trace,result};
}
function check(name,invoke){
  seen.add(name);
  near(run(original.KIT.form,name,invoke),run(api,name,invoke),name,0);
}
for(const opts of [{n:16,iterations:5,seed:-.2},{attractors:[[.1,.6,0],[0,.4,.1],d],trunk:.25,step:.1,
  growthMask:(x,y,z)=>x<.35,kill:.03,iterations:7},{attractors:[],trunk:0}]){
  check('colonize',fn=>fn(opts));
}
for(const opts of [{attractors:[p],maxChecks:0},{attractors:[null]},{growthMask:2}]){
  assert.throws(()=>api.colonize(opts),e=>{assert.throws(()=>original.KIT.form.colonize(opts),{message:e.message});return true;});
}
check('ribbed',(fn,S)=>fn(S,spine,t=>.1+.2*t,mat,{ribs:5,depth:0,twist:2}));
check('cactus',(fn,S)=>fn(S,p,mat,{arms:2,h:1.4}));
check('rosette',(fn,S)=>fn(S,p,mat,{n:7,rings:2,open:.8}));
check('coral',(fn,S)=>fn(S,p,mat,{depth:2}));
check('coral',(fn,S)=>fn(S,p,mat,{kind:'brain'}));
check('horn',(fn,S)=>fn(S,p,d,mat,{rings:6,twist:.25,curl:-.5}));
check('horn',(fn,S)=>fn(S,p,[0,0,0],mat));
check('antler',(fn,S)=>fn(S,p,d,mat,{side:-1,tines:5}));
check('ribs',(fn,S)=>fn(S,spine,mat,{n:3,segs:4,w:t=>.5*t}));
check('ribs',(fn,S)=>fn(S,null,mat,{frame:t=>({p:[t,0,0]}),arc:(f,t,sg,u)=>[t,sg,u],
  keep:(pts,t,sg)=>sg>0,at:[0,.3],vertebra:(_,f)=>f.p,opts:(t,sg)=>({tag:sg})}));
check('tentacle',(fn,S)=>fn(S,spine,mat,{r:[.1,.05],rows:1}));
check('shelf',(fn,S)=>fn(S,{bc:p},mat,{n:4,bands:[[2],[5]]}));
check('shell',(fn,S)=>fn(S,p,mat,{knobs:4,ribs:6,tilt:.2,yaw:.3,turns:1.3}));
check('shell',(fn,S)=>fn(S,p,mat,{lip:false}));
check('plumage',(fn,S,B)=>{
  const lay=fn(B,S,{part:(_,doLay)=>doLay()});
  for(const m of [mat,{...mat,fe:{l:.2,w:.1,dir:d},bar:()=>true},{flat:()=>2}])
    lay({},m,.05,...p,...d,.2);
});
for(const kind of ['scale','feather'])check('shingle',(fn,S)=>{
  const on={bc:p,res:.4,sample(f){for(const x of [.1,.1,.5,.6])f(x,x,.5);}};
  const count=fn(S,on,kind,mat,{size:v=>.1+v[0]*.05,flow:()=>d});
  return {count,res:on.res};
});
assert.equal(seen.size,13);
assert.deepEqual(seen,new Set(Object.keys(api)));
report();
