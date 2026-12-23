export function installFlow({ink,provide,load},{view,raster,tuple,bounded}){
  const I=ink('portpixel_flow');
  const int=(n,min,max)=>Number.isSafeInteger(n)&&n>=min&&n<=max;
  function intensity(image,channel,[low,high]){
    const {width:w,height:h,channels,data}=view(image);
    const alpha=channels===4||channels===2?channels-1:-1;
    const mask=alpha>=0&&channel!=='alpha'&&channel!==alpha;
    const values=load('KIT.procedural.raster.channel')(image,{channel}).data;
    return {w,h,data:I.intensity(Array.from(values),mask?Array.from(data):[],channels,mask,low,high)};
  }
  function opticalFlow(before, after, { direction = 'forward', channel = 'luma', sampleRange = [0, 255],
    levels = 4, radius = 4, iterations = 5, search = 5, maxMotion = 64, regularization = .00008 } = {}) {
    const a = view(before), b = view(after);
    const { width, height } = a;
    if (a.width !== b.width || a.height !== b.height || width * height > 500000)
      throw new RangeError('Optical flow needs matching raster sizes within its 500,000-pixel budget');
    if (!['forward', 'backward'].includes(direction) || !tuple(sampleRange, 2, bounded) ||
        sampleRange[1] - sampleRange[0] < 1e-8 || !int(levels, 1, 7) || !int(radius, 1, 12) ||
        !int(iterations, 1, 10) || !int(search, 0, 8) ||
        !Number.isFinite(maxMotion) || maxMotion <= 0 || maxMotion > 1024 ||
        !Number.isFinite(regularization) || regularization < 1e-7 || regularization > 1)
      throw new RangeError('Invalid optical flow direction, sample range, or solver settings');
    const first=intensity(before,channel,sampleRange);
    const second=intensity(after,channel,sampleRange);
    const result=I.solve(first,second,{levels,radius,iterations,search,limit:maxMotion,regularization},direction==='backward');
    return {value:raster(width,height,2,Float32Array.from(result.flow.data)),
      confidence:raster(width,height,1,Float32Array.from(result.confidence))};
  }
  const prefix='KIT.procedural.rasterWarp.';
  provide(prefix+'opticalFlow',opticalFlow);
  provide(prefix+'operations.warp%2EopticalFlow.run',({before,after,options})=>opticalFlow(before,after,options));
}
