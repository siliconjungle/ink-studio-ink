import {suite} from './geometry-reference.mjs';
import {functions as I} from '../build/geometry/exact.mjs';

const {near,vec,number,report}=suite('Exact orientation and circle tests at uncertain and subnormal coordinates');
const bits=new DataView(new ArrayBuffer(8));
// Independent integer reference at a common scale of 2^-1074.
function integer(v){
  bits.setFloat64(0,v);
  const value=bits.getBigUint64(0),exponent=value>>52n&2047n;
  const fraction=value&((1n<<52n)-1n);
  const raw=exponent?((1n<<52n)+fraction)<<(exponent-1n):fraction;
  return value>>63n?-raw:raw;
}
const delta=([x,y],[a,b])=>[x-a,y-b];
const cross=([x,y],[a,b])=>x*b-y*a;
const norm=([x,y])=>x*x+y*y;
const sign=x=>x>0n?1:x<0n?-1:0;
function check(a,b,c,d){
  const [p,q,r,s]=[a,b,c,d].map(row=>row.map(integer));
  near(sign(cross(delta(q,p),delta(r,p))),I.facing2(a,b,c),'orientation',0);
  const x=delta(p,s),y=delta(q,s),z=delta(r,s);
  const det=norm(x)*cross(y,z)+norm(y)*cross(z,x)+norm(z)*cross(x,y);
  near(sign(det),I.incircle(a,b,c,d),'circle',0);
}
for(let i=0;i<120;i++){
  const a=vec(2,1e5),b=vec(2,1e5),c=vec(2,1e5),d=vec(2,1e5);
  check(a,b,c,d);
  check(a,b,a.map((v,j)=>(v+b[j])/2),d);
  check(a,b,c,c);
  const x=number(1e5),y=number(1e5);
  check([x,y],[-x,y],[-x,-y],[x,-y]);
  check([x,y],[-x,y],[-x,-y],[x,-y*(1+Number.EPSILON)]);
}
for(const scale of [1,1e6,1e-6,2**-350,2**-900,Number.MIN_VALUE]){
  const small=Number.MIN_VALUE;
  check([scale,0],[scale,scale],[0,scale],[small,0]);
  check([0,0],[scale,scale],[2*scale,2*scale],[0,small]);
  check([0,-small],[scale,scale],[2*scale,2*scale],[small,small]);
  check([scale,0],[0,scale],[-scale,0],[0,-scale]);
  check([small,0],[0,small],[0,0],[scale,scale]);
}
report();
