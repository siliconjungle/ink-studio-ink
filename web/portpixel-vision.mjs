import {view} from './portpixel-rows.mjs';
const int=(n,min,max)=>Number.isSafeInteger(n)&&n>=min&&n<=max;
const tuple=(value,size)=>Array.isArray(value)&&value.length===size&&Array.from(value).every(Number.isFinite);

export function installVision({ink,provide,load},{image,selection,channel}){
  const I=ink('portpixel_vision');
  function sortKey(source,key,value){
    if(!['hue','saturation','lightness'].includes(key))return channel(source,key);
    const scores=new Float64Array(value.width*value.height);
    for(let p=0;p<scores.length;p+=4096)scores.set(I.scores(Array.from(value.data.subarray(p*4,(p+4096)*4)),key),p);
    return scores;
  }
  function pixelSort(source,{axis='horizontal',key='luma',range,order='asc',minLength=2,mask,maskChannel='luma',maskThreshold=128}={}){
    if(!['horizontal','vertical','diagonal','antidiagonal'].includes(axis)||!['asc','desc'].includes(order)||
      !int(minLength,2,8192)||!Number.isFinite(maskThreshold)||range!==undefined&&(!tuple(range,2)||range[0]>range[1]))
      throw new RangeError('Invalid pixel sort direction, range or run length');
    const value=image(source),{width,height,data}=value,original=data.slice(),keys=sortKey(source,key,value);
    if(mask!==undefined&&(mask?.width!==width||mask?.height!==height))throw new RangeError('Pixel sort mask must align to the source');
    const gate=mask!==undefined?channel(mask,maskChannel):null;
    const stable=load('KIT.procedural.graph.arrays.stableSort'),count=I.lines(width,height,axis);
    for(let i=0;i<count;i++){
      const line=I.line(width,height,axis,i);
      const runs=I.runs(line,line.map(p=>original[p*4+3]),line.map(p=>keys[p]),
        gate?line.map(p=>gate[p]):[],maskThreshold,range??[],minLength);
      for(const run of runs){
        const sorted=stable(run,p=>keys[p],order);
        run.forEach((p,j)=>data.set(original.subarray(sorted[j]*4,sorted[j]*4+4),p*4));
      }
    }
    return value;
  }
  function analyze(source,options={}){
    const {paths:trace=true,pointMode='centroids',stride=1,limit=32768,minArea=1,connectivity=4}=options;
    if(typeof trace!=='boolean'||!['centroids','boundary','pixels','none'].includes(pointMode)||
        !int(stride,1,8192)||!int(limit,1,100000))throw new RangeError('Invalid raster analysis path or point settings');
    const {width,height}=view(source),march=trace||pointMode==='boundary';
    if(march&&(width+1)*(height+1)>500000)throw new RangeError('Raster contours exceed the marching cell budget');
    const plane=data=>({width,height,channels:1,data});
    const {value:components,labels}=load('KIT.procedural.drawing2d.components')(plane(selection(source,options)),{minArea,connectivity});
    const paths=march?load('KIT.procedural.contours.march')((x,y)=>labels.data[I.sample(x,y,width,height)]?-1:1,
      {bounds:{min:[-.5,-.5],max:[width+.5,height+.5]},cell:1,maxCells:500000})
      .map(({points,closed})=>({points:I.compact(points,closed),closed})):[];
    const stats=I.analyze(Array.from(labels.data),components.map(c=>c.area),width,pointMode==='pixels',stride,limit);
    const regions=components.map((component,i)=>({...component,centroid:stats.centroids[i]}));
    const points=pointMode==='centroids'?stats.centroids:pointMode==='boundary'?
      paths.flatMap(path=>I.boundary(path.points,stride)):stats.points;
    if(stats.overflow||points.length>limit)throw new RangeError('Raster analysis exceeds its point limit');
    return {paths:trace?paths:[],points,regions,mask:plane(Uint8Array.from(stats.mask))};
  }
  const prefix='KIT.procedural.pixelEffects.';
  provide(prefix+'analyze',analyze);
  provide(prefix+'pixelSort',pixelSort);
  provide(prefix+'operations.fx%2Eanalyze.run',({source,options})=>analyze(source,options));
  provide(prefix+'operations.fx%2EpixelSort.run',({source,options})=>({value:pixelSort(source,options)}));
}
