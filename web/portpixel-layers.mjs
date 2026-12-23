export function installLayers({ink,provide}){
  const I=ink('portpixel_layers'),stamp=ink('portpixel_stamp');
  const kinds = Object.freeze(['paint','mask','reference','group','surface']);
  const blends = Object.freeze(['normal','multiply','screen','overlay','add']);
  const keys = ['id','label','kind','parent','clip','visible','locked','opacity','blend','protect','destination','offset'];
  const id = value=>typeof value === 'string' && /^[a-z][a-z0-9-]{0,63}$/.test(value);
  const record = value=>value && Object.getPrototypeOf(value) === Object.prototype;
  const unit = value=>Number.isFinite(value) && value >= 0 && value <= 1;

  const validOffset=value=>Array.isArray(value)&&value.length===2&&Array.from(value).every(Number.isSafeInteger)&&I.valid_offset(...value);
  const encode=({id,kind='paint',parent='',clip='',opacity=1,visible=true,blend='normal',protect=false,locked=false,effectiveLock=locked})=>
    ({id,kind,parent,clip,opacity,visible,blend,protect,locked:effectiveLock});
  const unpack=stack=>Array.from(stack.rows.values());

  function prepare(layers) {
    if (!Array.isArray(layers) || !layers.length || layers.length > 64)
      throw new RangeError('A pixel stack needs 1–64 layers');
    const rows = new Map(), children = new Map([[undefined,[]]]);
    for (const layer of layers) {
      if (!record(layer) || Object.keys(layer).some(key=>!keys.includes(key)) || !id(layer.id) ||
          rows.has(layer.id) || (layer.kind !== undefined && !kinds.includes(layer.kind)) ||
          layer.label !== undefined && (typeof layer.label !== 'string' || !layer.label.trim()) ||
          ['visible','locked','protect'].some(key=>layer[key] !== undefined && typeof layer[key] !== 'boolean') ||
          layer.opacity !== undefined && !unit(layer.opacity) ||
          layer.blend !== undefined && !blends.includes(layer.blend) ||
          layer.offset !== undefined && (layer.kind === 'group' || !validOffset(layer.offset)))
        throw new TypeError('Pixel layers need unique IDs, known kinds and valid visibility, opacity and blend settings');
      const parent = rows.get(layer.parent);
      if (layer.parent !== undefined && parent?.kind !== 'group')
        throw new RangeError('Layer '+layer.id+' needs an earlier parent group');
      const clip = rows.get(layer.clip);
      if (layer.clip !== undefined && (!clip || clip.parent !== layer.parent ||
          clip.kind === 'reference' && layer.kind !== 'reference'))
        throw new RangeError('Layer '+layer.id+' must clip to an earlier compatible sibling');
      if (layer.kind === 'surface' ? !id(layer.destination) : layer.destination !== undefined)
        throw new TypeError('A surface layer needs a named scene destination');
      rows.set(layer.id,{...layer,kind:layer.kind??'paint',index:rows.size+1});
    }
    const list=Array.from(rows.values()),tree=I.tree(list.map(encode));
    list.forEach((row,i)=>{
      row.effectiveLock=tree.locked[i];
      children.get(list[tree.parent[i]-1]?.id).push(row);
      if(row.kind==='group')children.set(row.id,[]);
    });
    return {rows,children};
  }
  function descendants(stack,layer){
    const rows=unpack(stack);
    return [layer,...I.order(rows.map(encode),layer).filter(j=>!j.close).map(j=>rows[j.layer].id)];
  }
  function mergePlan(layers,{type,layer}){
    const stack=prepare(layers),plan=I.merge(unpack(stack).map(encode),type??'',layer??'',id(layer));
    if(plan.issue)throw new RangeError(plan.issue);
    const {target}=plan,knockouts=type==='merge-down';
    const removed=plan.removed.map(i=>layers[i].id);
    const inputs=type==='flatten'?layers:plan.inputs.map(i=>knockouts||layers[i].parent===layer?
      {...layers[i],parent:undefined}:layers[i]);
    const next=type==='flatten'?[{id:target,kind:'paint'}]:plan.next.map(i=>{
      if(layers[i].id!==target)return layers[i];
      if(!knockouts)return {...layers[i],kind:'paint'};
      const {opacity,blend,parent,clip,offset,...base}=layers[i];
      return {...base,...(parent!==undefined&&{parent})};
    });
    return {layers:next,target,inputs,removed,knockouts};
  }
  const none={pixels:[],trace:[]};
  const snapshot=p=>({alpha:p.alpha,color:p.alpha?p.color:null});
  function render(width,height,colors,stack,read,{capture,references=false,trace}={}){
    const rows=unpack(stack),layers=rows.map(encode),jobs=I.order(layers,'');
    const size=width*height,palette=Array.from(colors),masks=new Map(),sources=capture?new Map():undefined;
    const branches=new Map(),steps=[];
    const branch=(shown,steps)=>({state:I.blank(size),shown,steps,alpha:false});
    branches.set(undefined,branch(true,trace));
    for(const job of jobs){
      const row=rows[job.layer],layer=layers[job.layer],base=branches.get(row.parent);
      const group=row.kind==='group',clip=masks.get(row.clip);
      const painted=group?undefined:read(row.id);
      const child=job.close?branches.get(row.id):undefined;
      const style=I.style(layer,painted?.celOpacity??255,base.shown,!!references,
        group?!!child?.alpha:!!painted.alpha,stack.rows.get(row.clip)?.kind==='mask');
      if(base.steps&&!job.close){
        const step={id:row.id,label:row.label??row.id,kind:row.kind,blend:layer.blend,opacity:style.opacity,
          visible:style.visible,locked:style.locked,...(row.parent!==undefined&&{parent:row.parent}),
          ...(row.clip!==undefined&&{clip:{layer:row.clip,alpha:clip[0]}}),
          ...(row.destination!==undefined&&{destination:row.destination}),...(group&&{children:[]}),contributes:false};
        steps[job.layer]=step;
        base.steps.push(step);
      }
      const step=steps[job.layer];
      if(group&&!job.close){
        branches.set(row.id,branch(style.visible,step?.children));
        continue;
      }
      if(!group&&(capture===true||capture===row.id))sources.set(row.id,{...painted,clipping:clip,locked:style.locked});
      const before=base.state,inside=child?.state??none;
      const slots=painted?Array.from(painted.slots,v=>v??-1):[];
      const alpha=painted?.alpha?Array.from(painted.alpha,v=>v??255):[];
      const mask=clip?Array.from(clip):[];
      if(style.visible){
        const result=I.overlay(width,height,layer,row.index,style.opacity,palette,mask,before,inside,slots,alpha);
        if(result.issue)throw new RangeError(result.issue);
        base.state=result.state;
        masks.set(row.id,Uint8Array.from(result.coverage));
      }else masks.set(row.id,new Uint8Array(size));
      if(step){
        const sample=I.observe(layer,style.opacity,base.shown,style.visible,palette,mask,before,base.state,inside,slots,alpha);
        Object.assign(step,{slot:sample.slot<0?null:sample.slot,color:sample.slot<0?null:sample.color,
          sourceAlpha:sample.alpha,knockout:sample.slot===-2,status:sample.status});
        if(sample.effective>=0){
          step.effectiveAlpha=sample.effective;
          step.before=snapshot(sample.before);
          if(sample.written)step.after=snapshot(sample.after);
        }
      }
      base.alpha||=style.alpha;
      if(group)branches.delete(row.id);
    }
    const {state,alpha}=branches.get(undefined),{pixels}=state,owners=I.owners(state.trace);
    const raster={width,height,slots:Int16Array.from(pixels,p=>p.slot),owners:Uint8Array.from(owners,p=>p.owner),
      locks:Uint8Array.from(pixels,p=>p.locked),underSlots:Int16Array.from(owners,p=>p.underSlot),
      underOwners:Uint8Array.from(owners,p=>p.underOwner),layerIds:[null,...stack.rows.keys()],
      ...(sources&&{layerSources:sources}),...(alpha&&{opacity:Uint8Array.from(pixels,p=>p.alpha),mixedColors:Uint32Array.from(pixels,p=>p.color)})};
    return {raster,steps,layers,jobs};
  }
  const compose=(width,height,colors,stack,read,options)=>render(width,height,colors,stack,read,options).raster;
  function inspect(stack,colors,read,{references=false}={}){
    const trace=[];
    const {raster,steps,layers,jobs}=render(1,1,colors,stack,id=>{
      const {slot,alpha,celOpacity}=read(id);
      return {slots:[slot??-1],celOpacity,...(alpha!==undefined&&{alpha:[alpha]})};
    },{references,trace});
    const used=I.contributors(layers,steps.map(s=>({status:s.status,alpha:s.effectiveAlpha??0})),jobs);
    steps.forEach((s,i)=>{s.contributes=used[i+1];});
    const slot=raster.slots[0],alpha=I.inspection(slot,Array.from(raster.opacity??[]));
    return {layers:trace,alpha,slot:slot<0?null:slot,color:alpha?raster.mixedColors?.[0]??colors[slot]:null,
      layer:raster.layerIds[raster.owners[0]]};
  }
  function image(raster,colors){
    const packed=I.colors(Array.from(raster.slots),Array.from(raster.mixedColors??[]),Array.from(colors));
    return {width:raster.width,height:raster.height,rgba:Uint8Array.from(stamp.rgba(packed,Array.from(raster.opacity??[])))};
  }
  function bake(raster,colors,resolve,keepKnockouts=false){
    const slots=Array(raster.slots.length).fill(null),values=Array(slots.length).fill(255),knockouts=[];
    for(let p=0;p<slots.length;p++){
      const slot=raster.slots[p];
      const action=I.bake(slot,raster.owners?.[p]??0,!!keepKnockouts,raster.mixedColors?.[p]??colors[slot]??0);
      if(action.knockout)knockouts.push(p);
      if(action.color){
        slots[p]=resolve(action.color,undefined,slot);
        values[p]=raster.opacity?.[p]??255;
      }
    }
    const alpha=I.opacity(values);
    return {slots,...(alpha.length&&{alpha}),...(knockouts.length&&{knockouts})};
  }
  for(const [name,fn] of Object.entries({validOffset,prepare,descendants,mergePlan,compose,inspect,image,bake}))
    provide('KIT.pixelLayerStack.'+name,fn,{partial:['compose','inspect'].includes(name)});
}
