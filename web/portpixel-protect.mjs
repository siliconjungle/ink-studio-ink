export function installProtection({ink,provide}){
  const I=ink('portpixel_protect');
  const kinds = Object.freeze(['pixel','gap','contour','accent']);
  const validId = id => typeof id === 'string' && /^[a-z][a-z0-9-]{0,63}$/.test(id);
  function validate(details,width,height,frames) {
    if (details === undefined) return;
    if (!Array.isArray(details)) throw new TypeError('Protected pixel details must be an array');
    const ids = new Set(), order = new Map(frames.map((id,i)=>[id,i]));
    for (const row of details) {
      if (!row || Object.getPrototypeOf(row) !== Object.prototype ||
          Object.keys(row).some(key=>!['id','kind','frame','frames','pixels'].includes(key)) ||
          !validId(row.id) || ids.has(row.id) || !Array.isArray(row.pixels) ||
          row.kind !== undefined && (!kinds.includes(row.kind) || !row.pixels.length) ||
          row.frame !== undefined && (!validId(row.frame) || !order.has(row.frame) || row.frames !== undefined) ||
          row.frames !== undefined && (!Array.isArray(row.frames) || row.frames.length !== 2 ||
            !Array.from(row.frames).every(id=>validId(id) && order.has(id)) || order.get(row.frames[0]) > order.get(row.frames[1])))
        throw new TypeError('Protected pixel details need unique IDs, pixel lists, and optional known frames in document order');
      ids.add(row.id);
      const issue=I.invalid(Array.from(row.pixels,p=>Array.isArray(p)&&p.length===2&&Array.from(p).every(Number.isSafeInteger)?p:[]),width,height);
      if(issue%2)throw new RangeError('Protected detail '+row.id+' has a pixel outside the native grid');
      if(issue)throw new RangeError('Protected detail '+row.id+' repeats pixel '+row.pixels[issue/2-1].join(','));
    }
  }
  function active(details,frames,index){
    const rows=details??[];
    const selected=I.active(rows.map(r=>({frame:r.frame??'',first:r.frames?.[0]??'',last:r.frames?.[1]??''})),frames,index);
    return rows.filter((_,i)=>selected[i]);
  }
  function at(details,x,y){
    return details.filter(row=>I.at(row.pixels,x,y)).map(({id,kind='pixel',frame,frames})=>({id,kind,...(frame&&{frame}),...(frames&&{frames})}));
  }
  const alpha=(r,p)=>I.alpha(r.slots[p]??(r.slots[p]===null?0:-1),r.opacity?.[p]??255);
  function same(left,a,right,b){
    const x=alpha(left,a),y=alpha(right,b);
    if(!x||!y)return I.same(x,y,false,false);
    const i=left.slots[a],j=right.slots[b];
    return I.same(x,y,left.swatches[i]===right.swatches[j],
      (left.mixedColors?.[a]??left.colors[i])===(right.mixedColors?.[b]??right.colors[j]));
  }
  function paintLocks(details,width,raster,{validateGaps=true}={}){
    for(const row of details){
      const indices=I.indices(row.pixels,width);
      indices.forEach((p,i)=>{
        if(validateGaps&&row.kind==='gap'&&alpha(raster,p))
          throw new RangeError('Protected gap '+row.id+' must be transparent at '+row.pixels[i].join(', '));
        raster.locks[p]=1;
      });
    }
  }
  function changed(details,width,before,after){
    for(const row of details){
      const i=I.first_change(I.indices(row.pixels,width).map(p=>same(before,p,after,p)));
      if(i<row.pixels.length)return {id:row.id,at:row.pixels[i].slice()};
    }
  }
  const table=rows=>new Map(rows.map(({source,targets})=>[source,targets]));
  function remap(map,details,region,onLoss){
    const [width]=map.before,[w,h]=map.size,[ox,oy]=map.offset,[sx,sy]=map.scale;
    const points=I.indices((details??[]).filter(r=>r.kind).flatMap(r=>r.pixels),width);
    const sources=table(I.remap({width,w,h,ox,oy,sx,sy},points,Array.from(map.index)));
    const rows=details?.map(row=>{
      if(!row.kind){
        const {pixels,discarded}=region(map,row.pixels);
        if(discarded)onLoss?.(row.id,discarded);
        return {...row,pixels};
      }
      const groups=I.indices(row.pixels,width).map((p,i)=>{
        const targets=sources.get(p);
        if(!targets.length)throw new RangeError('Canvas transform would discard protected detail '+row.id+' at '+row.pixels[i].join(', '));
        return targets;
      });
      return {...row,pixels:I.targets(groups,w)};
    });
    function forFrame(activeRows,raster){
      const selected=I.indices(activeRows.filter(row=>row.kind).flatMap(row=>row.pixels),width);
      const plan=I.choices(selected.map(source=>({source,targets:sources.get(source)})));
      for(const {previous,source,target} of plan.checks){
        if(!same(raster,previous,raster,source))
          throw new RangeError('Canvas transform would combine different protected pixels at '+I.coordinate(target,w).join(', '));
      }
      const chosen=new Map(plan.samples);
      if(!chosen.size)return map;
      const index=map.index.slice();
      for(const [p,source] of chosen)index[p]=source;
      return {...map,index,protectedSamples:chosen};
    }
    return {rows,forFrame};
  }
  function carry(details,frame,width,selection,sources){
    const all=details.map(row=>I.indices(row.pixels,width));
    const groups=table(I.carry(all.flat(),Array.from(sources)));
    const moved=new Map(),checks=[],locked=new Set();
    details.forEach((row,i)=>{
      const pixels=all[i],status=I.status(pixels.map(p=>!!selection[p]),!!row.kind,row.frame??'',frame??'');
      if(!status){for(const p of pixels)locked.add(p);return;}
      if(status===2)throw new RangeError('Select all pixels of a detail locked to this frame to carry '+row.id);
      const result=I.move(pixels,pixels.map(p=>groups.get(p)),width);
      if(result.discard)throw new RangeError('Transform would discard protected detail '+row.id);
      for(const check of result.checks)checks.push({id:row.id,...check});
      moved.set(row.id,{...row,pixels:result.pixels});
    });
    return {moved,checks,locked};
  }
  function carriedChange(carry,width,before,after){
    const i=I.first_change(carry.checks.map(c=>same(before,c.source,after,c.target)));
    const check=carry.checks[i];
    return check&&{id:check.id,at:I.coordinate(check.target,width)};
  }
  for(const [name,fn] of Object.entries({validate,active,at,paintLocks,changed,remap,carry,carriedChange}))
    provide('KIT.pixelProtection.'+name,fn);
}
