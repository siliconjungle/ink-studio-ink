import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as chart} from '../build/portfield/chart.mjs';
import {functions as motion} from '../build/portfield/motion.mjs';
import {installFields} from '../web/portfield-math.mjs';

const {near,report,vec}=suite('portfield-math');
const ref=original.MathFields,api={systems:{}},aliases={};
installFields({ink:key=>({portfield_motion:motion,portfield_chart:chart})[key],provide(path,fn){
  if(path.startsWith('KIT.'))aliases[path.split('.').at(-1)]=fn;
  else if(path.startsWith('MathFields.systems.'))api.systems[path.split('.')[2]]={field:fn};
  else api[path.slice(11)]=fn;
}});
assert.deepEqual(Object.keys(aliases).sort(),['attractorFlow','deformation','flow','integrator','mapping','mask']);
for(const [key,fn] of Object.entries(aliases))assert.equal(fn,api[key]);
function error(fn,...args){
  let expected;
  try{ref[fn](...args);}catch(e){expected={name:e.name,message:e.message};}
  assert.ok(expected);assert.throws(()=>api[fn](...args),expected);
}
for(const family of Object.keys(ref.systems)){
  const {parameters}=ref.systems[family];
  const opt={family,parameters:{...parameters}};
  const old=ref.dynamics(opt),current=api.dynamics(opt);
  const meta=({field,...rest})=>rest;
  near(meta(old),meta(current));
  const a=ref.systems[family].field(parameters),b=api.systems[family].field(parameters);
  const options={...opt,gain:-2,maxSpeed:.7,origin:[1,2,3],scale:[2,-3,.25]};
  const f=ref.attractorFlow(options),g=api.attractorFlow(options);
  assert.ok(Object.isFrozen(g));
  for(let i=0;i<15;i++){
    const p=vec(3,4);
    near(a(...p),b(...p),family);near(old.field(...p),current.field(...p),family);
    near(f(...p),g(...p));
    const out=new Float32Array(3);
    assert.equal(g(...p,.1,out),out);near(f(...p,.1,new Float32Array(3)),out);
  }
  const left=ref.integrator(opt),right=api.integrator(opt);
  for(const t of [0,.002,.02,.1,1])near(left.advance(t),right.advance(t),family);
}
for(const boundary of ['wrap','reset','stop','clamp']){
  const options={boundary,bounds:{min:[-1,-1,-1],max:[1,1,1]},maxSteps:2,field:(x,y,z,t)=>[80+t,30,-50]};
  const a=ref.integrator(options),b=api.integrator(options);
  for(const t of [.1,0,.04])near(a.advance(t),b.advance(t));
  near(a.reset([.5,0,0]),b.reset([.5,0,0]));near(a.state,b.state);
}
for(const p of [[.1,.7],new Float32Array([.2,.3])]){
  const field=(x,y,t)=>[y+t,x-t];
  near(ref.rk4(field,p,.25,.8),api.rk4(field,p,.25,.8));
}
const affine={type:'affine',rotate:.13,spin:-.25,scale:[2,-.5],velocity:[.5,-1]};
for(const op of [affine,{type:'mobius',b:[.3,.8],c:[.2,-.1]},{type:'power',exponent:.5},
  {type:'power',exponent:0},{type:'power',exponent:1},{type:'power'}, {type:'polar',logRadius:true},
  ...['reciprocal','sin','exp','log','conjugate','polar','cartesian','spiral'].map(type=>({type}))]){
  for(const plane of ['xz','xy','yz']){
    const spec={plane,steps:[op,affine],outputScale:[2,-3],limit:12,singularity:plane==='xz'?'zero':'identity'};
    const a=ref.mapping(spec),b=api.mapping(spec);
    assert.ok(Object.isFrozen(b.spec.steps[0]));near(a.spec,b.spec);near(a.cost,b.cost);
    const da=a.deform({amount:-2}),db=api.deformation(b,{amount:-2});
    const fa=a.flow({gain:3}),fb=api.flow(b,{gain:3});
    for(const p of [[0,0,0],[-1,0,0],[30,22,41],[.2,.4,-.3],vec(3,2)]){
      const label=plane+' '+op.type;
      near(a(...p),b(...p),label);near(a.sample(...p,.7),b.sample(...p,.7),label);
      const out={point:new Float32Array(3)};
      assert.equal(b.sampleInto(out,...p),out);near(a.sampleInto({point:new Float32Array(3)},...p),out);
      da.time=db.time=.8;
      near(da(p),db(p));near(da.jacobian(p),db.jacobian(p));
      near(fa(...p),fb(...p));near(fa(...p,.1,[0,0,0,1]),fb(...p,.1,[0,0,0,1]));
      for(const pattern of ['angular','checker','bands','rings']){
        const options={pattern,rate:.3,phase:.2,invert:true,feather:plane==='xy'?0:.8};
        const ma=a.mask(options),mb=api.mask(b,options);
        near(ma(...p),mb(...p));near(ma.sample(...p,.35),mb.sample(...p,.35),label);
      }
    }
  }
}
for(const steps of [[{type:'cartesian',logRadius:true}],[{type:'log'},{type:'exp'}],
  [{type:'affine',spin:1.5},{type:'power',exponent:-3}],[{type:'mobius',c:[1,0]}]]){
  const spec={steps,origin:[1,2,3],scale:[-2,.25],outputScale:[1,1.5],cut:0};
  const left=ref.mapping(spec),right=api.mapping(spec);
  for(const p of [[1,2,3],[1,3,4],[3,2,0],[-2000,1,3],[1e9,2,3]]){
    const out=new Float64Array(3);
    assert.equal(right(...p,.5,out),out);near(left(...p,.5,new Float64Array(3)),out);
    near(left.sample(...p),right.sample(...p));
  }
  assert.throws(()=>right.sampleInto({point:[0]},1,2,3),TypeError);
}
error('mapping',{steps:[{type:'mobius',a:[0,0]}]});
error('mapping',{steps:[{type:'exp'}],maxOperations:2});
error('mask',api.mapping(),{invert:1});
error('deformation',null);error('flow',null);error('attractorFlow',{scale:[1,0,1]});
error('integrator',{field:1});error('dynamics',{family:'missing'});
report();
