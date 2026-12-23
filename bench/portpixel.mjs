export function workloads(add){
  add('pixel/rotated brush footprint',({KIT:{pixelBrushes:B}})=>{
    const tip=B.capture({width:4,height:3,rect:[0,0,4,3],
      read:(x,y)=>x===y?null:{color:x%2?'#ea7833':'#123456'},
      settings:{size:[11,9],angle:33}});
    return i=>{
      const cells=B.footprint(tip);
      const [x,y,slot]=cells[i%cells.length];
      return cells.length+x*3+y*7+slot;
    };
  });
  add('pixel/animated UV address field',({KIT:{procedural:{rasterWarp:W}}})=>{
    const transforms=[{type:'rotate',rate:.125},{type:'zoom',scale:[1.2,.8]},
      {type:'rows',schedule:[{row:5,pixelScale:[2,2]}]}];
    return i=>W.addressField({width:16,height:12,time:i/60,transforms}).data[(i%192)*3];
  });
}
