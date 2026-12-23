// Each implementation owns its font cache and its immutable animation inputs.
export function workloads(add){
  add('typography/kern and align three lines',({KIT:{typography:T}})=>{
    const font=T.fonts.sans();
    const text='AVATAR WAVE\nTALL YELLOW\nLAVA VALLEY';
    const options={font,size:2.25,tracking:.025,align:'center'};
    T.layout(text,options);
    return i=>{
      const run=T.layout(text,options);
      return run.width+run.height+run.glyphs[i%run.glyphs.length].x;
    };
  });
  add('typography/animate a glyph run',({KIT:{typography:T}})=>{
    const run=T.layout('THE QUICK BROWN FOX',{size:.8});
    const options={position:[1,2,-3],rotation:[.13,.27,-.41],writeOn:{duration:.6,stagger:.03}};
    return i=>{
      const frames=T.pose(run,(i%120)/100,options);
      return frames.reduce((sum,f)=>sum+f.position[0]+f.matrix[4]+f.progress,0);
    };
  });
}
