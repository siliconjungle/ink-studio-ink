import {view} from './portpixel-rows.mjs';
const int=(x,a,b)=>Number.isSafeInteger(x)&&x>=a&&x<=b;
const inRange=(x,a,b)=>Number.isFinite(x)&&x>=a&&x<=b;
export function installTracking({ink,provide,load}){
  const I=ink('portpixel_track');
  const service=(name,...args)=>load('KIT.procedural.'+name)(...args);
  // Studio's freeze service also registers snapshots in its private WeakSet.
  const freeze=value=>service('data.freeze',value);
  function measure(source,segmentation,maxRegions){
    const {width,height}=view(source);
    if(width*height>500000)throw new RangeError('Region tracking exceeds its frame pixel budget');
    const {value,labels}=service('drawing2d.components',source,segmentation);
    if(value.length>maxRegions)throw new RangeError('Region tracking exceeds its region budget');
    const boxes=value.map(d=>d.rect);
    if(I.cells(boxes)>500000)throw new RangeError('Region tracking exceeds its contour cell budget');
    const data=Array.from(labels.data);
    const items=I.detections(data,width,boxes,value.map(d=>d.area));
    const contours=value.map(({id,rect})=>{
      const [min,max]=I.limits(rect);
      return service('contours.march',(x,y)=>data[I.sample(rect,x,y,width)]===id?-1:1,
        {bounds:{min,max},cell:1,maxCells:500000});
    });
    return {data,labels,items,contours};
  }
  function createRegionTracker({channel,threshold=1,connectivity=4,minArea=1,invert=false,
    maxDistance=24,minAreaRatio=.3,maxMissed=2,maxRegions=32,eventOverlap=.6}={}){
    if(!inRange(maxDistance,.01,16384)||!inRange(minAreaRatio,0,1)||!int(maxMissed,0,60)||
       !int(maxRegions,1,128)||!inRange(eventOverlap,.01,1))
      throw new RangeError('Invalid region tracking distance, area ratio, limits, or event overlap');
    const segmentation={channel,threshold,connectivity,minArea,invert};
    let state;
    function update(source,time){
      if(!inRange(time,-1e9,1e9)||state&&time-state.time<1e-6)
        throw new RangeError('Region tracking needs increasing timestamps in seconds');
      if(state&&(source?.width!==state.width||source?.height!==state.height))
        throw new RangeError('Region tracking frames must have a common size');
      const {labels,data,items,contours}=measure(source,segmentation,maxRegions);
      const {width,height}=labels;
      const result=I.advance({width,height,labels:data,previous:state?.previous??[]},state?.tracks??[],items,
        {time,distance:maxDistance,ratio:minAreaRatio,overlap:eventOverlap,missed:maxMissed,limit:maxRegions,next:state?.next??1});
      if(result.overflow)throw new RangeError('Region tracking exhausted its label IDs');
      const events=freeze(result.events.map(({kind,prior,after,center,missed})=>({
        type:kind,time,from:prior,to:after,center,...(missed&&{missedFrames:missed})})));
      const value=freeze(result.visible.map(({id,area,bounds,x,y,col,vx,vy,confidence})=>({
        id,area,bounds,center:[x,y],contours:contours[col],velocity:[vx,vy],confidence})));
      labels.data.set(result.labels);
      state={time,width,height,tracks:result.tracks,next:result.next,previous:result.previous};
      return {value,labels,time,events};
    }
    return Object.freeze({update,reset(){state=undefined;}});
  }
  function regionObservations(frames,{fps=12,contours=false,...settings}={}){
    if(typeof contours!=='boolean')throw new TypeError('Region observation contours must be a boolean');
    if(!Array.isArray(frames)||!frames.length||frames.length>8192)throw new RangeError('Region tracking needs 1 to 8192 frames');
    const {width,height}=frames[0]??{};
    if(frames.length*width*height>64e6||Array.from(frames).some(f=>!f||f.width!==width||f.height!==height))
      throw new RangeError('Region tracking needs same-size frames within its sequence pixel budget');
    service('animationGraph.frameIndex',frames.length,0,{fps});
    const tracker=createRegionTracker(settings);
    let budget={regions:0,vertices:0};
    return freeze(frames.map((frame,i)=>{
      const time=I.timestamp(i,fps),{value}=tracker.update(frame,time);
      budget=I.budget(budget,value.map(r=>r.contours.map(c=>c.points.length)),contours);
      if(budget.regions>262144)throw new RangeError('Region observations exceed the tracking record budget');
      if(budget.vertices>262144)throw new RangeError('Region observations exceed the contour vertex budget');
      return {time,regions:value.map(({id,center,bounds,confidence,contours:outline})=>
        ({id,center,bounds,confidence,...(contours&&{contours:outline})}))};
    }));
  }
  provide('KIT.procedural.pixelEffects.createRegionTracker',createRegionTracker);
  provide('KIT.procedural.pixelEffects.regionObservations',regionObservations);
}
