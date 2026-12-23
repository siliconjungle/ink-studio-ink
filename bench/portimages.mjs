// Construct the fixtures independently for each implementation. The measured
// call owns its output raster. Touch changing samples to consume the result.
function scene({KIT:{procedural:{graphImages:G}}}){
  const width=64,height=48,pixels=width*height;
  const data=Uint8Array.from({length:pixels},(_,i)=>(i*17+(i>>6)*39+(i>>3)*11)&255);
  const mask=G.declare({width,height,data},{intent:'mask',tiling:{u:'wrap',v:'mirror'},sampling:'linear'});
  const elevation=G.toHeight(mask,{scale:2,offset:-1});
  const color=G.declare({width,height,data:Uint8Array.from({length:pixels*4},(_,i)=>(i*71+13)&255)},
    {intent:'color',alpha:'straight',sampling:'linear'});
  const material={baseColor:{raster:color,metadata:{texCoord:0}},height:{raster:elevation,metadata:{texCoord:0}}};
  const layerOptions={opacity:.7,transform:{rotation:25,filter:'linear',border:'mirror'},height:{softness:.25}};
  return {G,mask,elevation,color,pixels,material,layerOptions};
}
export function workloads(add){
  const cases=[
    ['Gaussian 5x5',({G,elevation})=>G.filters.gaussianBlur(elevation,{radius:2})],
    ['Scharr normal',({G,elevation})=>G.normals.heightToNormal(elevation,{method:'scharr'})],
    ['signed distance',({G,mask})=>G.morphology.signedDistance(mask,{threshold:.65})],
    ['masked screen RGBA',({G,color,mask})=>G.blend(color,color,{mask,mode:'screen',opacity:.7})],
    ['masked relief layer',({G,material,layerOptions,mask})=>G.layerMaterials(material,material,layerOptions,mask).maps.baseColor],
    ['linear luminance mask',({G,color})=>G.corrections.threshold(color,{level:.35,softness:.2})],
    ['periodic flood',({G,mask})=>G.regions.floodRegions(mask,{connectivity:8,threshold:.7}).labels],
    ['scan cleanup',({G,elevation})=>G.advancedTexture.scanCleanup(elevation,{radius:1}).value]
  ];
  for(const [label,run] of cases)add('graphImages/64x48 '+label,kit=>{
    const input=scene(kit);
    return i=>{
      const {data,channels}=run(input).raster;
      return data[(i%input.pixels)*channels];
    };
  });
}
