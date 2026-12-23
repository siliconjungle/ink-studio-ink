import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as portlens_contour} from '../build/portlens/contour.mjs';
import {functions as portlens_signals} from '../build/portlens/signals.mjs';
import {installContours} from '../web/portlens.mjs';
const {near,report}=suite('Contour extraction, ribbons and bands');
const api={},ref=original.KIT.contour;
installContours({ink:k=>({portlens_contour,portlens_signals})[k],load:p=>p.split('.').reduce((o,k)=>o[k],original),
  provide(path,fn,{partial}){
    const key=path.split('.').at(-1);assert.equal(partial,!['levels','bands'].includes(key));api[key]=fn;
  }});
function compare(key,...args){
  const a=ref[key](...args),b=api[key](...args);near(a,b,key,0);return a;
}
for(const config of [{min:-.7,max:.5,step:.11,offset:-.35},{min:1,max:1,step:2},{min:0,max:255,step:1}])
  compare('levels',config);
for(const config of [undefined,{axis:[1,-2,3],offset:-.3,step:.25},{field:(x,y,z)=>x-y*z,colors:[[.2,1,4],'#ff8800']}]){
  function run(fn){
    const b=fn(config),m=b.material([{id:'a'},{id:'b'},{id:'c'}]);
    return [[0,0,0],[-3,1,2],[1.3,-.8,10]].map(p=>[b.sample(p),b.paint(p),m.materialAt(...p)]);
  }
  near(run(ref.bands),run(api.bands),'bands',0);
}
const bounds={min:[-1,-1],max:[1,1]};
const plan=compare('heightfield',(x,z)=>x*x+z*z,{bounds,cell:.25,levels:[.22,.42]});
assert(plan.paths.length);
for(const axis of ['x','y','z']) compare('slices',(x,y,z)=>Math.hypot(x,y,z)-.7,
  {bounds:{min:[-1,-1,-1],max:[1,1,1]},cell:.4,levels:[-.1,.2],axis});
for(const chart of [(u,v)=>({p:[u,u*v,v]}),{sample:([u,v])=>({position:[u,v,0],normal:[0,0,1]})}])
  compare('surface',chart,{field:x=>x,cell:.2,levels:[.33,.7]});
for(const options of [{step:.17},{step:.09,dash:[.072,.038],dashOffset:-.3,width:m=>m.major?.01:.015}]){
  const ribbons=compare('ribbons',plan,options);
  assert(ribbons.marks.length);
  function draw(fn){
    const calls=[];let index=2;
    const builder={count:()=>index,dab(...args){index++;calls.push(args);},
      describeSplats(...args){calls.push(args);},describeFootprint(...args){calls.push(args);}};
    return [fn(builder,ribbons,{footprint:'flat',color:m=>m.major?'#ff8266':'#1133ee'}),calls];
  }
  near(draw(ref.draw),draw(api.draw),'draw',0);
}
for(const [name,args] of [['levels',[{min:0,max:300,step:1}]],['bands',[{axis:[0,0,0]}]],
  ['heightfield',[()=>0,{bounds,levels:[0],maxCells:1}]],['slices',[()=>1,{}]],['surface',[{}]],
  ['ribbons',[plan,{maxMarks:1}]],['draw',[{},plan]]]){
  assert.throws(()=>ref[name](...args),err=>{
    assert.throws(()=>api[name](...args),{name:err.name,message:err.message});return true;
  });
}
report();
