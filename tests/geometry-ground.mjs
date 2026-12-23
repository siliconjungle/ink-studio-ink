import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {math} from '../web/geometry.mjs';
import {makeSculpt} from '../web/geometry-sdf.mjs';
import {functions as m} from '../build/geometry/math.mjs';
import {functions as I} from '../build/geometry/sdf.mjs';
import {functions as M} from '../build/geometry/metadata.mjs';
import {functions as G} from '../build/geometry/ground.mjs';

const {near,report}=suite('Staggered sculpt terrain seams, ragged ground discs and callback order');
const A=original.makeSculpt,B=makeSculpt(I,M,math(m),A,G);
function run(create,name,settings){
  const log=[],points=[],positive=[],negative=[];
  const builder=original.makeBuilder(56),fbm=builder.fbm;
  const S=create({...builder,fbm(...args){log.push(['noise',...args]);return fbm(...args);}},
    {positive,negative,measureBounds:true});
  const options={tag:'ground',res:.17,keep(x,z){log.push(['keep',x,z]);return x*x+z*z>.12;},
    h(x,z){log.push(['height',x,z]);return Math.sin(.3*x)+Math.cos(z);},...settings};
  const item=S[name]([3],options);
  const distance=item.sd(.3,.5,-.2);
  item.sample((...p)=>{log.push(['emit',...p]);points.push(p);});
  return {log,points,distance,tag:item.tag,center:item.bc,radius:item.br,positive:positive.length,negative:negative.length,
    source:item.sourceLocal([1,2,3]),bound:S.geometryBound(item)};
}
function check(name,settings){
  const a=run(A,name,settings),b=run(B,name,settings);
  near(a,b,name,0);
  return b.points;
}
check('ground',{rad:3.1,edge:.32,cx:-1.4,cz:.63,zs:.81});
check('ground',{rad:1.3,edge:0,h:null,y:-.3,keep:null,ghost:true});
check('ground',{rad:1,zs:1.7,hold:true});
check('ground',{rad:1.5,neg:true,res:.095});
check('ground',{rad:.5,paintOverlay:true});
const tile={x0:-3.3,x1:2.94,z0:-1.31,z1:3.1,res:.11,keep:null};
const full=check('terrain',tile);
const low=check('terrain',{...tile,z1:.5});
const high=check('terrain',{...tile,z0:.5});
assert.deepEqual(low.concat(high),full);
check('terrain',{x0:-.75,x1:1.5,z0:-.86,z1:.67,ghost:true});
check('terrain',{...tile,x0:4});
check('terrain',{...tile,z1:-4});
for(const create of [A,B]){
  const S=create(original.makeBuilder(4));
  const shape=S.terrain({}, {...tile,h:()=>0});
  shape.res=.33;
  assert.throws(()=>shape.sample(()=>{throw Error('halt');}),/halt/);
}
report();
