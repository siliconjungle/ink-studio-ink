export function workloads(add){
  add('sky/daylight ray shading',({SkyEnvironment:S})=>{
    const sky=S.compile({sky:{}}).frame(0).sky,out=[0,0,0];
    const rays=Array.from({length:256},(_,i)=>{
      const t=i*Math.PI/256;
      return [Math.cos(t),Math.sin(t),0];
    });
    return i=>S.shade(sky,rays[i&255],out)[i%3];
  },{minSamples:256});
  add('sky/rotated triangle grid RGBA',({RenderGrid:G})=>{
    const plan=G.prepare({mode:'triangle',angle:.27,size:6,aspect:1.25,gap:.12});
    const bytes=length=>Uint8Array.from({length},(_,i)=>i%251);
    const frame={w:96,h:54,rgb:bytes(96*54*3),alpha:bytes(96*54)};
    return i=>{
      const {rgb,alpha}=G.apply(frame,plan);
      return rgb[i%rgb.length]+alpha[i%alpha.length];
    };
  });
}
