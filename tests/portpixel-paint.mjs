import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portpixel/paint.mjs';
import {installPaint} from '../web/portpixel-paint.mjs';
const {near,report}=suite('pixel paint tools');
const ref=original.KIT.pixelPaintTools,api={},seen=new Set();
installPaint({ink:name=>{assert.equal(name,'portpixel_paint');return I;},original:()=>ref,
  provide(path,fn,{partial=false}={}){
    const name=path.split('.').at(-1);assert.equal(typeof ref[name],'function');
    assert.equal(partial,['region','visit','fillPixels','labelComponents'].includes(name));api[name]=fn;
  }});
function check(name,run){
  let a;
  try{a=run(ref[name]);}catch(e){assert.throws(()=>run(api[name]),{name:e.name,message:e.message});return;}
  near(a,run(api[name]),name,0);seen.add(name);
}
const call=(name,...args)=>check(name,f=>f(...args));
for(const args of [[1,2],[0,1],[512,513],[8192,2048,true],[8192,2049,true],[1.1,4],[NaN,3],['4',3]])call('dimensions',...args);
const points=[[0,0],[1,1],[2,0],[3,1],[3,1],[4,2],[-1,0],[-3,-1]];
for(const opts of [{},{mirrorX:2,mirrorY:1},{mirrorX:-.5,wrapX:true,mirrorY:1.5,wrapY:true},{wrapY:true}]){
  check('drawingGrid',fn=>{
    const grid=fn(5,3,opts),out=[];
    for(const p of [...points,[.5,.2],[7,-2]]){
      out.push(grid.contains(p),grid.contains(p,true),grid.primary(p),grid.quantize(p));
      grid.oriented(...p,(...a)=>out.push(a));grid.pixels(...p,(...a)=>out.push(a));
    }
    return [out,grid.copies([-2,-4,6,8]),grid.copies([5,3,10,7])];
  });
  const grid=ref.drawingGrid(5,3,opts);
  check('fillPixels',fn=>{
    const calls=[];return [fn(grid,[0,0],(p,seed)=>{calls.push([p,seed]);return p%4!==1;}),calls];
  });
}
call('drawingGrid',5,1,{mirrorX:1.2});call('drawingGrid',2,2,{x:true});
for(const to of [...points,[899,-447]])for(const stop of [2,1000]){
  check('segment',fn=>{const out=[];fn([0,0],to,(x,y)=>out.push([x,y])!==stop);return out;});
}
for(const pixelPerfect of [true,false])check('freehand',fn=>{
  const out=[],pen=fn((x,y)=>out.push([x,y])!==6,{pixelPerfect});
  const tips=points.map(p=>{pen.add(p);return pen.tip();});return [tips,out];
});
call('runs',5,[1,2,4,5,6,9,9,12,15]);call('runs',7,new Uint32Array());
for(const axis of ['x','y']){
  call('staircase',10,10,{from:[7,7],axis,direction:[-1,-1],lengths:[2,1,3]});
  call('staircase',3,3,{from:[0,0],axis,direction:[1,1],lengths:[3,3]});
}
call('staircase',1,1,{});
const chart=()=>({x:new Int32Array(20),y:new Int32Array(20),winding:[false,false]});
for(const diagonal of [false,true])for(const wrapX of [false,true])for(const wrapY of [true,false]){
  const steps=diagonal?ref.eight:ref.four;
  const selected=p=>p%5===0||p<5||p===17;
  call('region',5,4,[0,0],selected,diagonal);call('region',5,4,[1,1],selected);
  check('visit',fn=>{
    const queue=new Uint32Array(20),marks=new Uint32Array(20),lift=chart(),calls=[];
    const row=fn(0,marks,9,p=>{calls.push(p);return selected(p);},{width:5,height:4,steps,queue,wrapX,wrapY,chart:lift});
    return [row,marks,lift,queue,calls];
  });
  check('labelComponents',fn=>{
    const c=chart(),calls=[];
    const result=fn(5,4,steps,p=>{calls.push(p);return selected(p);},{minArea:wrapX?2:1,wrapX,wrapY,stable:diagonal,chart:c,
      describe:(r,q)=>({...r,keys:q.slice(0,r.area),winding:c.winding.slice()})});
    return [result,c,calls];
  });
}
assert.equal(seen.size,10);report();
