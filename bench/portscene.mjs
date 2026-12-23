// Keep authored inputs and field construction outside the sampling loop.
export function workloads(add){
  add('scene graph/transform indexed tube',({KIT:{procedural:{sceneGraph:scene}}})=>{
    const mesh=scene.tube([0,0,0],[1,2,3],{radius:.17,sides:24});
    const transforms=Array.from({length:64},(_,i)=>({
      position:[.5,-1,2],rotation:[i/64,.1,-.2],scale:[-1,1.25,.8]
    }));
    return i=>{
      const result=scene.transform(mesh,transforms[i&63]);
      return result.pos[3]+result.tri[1];
    };
  });
  add('scene graph/sample transformed SDF union',({KIT:{procedural:{sceneGraph:scene}}})=>{
    const a=scene.shape('sphere',{radius:.7});
    const b=scene.transformSDF(scene.shape('box'),{rotation:[0,.32,.1],position:[.45,0,0]});
    const sample=scene.sdfSampler(scene.combineSDF([a,b]));
    return i=>sample((i&255)/128-1,.2,-.3);
  },{minSamples:256});
}
