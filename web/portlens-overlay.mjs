// The staging profile emits one full-resolution, source-over draw layer.
export function overlay(P,composite,guideCommands){
  const byte=data=>data instanceof Uint8Array||data instanceof Uint8ClampedArray;
  return function overlay(frame){
    if(!frame.cameraStaging)return frame;
    const {w,h,rgba,rgb,alpha}=frame;
    const plan=composite.prepare({layers:[{draw:guideCommands(frame.cameraStaging,w,h)}]},w,h);
    const [layer]=composite.layers(plan);
    if(!Number.isSafeInteger(w)||!Number.isSafeInteger(h)||w<=0||h<=0)
      throw new RangeError('A composite source needs positive integer dimensions');
    if(rgba!==undefined?!byte(rgba)||rgba.length!==w*h*4:
       !byte(rgb)||rgb.length!==w*h*3||alpha!==undefined&&(!byte(alpha)||alpha.length!==w*h))
      throw new TypeError('A composite source needs top-down RGBA bytes, or RGB and optional alpha bytes');
    const data=rgba??rgb,stride=rgba?4:3,src=layer.data;
    const result=new Uint8Array(w*h*3),coverage=alpha&&new Uint8Array(w*h);
    for(let i=0;i<w*h;i++){
      const j=i*stride,k=i*4;
      const px=P.overlay({r:data[j],g:data[j+1],b:data[j+2],a:rgba?data[j+3]:alpha?.[i]??255},
        {r:src[k],g:src[k+1],b:src[k+2],a:src[k+3]});
      result.set([px.r,px.g,px.b],i*3);
      if(coverage)coverage[i]=px.a;
    }
    return {...frame,rgb:result,...(coverage&&{alpha:coverage})};
  };
}
