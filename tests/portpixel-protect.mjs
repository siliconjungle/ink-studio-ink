import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portpixel/protect.mjs';
import {installProtection} from '../web/portpixel-protect.mjs';
const {near,report}=suite('pixel protection');
const api={},ref=original.KIT.pixelProtection,seen=new Set();
installProtection({ink:name=>{assert.equal(name,'portpixel_protect');return I;},provide(path,fn,{partial=false}={}){
  const name=path.split('.').at(-1);assert.equal(partial,false);
  assert.equal(typeof ref[name],'function');api[name]=fn;
}});
function check(name,run){
  let a;
  try{a=run(ref[name]);}catch(e){assert.throws(()=>run(api[name]),{name:e.name,message:e.message});return;}
  const b=run(api[name]);near(a,b,name,0);seen.add(name);return b;
}
const call=(name,...args)=>check(name,f=>f(...args));
const rows=[{id:'dot',kind:'accent',frame:'a',pixels:[[0,0],[1,0]]},
  {id:'hole',kind:'gap',frames:['a','c'],pixels:[[1,1]]},{id:'mark',pixels:[[2,1]]}];
const frames=['a','b','c','d'];
for(const details of [undefined,rows,[rows[0],rows[0]],...[[],[[1,1],[1,1]],[[-1,0]],[[1.5,0]]].map(pixels=>[{...rows[0],pixels}])])
  call('validate',details,3,2,frames);
for(let i=0;i<5;i++)call('active',rows,frames,i);
for(const at of [[1,1],[0,0],[2,1],[4,2]])call('at',rows,...at);
const raster={slots:[0,1,-1,-1,-1,0],swatches:['a','b'],colors:[0xff00ff,0x121212]};
for(const opacity of [undefined,[0,128,255,0,0,0]]){
  for(const slots of [raster.slots,[0,1,-1,-1,1,-1],[1,0,0,1,0,-1]]){
    const after={...raster,slots,opacity};
    call('changed',rows,3,raster,after);
    check('paintLocks',fn=>{
      const locks=new Uint8Array(6);
      fn(rows,3,{...after,locks});return locks;
    });
  }
}
const sources=new Map([[0,0],[2,0],[1,1],[3,3]]);
for(const selection of [[1,1],[1],[0,0,0,0,1],[],[1,1,0,0,0,1]]){
  check('carry',f=>{
    const {moved,locked,checks}=f(rows,'a',3,selection,sources);
    return {moved:[...moved],locked:[...locked],checks};
  });
}
call('carry',rows,'a',3,[1,1],new Map());
const move=ref.carry(rows,'a',3,[1,1],sources);
call('carriedChange',move,3,raster,raster);
call('carriedChange',move,3,raster,{...raster,slots:[0,1,0]});
const canvas=original.KIT.pixelCanvasTransforms;
for(const op of [{type:'resample',size:[1,1]},{type:'resample',size:[6,4]},{type:'crop',rect:[0,0,2,2]},{type:'crop',rect:[1,0,2,1]}]){
  const map=canvas.plan(3,2,op);
  for(const slots of [raster.slots,[0,0,0,0,0,0]])check('remap',f=>{
    const loss=[],result=f(map,rows,canvas.region,(...args)=>loss.push(args));
    assert.equal(result.forFrame([],raster),map);
    const {index,protectedSamples}=result.forFrame(rows,{...raster,slots});
    return {rows:result.rows,index,samples:[...protectedSamples],loss};
  });
}
assert.equal(seen.size,8);
report();
