import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as portpixel_flood} from '../build/portpixel/flood.mjs';
import {functions as portpixel_craft} from '../build/portpixel/craft.mjs';
import {functions as portpixel_raised} from '../build/portpixel/raised.mjs';
import {installCraft} from '../web/portpixel-craft.mjs';
const {near,report,random}=suite('pixel craft');
const ref=original.KIT.pixelCraft,api={},seen=new Set();
installCraft({ink:k=>({portpixel_craft,portpixel_flood,portpixel_raised})[k],
  provide(path,fn){const name=path.split('.').at(-1);assert.equal(typeof ref[name],'function');api[name]=fn;}});
function call(name,...args){
  const expected=ref[name](...args),actual=api[name](...args);
  near(expected,actual,name,0);seen.add(name);return actual;
}
const colors=[0,0x112233,0x80ffbd,0xffccee,0x333333,0xffffff,0x998866];
for(const [w,h] of [[1,1],[4,5],[13,12],[22,23],[37,15]]){
  const count=w*h;
  const owners=Uint8Array.from({length:count},()=>Math.floor(random()*4)),layerIds=[null,'a','b','a'];
  const locks=Uint8Array.from(owners,v=>v===2),opacity=Uint8Array.from(owners,v=>v===3?0:255);
  for(const mode of ['noise','pillow','bands','steps','thin']){
    const slots=Array.from({length:count},(_,i)=>{
      const x=i%w,y=Math.floor(i/w),rim=Math.min(x,y,w-1-x,h-1-y);
      if(mode==='pillow')return rim<1?-1:rim<3?1:5;
      if(mode==='bands')return x%5;
      if(mode==='steps')return x<Math.floor(y/2)*4+y%2?2:3;
      if(mode==='thin')return x===y||x===y+1?0:5;
      return Math.floor(random()*9)-2;
    });
    const {image,result}=call('analyze',{width:w,height:h,slots,colors,owners,layerIds,locks,opacity:mode==='noise'?opacity:undefined});
    call('colOf',image.rgb,count-1);
    const bg=call('backgroundMask',image,colors[2]);
    call('pockets',w,h,bg,2);
    call('regions',{mask:bg},w,h,locks,owners,layerIds,[count-1,0,1]);
    for(const options of [{},{craft:true,bg:colors[3]},{background:bg}]){
      const r=call('lint',image,options);
      if(options.background)assert.equal(r.bg,options.background);
      call('lintMap',image,r);
    }
    call('lintMap',image,{mark:{...result.mark,edge:locks,dither:bg,outline:opacity,ramp:owners}});
  }
}
assert.equal(seen.size,7);
report();
