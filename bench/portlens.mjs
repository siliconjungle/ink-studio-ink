// Each setup owns its capture cache, typed-array outputs and mutable closures.
export function workloads(add){
  add('Camera / compose and constrain frame',({CameraLens})=>{
    const world={cam:{target:[1,2,3],composition:[.33,.58],dist:9},radius:6};
    const orbit={pitch:[-.35,.6],distance:[2,10]};
    return i=>{
      const f=CameraLens.frame(world,{yaw:i*.03,pitch:Math.sin(i*.01),focalLength:35},320,180,{orbit});
      return f.view[12]+f.view[14]+f.framed[0];
    };
  },{minSamples:128});
  add('Lighting / disk emitter with projected cookie',({AreaLights,LightCookies})=>{
    const cookie=LightCookies.pattern({width:12,height:12,filter:'linear',pattern:'checker'});
    const lights=AreaLights.prepare([{id:'key',at:[0,0,2],normal:[0,0,-1],size:[2,2],
      shape:'disk',sampleGrid:4,cookie}]);
    const out=new Float64Array(3);
    return i=>{
      AreaLights.evaluate(lights,[.4*Math.sin(i*.07),0,0],[0,0,1],out);
      return out[0]+out[2];
    };
  },{minSamples:64});
  add('Lighting / project 24 diffuse probe directions',({BounceProbes})=>{
    const rays=BounceProbes.directions(24),coefficients=new Float64Array(27);
    return i=>{
      coefficients.fill(0);
      const tint=[.4,.6,.7+.2*Math.cos(i*.05)];
      for(const {basis} of rays)BounceProbes.project(coefficients,basis,tint,1/24);
      return coefficients[1]+coefficients[2]+coefficients[20];
    };
  },{minSamples:32});
  add('Optics / overlapping fog and sphere',({SceneOptics})=>{
    const rows=SceneOptics.prepareVolumes([SceneOptics.fog({density:.13,top:2,bottom:-2}),
      SceneOptics.sphere({at:[0,0,0],radius:1.5,density:.8,color:'#abbccd'})]);
    const result=new Float64Array(4);
    return i=>{
      SceneOptics.trace(rows,[Math.sin(i*.06),0,-4],[0,0,1],8,result);
      return result[0]+result[3];
    };
  },{minSamples:128});
  add('Coverage / reduce 32 spectral layers',({ContributionRules})=>{
    const layers=Array.from({length:32},(_,i)=>({id:i,alpha:.08,...(i%5===0&&{transmissionRGB:[.9,.82,.77]})}));
    return i=>{
      layers[1].alpha=.1+.05*Math.sin(i*.1);
      const r=ContributionRules.reduce(layers);
      return r.transmission+r.contributions.length;
    };
  },{minSamples:64});
}
