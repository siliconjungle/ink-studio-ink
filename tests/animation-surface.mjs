import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as G} from '../build/geometry/math.mjs';
import {functions as D} from '../build/animation/deform.mjs';
import {functions as R} from '../build/animation/rig.mjs';
import {functions as T} from '../build/animation/timing.mjs';
import {functions as S} from '../build/animation/surface.mjs';
import {math} from '../web/geometry.mjs';
import {deformation} from '../web/animation-deform.mjs';
import {surfaces} from '../web/animation-surface.mjs';

const {near,vec,number,report}=suite('Cage Jacobians, skin weights, bone buffers and splat covariance');
const A=original.KIT.deform,foot=original.SplatFootprints,B=deformation(D,math(G));
Object.assign(B,surfaces(S,R,T,D,B,foot.setFrames));
for(let k=0;k<16;k++){
  const n=[2+k%3,3+k%4,2+k%5],box={min:[-1,-.5,-1],max:[1,.5,1]};
  const a=A.lattice(box,n),b=B.lattice(box,n);
  near(a.pts,b.pts,'rest cage');
  for(let i=0;i<12;i++){
    const cell=n.map(s=>(i*7)%s),target=vec();
    const op=i%2?'set':'move';
    a[op](...cell,target);assert.equal(b[op](...cell,target),b);
    near(a.handle(...cell),b.handle(...cell),op);
  }
  const w=number();
  a.mix(a.restPts,a.pts,w);b.mix(b.restPts,b.pts,w);
  near(a.pts,b.pts,'blend');
  for(const p of [box.min,box.max,[0,0,0],...Array.from({length:30},()=>vec(3,1.3))]){
    near(a(p),b(p),'cage displacement');
    near(A.jac(a,p),B.jac(b,p),'analytical Jacobian');
  }
  const count=532,ids=Uint16Array.from([4,5,1,27,0,11,37,501,79,527,15]);
  const data=new Float32Array(vec(16*count)),frames=new Float32Array(vec(6*(k%2?count:55)));
  const world=()=>({count,data:data.slice(),anim:{rows:new Uint8Array(2)},
    splatFootprints:k%3?foot.layout(frames.length/6,[],undefined,frames):undefined});
  const left=world(),right=world();
  const ra=A.rest(left,ids),rb=B.rest(right,ids);
  near(ra,rb,'splat rest',0);
  const shape=k%4!==1;
  A.apply(left,ids,ra,a,{shape});B.apply(right,ids,rb,b,{shape});
  near(left,right,'apply cage',0);
  for(const o of [{},{slices:6,axis:vec()},{slices:4,from:-2,to:2},{grid:[2,1,3]},{pieces:[vec(),vec(),vec()]}]){
    const x=A.skin(left,ids,o),y=B.skin(right,ids,o);
    for(const key of ['cells','bid','bid2','n','w2'])near(x[key],y[key],key,0);
    for(let i=0;i<8;i++){
      const p=vec();
      near(x.weightsAt(p),y.weightsAt(p),'skin weights');
    }
    for(const post of [null,{A:vec(9),t:vec()}]){
      const first=new Float32Array((x.n+4)*12),last=first.slice();
      x.fill(first,2,k%2?a:null,post);y.fill(last,2,k%2?b:null,post);
      near(first,last,'skin bones',0);
    }
  }
  a.reset();assert.equal(b.reset(),b);
  near(a.pts,b.pts,'cage reset');
}
function emit(kit){
  let calls=0;
  const surface={emit(){calls++;}},tags=kit.tags(surface);
  for(const [tag,a,b] of [['x',3,4],['y',0,3],['x',10,13],[undefined,13,19]])surface.emit({tag},a,b);
  return {tags,calls,of:tags.of('x','y','z')};
}
near(emit(A),emit(B),'tag ownership');
report();
