import {numberValue as num} from './numeric-values.mjs';

const integer=(n,lo,hi)=>Number.isSafeInteger(n)&&n>=lo&&n<=hi;
const pair=p=>Array.isArray(p)&&p.length===2;
export function installPaint({ink,provide,original}){
  const I=ink('portpixel_paint');
  const {four,eight}=original('KIT.pixelPaintTools');
  const dimensions=(w,h,large=false)=>typeof w==='number'&&typeof h==='number'&&I.dimensions(w,h,!!large);
  function drawingGrid(width,height,settings={},large=false){
    if(!settings||Object.getPrototypeOf(settings)!==Object.prototype||
       !Object.keys(settings).every(k=>['mirrorX','mirrorY','wrapX','wrapY'].includes(k)))
      throw new TypeError('Drawing grid accepts mirrorX, mirrorY, wrapX and wrapY');
    const {mirrorX,mirrorY,wrapX=false,wrapY=false}=settings;
    if(typeof wrapX!=='boolean'||typeof wrapY!=='boolean'||!dimensions(width,height,large)||
       ![mirrorX,mirrorY].every((n,i)=>n===undefined||typeof n==='number'&&integer(n*2,-1,2*(i?height:width)-1)))
      throw new RangeError('Mirror axes need pixel or half-pixel positions on the canvas. Wrap flags must be boolean.');
    const x=I.axis(width,wrapX,mirrorX??-1),y=I.axis(height,wrapY,mirrorY??-1);
    const contains=(p,fractional=false)=>pair(p)&&Number.isFinite(p[0])&&Number.isFinite(p[1])&&
      I.contains(x,p[0],!!fractional)&&I.contains(y,p[1],!!fractional);
    const quantize=([u,v])=>[num(I.quantize(x,+u)),num(I.quantize(y,+v))];
    const primary=([u,v])=>num(I.primary(x,y,+u,+v));
    function oriented(u,v,emit){
      for(const hit of I.oriented(x,y,+u,+v))emit(...hit);
    }
    const pixels=(u,v,emit)=>oriented(u,v,p=>emit(p));
    const copies=([l,t,r,b])=>I.copies(x,y,+l,+t,+r,+b);
    return {width,height,wrapX,wrapY,contains,quantize,primary,pixels,oriented,copies};
  }

  function segment([x,y],[u,v],emit){
    let pen=I.pen(x,y,u,v);
    for(;;){
      const chunk=I.segment(pen,u,v);
      for(const p of chunk.points)if(emit(...p)===false)return;
      if(chunk.done)return;
      pen=chunk.pen;
    }
  }
  function freehand(emit,{pixelPerfect=false}={}){
    let previous,tip;
    function add(point){
      if(!tip){tip=point.slice();return;}
      segment(tip,point,(x,y)=>{
        const next=[x,y];
        if(I.emit_tip(previous??[],tip,next,!!pixelPerfect)){
          if(emit(...tip)===false)return false;
          previous=tip;
        }
        tip=next;
      });
    }
    return {add,tip:()=>tip};
  }
  const runs=(width,indices)=>I.runs(+width,Array.from(indices)).map(row=>row.map(num));
  function staircase(width,height,spec,grid){
    const {from,axis,direction,lengths}=spec??{};
    const inside=grid?.contains??(p=>pair(p)&&integer(p[0],0,width-1)&&integer(p[1],0,height-1));
    if(!inside(from)||!['x','y'].includes(axis)||!pair(direction)||!Array.from(direction).every(n=>n===1||n===-1)||
       !Array.isArray(lengths)||!integer(lengths.length,1,512)||!Array.from(lengths).every(n=>integer(n,1,512)))
      throw new RangeError('Invalid pixel step stroke');
    return I.staircase(...from,axis==='y',...direction,lengths).map(({first,last,span})=>{
      if(!inside(first)||!inside(last))throw new RangeError('A pixel step stroke leaves the native grid');
      return span;
    });
  }

  // Matches and describe can inspect and mutate the queue, marks and chart.
  // Keep their observable visit order and expose each write immediately.
  function visit(seed,marks,id,matches,{width,height,steps,queue,wrapX,wrapY,chart}){
    const start=I.start(seed,width),xs=chart?.x,ys=chart?.y;
    let area=1,rect=start.rect;
    marks[seed]=id;queue[0]=seed;
    if(xs)xs[seed]=start.seed[0];
    if(ys)ys[seed]=start.seed[1];
    for(let i=0;i<area;i++){
      const p=queue[i],next=I.expand(p,width,height,steps,!!wrapX,!!wrapY,rect);
      rect=next.rect;
      for(const {key,dx,dy} of next.neighbors){
        const accepted=!marks[key]&&matches(key);
        if(accepted){marks[key]=id;queue[area++]=key;}
        if(!chart||(!accepted&&marks[key]!==id))continue;
        const lift=I.lift(+(xs?.[p]??0),+(ys?.[p]??0),dx,dy,+(xs?.[key]??0),+(ys?.[key]??0));
        if(accepted){
          if(xs)xs[key]=lift.x;
          if(ys)ys[key]=lift.y;
        }else{
          if(xs&&lift.windX)chart.winding[0]=true;
          if(ys&&lift.windY)chart.winding[1]=true;
        }
      }
    }
    return {id,area,seed:start.seed,rect};
  }
  function labelComponents(width,height,steps,selected,{minArea=1,wrapX=false,wrapY=false,stable=false,chart,describe}={}){
    const labels=new Uint32Array(width*height),queue=new Uint32Array(labels.length),regions=[];
    const work={width,height,steps,queue,wrapX,wrapY,chart},blocked=0xffffffff;
    function active(p){
      if(selected(p))return true;
      labels[p]=blocked;return false;
    }
    for(let p=0;p<labels.length;p++){
      if(labels[p]||!active(p))continue;
      if(chart)chart.winding.fill(false);
      const row=visit(p,labels,stable?p+1:regions.length+1,active,work);
      if(row.area<minArea){
        for(const k of queue.subarray(0,row.area))labels[k]=blocked;
      }else{
        if(regions.length>=32768)throw new RangeError('Raster exceeds its connected-component budget');
        regions.push(describe?describe(row,queue):row);
      }
    }
    for(let i=0;i<labels.length;i++)if(labels[i]===blocked)labels[i]=0;
    return {regions,labels};
  }
  function region(width,height,point,matches,diagonal=false){
    const start=I.index(point[0],point[1],width);
    if(!matches(start))return new Uint32Array();
    const queue=new Uint32Array(width*height);
    const {area}=visit(start,new Uint8Array(queue.length),1,matches,{width,height,steps:diagonal?eight:four,queue});
    return queue.subarray(0,area);
  }
  function fillPixels(grid,point,matches){
    const {width,height,wrapX,wrapY}=grid,queue=new Uint32Array(width*height),marks=new Uint8Array(queue.length);
    grid.pixels(...point,seed=>{
      if(!marks[seed]&&matches(seed,seed))visit(seed,marks,1,p=>matches(p,seed),{width,height,wrapX,wrapY,queue,steps:four});
    });
    return I.filled(Array.from(marks));
  }
  const prefix='KIT.pixelPaintTools.';
  for(const [key,fn] of Object.entries({dimensions,drawingGrid,segment,freehand,runs,staircase}))provide(prefix+key,fn);
  for(const [key,fn] of Object.entries({visit,region,labelComponents,fillPixels}))provide(prefix+key,fn,{partial:true});
}
