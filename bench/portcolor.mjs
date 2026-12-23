// Independent immutable inputs and reusable output buffers per implementation.
export function workloads(add){
  add('color/Display P3 to linear sRGB',({ColorSpace})=>{
    const convert=ColorSpace.prepare('display-p3','srgb-linear');
    const inputs=Array.from({length:256},(_,i)=>[i/255,((i*31)&255)/255,((i*73)&255)/255]);
    const out=new Float64Array(3);
    return i=>{
      convert(inputs[i&255],out);
      return out[0]+2*out[1]+3*out[2];
    };
  });
  add('color/weighted median cut to eight swatches',({KIT})=>{
    const image={width:16,height:16,rgb:Uint8Array.from({length:768},(_,i)=>(i*73+(i>>3)*11)&255)};
    const options={size:8};
    return ()=>{
      const {swatches}=KIT.palette.extract(image,options);
      return swatches.reduce((sum,row)=>sum+row.pixels*parseInt(row.color.slice(1),16),0);
    };
  });
  add('material/inherit physical extents',({KIT})=>{
    const base=KIT.procedural.materialBase;
    const context={parent:{id:'master',settings:{size:{width:768,height:512},pixelRatio:[4,3],seed:23}}};
    const rules={size:{mode:'parent',scale:[.5,1.5]},pixelRatio:{mode:'parent',scale:[3,2]},seed:{mode:'parent',offset:7}};
    const local={pixelSizeMm:.25};
    return ()=>{
      const {base:value}=base.inherit(local,rules,context);
      const {physicalSizeMm}=base.measure(value);
      return physicalSizeMm[0]+physicalSizeMm[1]+value.seed;
    };
  });
}
