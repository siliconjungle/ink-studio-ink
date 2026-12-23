import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {gridDomains} from '../web/geometry-domain.mjs';
import {functions as I} from '../build/geometry/domain.mjs';

const {near,report,random,number}=suite('Mutable XZ grid domains, corner barriers and weighted deposits');
const P=original.KIT.procedural,A=P.motion,B=gridDomains(I,P.data);
function compare(settings){
  const mask=(x,z,i)=>i%11!==2&&i%7!==5,first=[],second=[];
  const a=A.gridDomain({...settings,mask:(...p)=>{first.push(p);return mask(...p);}});
  const b=B.gridDomain({...settings,mask:(...p)=>{second.push(p);return mask(...p);}});
  near(first,second,'mask order',0);
  near(a.open,b.open,'grid mask',0);
  near(a.bounds,b.bounds,'domain bounds',0);
  assert.ok(Object.isFrozen(b.bounds.min));
  if(Array.isArray(settings.cell))assert.equal(B.gridSpacing(settings),settings.cell);
  const values=Float64Array.from(a.open,()=>number());
  const {dx,dz,ox,oz,width,height,size}=a;
  const points=[a.bounds.min,a.bounds.max,[ox,oz+height*dz],[ox+width*dx,oz],[NaN,0],[Infinity,1]];
  for(let i=0;i<220;i++){
    const x=ox+random()*width*dx,z=oz+random()*height*dz;
    points.push([x,z]);
    near(a.center(i),b.center(i),'center',0);
  }
  for(const [i,[x,z]] of points.entries()){
    if(i===130)b.open[0]=a.open[0]=0;
    if(i===152)b.open[2%size]=a.open[2%size]=3;
    near(a.inside(x,z),b.inside(x,z),'inside',0);
    near(a.sample(values,x,z),b.sample(values,x,z),'interpolation',0);
    const deposits=grid=>{
      const results=[];
      grid.distribute(x,z,(i,w)=>results.push([i,w]));
      return results;
    };
    near(deposits(a),deposits(b),'deposits',0);
    for(const [qx,qz] of [[x,z],[ox,oz],[x+number(2)*dx*width,z+number(2)*dz*height],[x,oz+height*dz]])
      near(a.trace(x,z,qx,qz),b.trace(x,z,qx,qz),'trace',0);
  }
}
for(const spec of [{width:1,height:1},{width:3,height:11,cell:1},{width:14,height:1,cell:[.73,1.5]},
  {width:67,height:38,cell:[.04,.8],origin:[-4.2,2.9]},{width:17,height:13,cell:[1e-5,.7],origin:[1e7,-1e7]}])
  compare(spec);
const corner=B.gridDomain({width:3,height:3,cell:1});
assert.equal(corner.trace(.5,.5,2.5,2.5),1);
corner.open[1]=0;
assert.equal(corner.trace(.5,.5,2.5,2.5),.25-5e-9);
corner.open[1]=1;
assert.equal(corner.trace(.5,.5,2.5,2.5),1);
for(const options of [{width:0},{height:769},{width:700,height:700},{cell:-1},{origin:[1e8,0]},{mask:true}])
  for(const api of [A,B])assert.throws(()=>api.gridDomain({width:8,height:8,...options}),/finite XZ/);
report();
