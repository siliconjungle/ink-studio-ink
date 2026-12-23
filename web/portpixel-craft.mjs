const flags=values=>Array.from(values??[],x=>x?1:0);
const names=['ramp','outline','dither','edge','hole','tangent','band','jaggy','double','orphan'];

export function installCraft({ink,provide}){
  const I=ink('portpixel_craft'),F=ink('portpixel_flood'),K=ink('portpixel_raised');
  const colOf=(rgb,i)=>K.colOf(+rgb[i*3],+rgb[i*3+1],+rgb[i*3+2]);
  function prepare({w,h,rgb},{background,bg,owners,craft}={}){
    return I.prepare({w,h},Array.from(rgb),flags(background),typeof bg==='number'?bg:NaN,Array.from(owners??[]),!!craft);
  }
  function backgroundMask(img,bg){return Uint8Array.from(prepare(img,{bg}).bg);}
  function pockets(w,h,bg,limit=9){
    return Uint8Array.from(F.connected({w,h},flags(bg),[],'pocket',+limit).mask);
  }
  function lint(img,o={}){
    const s=prepare(img,o);
    const {mark,...values}=I.metrics(s);
    const marks={orphan:Uint8Array.from(mark.orphan),double:Uint8Array.from(mark.doubles),
      jaggy:Uint8Array.from(mark.jaggy),band:Uint8Array.from(mark.band)};
    if(o.craft)Object.assign(marks,{tangent:Uint8Array.from(mark.tangent),hole:Uint8Array.from(mark.hole)});
    return {...values,pillow:I.pillow(s),mark:marks,bg:o.background??Uint8Array.from(s.bg)};
  }
  function lintMap({w,h,rgb},{mark}){
    const out=new Uint8Array(w*h*3);
    for(let p=0;p<w*h;p+=8192){
      const count=Math.min(8192,w*h-p);
      const block=Array.from(rgb.slice(p*3,(p+count)*3));
      const planes=names.map(name=>flags(mark[name]?.slice(p,p+count)));
      out.set(I.lint_map(block,planes,count),p*3);
    }
    return {w,h,rgb:out};
  }
  function regions(mark,w,h,locks,owners,layerIds,seeds){
    const locked=flags(locks),layers=Array.from(owners??[]);
    const out=[];
    for(const [kind,values] of Object.entries(mark)){
      const rows=F.regions({w,h},flags(values),locked,layers,Array.from(seeds??[]),seeds!=null);
      for(const {seed,layers:indices,editableRuns,...row} of rows){
        const ids=indices.map(i=>layerIds?.[i]).filter(Boolean);
        out.push({id:kind+'-'+seed.join('-'),kind,...row,layers:[...new Set(ids)],
          ...(row.protectedCount&&{editableRuns})});
      }
    }
    return out;
  }
  function analyze({width:w,height:h,slots,opacity,colors,mixedColors,owners,layerIds,locks}){
    const input=I.image(Array.from(slots,v=>v??-1),Array.from(opacity??[],v=>v??255),
      Array.from(mixedColors??[],v=>v??-1),Array.from(colors??[]));
    const image={w,h,rgb:Uint8Array.from(input.rgb)};
    const result=lint(image,{background:Uint8Array.from(input.background),owners,craft:true});
    return {image,result,diagnostics:regions(result.mark,w,h,locks,owners,layerIds)};
  }
  for(const [name,fn] of Object.entries({colOf,backgroundMask,pockets,regions,lint,lintMap,analyze}))
    provide('KIT.pixelCraft.'+name,fn);
}
