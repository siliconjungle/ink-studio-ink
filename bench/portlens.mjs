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
  add('Camera / damped rig handoff',({KIT})=>{
    const c=KIT.cameraRig.control(t=>({target:[t,0,0],yaw:t,dist:8}),{handoff:.35,damping:10});
    return i=>{
      if(i%64===0)c.input({pitch:.15,pan:[.1,.2],dolly:-.1});
      if(i%64===32)c.release();
      const {camera,weight}=c.update(1/60,i/60);
      return camera.yaw+camera.dist+weight;
    };
  },{minSamples:64});
  add('Render graph / keyed scanline distortion',({KIT})=>{
    const keys=[0,.33,.67,1].map(at=>({at,values:[4*at,2,1,1,16,0,-8*at,0]}));
    const edits=[{mode:'skip',start:8,count:3},{mode:'repeat',start:18,source:12,count:6}];
    return i=>{
      keys[1].values[0]=i%7;
      const table=KIT.renderGraph.rowTable(keys,320,180,i/60,edits);
      return table[8*55]+table[8*18+7]+table[8*120+6];
    };
  },{minSamples:16});
  add('Volume lighting / overlapping fog intervals',({VolumeLight})=>{
    const a={type:'fog',density:.3,rgb:[.4,.3,.7]},b={...a,density:.7,rgb:[.6,.4,.2]};
    const segments=[[0,a,1],[.5,b,1],[1,a,-1],[2,b,-1]],out=new Float64Array(4);
    return i=>{
      segments[1][0]=.25+(i%16)/32;
      VolumeLight.integrate(segments,[0,0,0],[1,0,0],2,out);
      return out[0]+out[1]+out[2]+out[3];
    };
  },{minSamples:128});
  add('Lighting / angular field with a moving source',({KIT})=>{
    const n=16,mask=new Int8Array(n*n),work=new Map();
    for(let i=0;i<n-2;i++)mask[i*n+7]=-1;
    return i=>{
      mask.fill(0,0,6);
      mask[i%6]=1;
      const light=KIT.rendering.lightField.solve(mask,n,work);
      return light[52]+light[191]+light[248];
    };
  },{minSamples:8});
  add('Inspection / plan occlusion probes and magnifier',({KIT})=>{
    const api=KIT.inspection;
    const settings=api.prepare({targets:[{id:'key',at:[0,0,0],magnify:true},{id:'fill',at:[1,.3,0]}]});
    const camera={view:[1,0,0,0,0,1,0,0,0,0,1,0,0,0,-4,1],eye:[0,0,4],aspect:1.5,tangent:.6,depthRange:[.1,12]};
    return i=>{
      camera.view[12]=Math.sin(i*.03)*.5;
      const plan=api.plan(settings,{width:480,height:320,time:i/60,camera});
      const [key,fill]=plan.targets;
      return key.lens.crop[0]+fill.rect[2]+api.visibility(key,(x,y)=>x*y);
    };
  },{minSamples:32});
}
