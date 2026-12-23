export function installMotion({ink,provide},{view,raster}){
  const I=ink('portpixel_motion'),K=ink('portpixel_raised');
  const range=K.range,fraction=K.fraction,int=(n,min,max)=>Number.isSafeInteger(n)&&range(n,min,max);
  function plane(source, width, height, limit, name) {
    if (source == null) return null;
    const plane = view(source);
    if (plane.width !== width || plane.height !== height || plane.channels !== 1 ||
        !plane.data.every(n => range(n, 0, limit)))
      throw new RangeError('Camera motion ' + name + ' needs aligned single-channel samples in 0–' + limit);
    return plane.data;
  }

  function cameraMotion(motion, { model = 'similarity', confidence, mask, minConfidence = .2, maskThreshold = .5,
    threshold = 1.35, maxSamples = 1024, iterations = 192, minInliers = 6, minInlierRatio = .55, seed = 0 } = {}) {
    const { width, height, channels, data } = view(motion);
    if (channels !== 2 || width * height > 500000 || !data.every(n => range(n, -16384, 16384)))
      throw new RangeError('Camera motion needs bounded XY displacement within a 500,000-pixel budget');
    if (!['translation', 'similarity'].includes(model) || !fraction(minConfidence) || !range(maskThreshold, 0, 255) ||
        !range(threshold, .01, 100) || !int(maxSamples, 2, 4096) || !int(iterations, 1, 1024) ||
        !int(minInliers, 2, maxSamples) || !range(minInlierRatio, .1, 1) || !Number.isSafeInteger(seed))
      throw new RangeError('Invalid camera motion model, thresholds, or consensus settings');
    const weights = plane(confidence, width, height, 1, 'confidence'), background = plane(mask, width, height, 255, 'mask');
    const config={w:width,h:height,weight:minConfidence,mask:maskThreshold,threshold,limit:maxSamples,
      iterations,minimum:minInliers,ratio:minInlierRatio,seed,translate:model==='translation'};
    const input={data:Array.from(data),weights:Array.from(weights??[]),mask:Array.from(background??[])};
    const {params,...stats}=I.estimate(config,input);
    const transform={model,...stats,rms:stats.inliers?stats.rms:null};
    const camera=new Float32Array(data.length),local=new Float32Array(data.length);
    const uv=new Float32Array(data.length),inliers=new Uint8Array(width*height);
    for(let p=0;p<inliers.length;p+=8192){
      const block={data:input.data.slice(2*p,2*(p+8192)),weights:input.weights.slice(p,p+8192),mask:input.mask.slice(p,p+8192)};
      const out=I.fields(config,block,params,p);
      camera.set(out.camera,2*p);local.set(out.local,2*p);
      uv.set(out.uv,2*p);inliers.set(out.inliers,p);
    }
    return {value:raster(width,height,2,local),camera:raster(width,height,2,camera),
      field:raster(width,height,2,uv),inliers:raster(width,height,1,inliers),transform};
  }
  const prefix='KIT.procedural.rasterWarp.';
  provide(prefix+'cameraMotion',cameraMotion);
  provide(prefix+'operations.warp%2EcameraMotion.run',({motion,confidence,mask,options})=>
    cameraMotion(motion,{...options,confidence:confidence??options.confidence,mask:mask??options.mask}));
}
