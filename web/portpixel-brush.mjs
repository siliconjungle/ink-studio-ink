export function installBrushes({ink,provide,load}){
  const I=ink('portpixel_brush'),P=ink('portpixel_brushplan'),S=ink('portpixel_swatch');
  const tools=name=>load('KIT.pixelPaintTools.'+name);
  const packed=slots=>slots.map(v=>v??-1);
  const format = 'ink-studio/pixel-brush';
  const integer = (n,lo,hi) => Number.isSafeInteger(n) && n >= lo && n <= hi;
  const fields = (value,keys) => value && Object.getPrototypeOf(value) === Object.prototype &&
    Object.keys(value).every(key => keys.includes(key));
  const bounded = (n,lo,hi) => Number.isFinite(n) && n >= lo && n <= hi;
  const scaleRange = pair => Array.isArray(pair) && pair.length === 2 &&
    Array.from(pair).every(n => bounded(n,0,4));
  const xy = (point,width,height) => Array.isArray(point) && point.length === 2 &&
    integer(point[0],0,width-1) && integer(point[1],0,height-1);
  const color = value => typeof value === 'string' && /^#[a-f\d]{6}$/i.test(value);
  const swatch = value => fields(value,['id','color']) && color(value.color) &&
    (value.id === undefined || typeof value.id === 'string' && /^[a-z][a-z0-9-]{0,63}$/.test(value.id));

  function validate(brush) {
    if (!fields(brush,['format','version','width','height','anchor','palette','slots','settings']) ||
        brush.format !== format || brush.version !== 1 ||
        !integer(brush.width,1,512) || !integer(brush.height,1,512) ||
        !xy(brush.anchor,brush.width,brush.height) || !Array.isArray(brush.palette) ||
        !integer(brush.palette.length,1,255) || !Array.from(brush.palette).every(swatch) ||
        !Array.isArray(brush.slots) || brush.slots.length !== brush.width*brush.height ||
        !Array.from(brush.slots).every(slot => slot === null || integer(slot,0,brush.palette.length-1)) ||
        !I.valid_slots(packed(brush.slots),brush.palette.length,brush.width,brush.height))
      throw new TypeError('A pixel brush needs a painted indexed shape and a native anchor');
    const { settings } = brush, tone = settings?.swatch;
    if (!fields(settings,['angle','size','swatch','dynamics']) || !Number.isFinite(settings.angle) ||
        Math.abs(settings.angle) > 360000 || !Array.isArray(settings.size) || settings.size.length !== 2 ||
        !Array.from(settings.size).every(n => integer(n,1,512)) ||
        !fields(tone,['mode','id','color']) ||
        !(tone.mode === 'original' && Object.keys(tone).length === 1 ||
          tone.mode === 'tint' && swatch({ color:tone.color,id:tone.id })))
      throw new TypeError('A pixel brush needs a finite angle, a bounded size and original or tint swatch settings');
    const { dynamics } = settings;
    if (dynamics !== undefined && (!fields(dynamics,['stabilization','pressure','velocity']) ||
        dynamics.stabilization !== undefined && !bounded(dynamics.stabilization,0,500) ||
        dynamics.pressure !== undefined && !scaleRange(dynamics.pressure) ||
        dynamics.velocity !== undefined && (!fields(dynamics.velocity,['speed','size']) ||
          !bounded(dynamics.velocity.speed,1,10000) || !scaleRange(dynamics.velocity.size))))
      throw new TypeError('Brush dynamics need stabilization in 0–500 ms, size scales in 0–4 and velocity speed in 1–10000 px/s');
    return brush;
  }

  function capture({ width,height,read,pixels,rect,anchor,settings } = {}) {
    if (!integer(width,1,512) || !integer(height,1,512) || typeof read !== 'function' ||
        (pixels === undefined) === (rect === undefined))
      throw new TypeError('Capture a brush from a pixel list or a rectangle on a native canvas');
    if (rect !== undefined) {
      if (!Array.isArray(rect) || rect.length !== 4 || !xy(rect.slice(0,2),width,height) ||
          !integer(rect[2],1,width-rect[0]) || !integer(rect[3],1,height-rect[1]))
        throw new RangeError('Brush selection rectangle must be inside the canvas');
    } else {
      if (!Array.isArray(pixels) || !integer(pixels.length,1,width*height))
        throw new RangeError('Brush capture needs at least one selected pixel');
      if(!Array.from(pixels).every(p=>xy(p,width,height)))throw new RangeError('Brush selection must be inside the canvas');
    }
    const plan=P.capture(width,height,rect??[],pixels??[]);
    if(plan.duplicate)throw new RangeError('Brush selection repeats a pixel');
    const ids=new Map(),entries=[];
    const keys=plan.points.map(p=>{
      const value=p.length?read(...p):null;
      if(value===null){entries.push(null);return 0;}
      if(!swatch(value))throw new TypeError('Brush capture needs named or unnamed RGB swatches');
      const entry={...value,color:value.color.toLowerCase()},key=JSON.stringify([entry.id,entry.color]);
      entries.push(entry);
      if(!ids.has(key))ids.set(key,ids.size+1);
      return ids.get(key);
    });
    const {indices,slots}=P.palette(keys);
    return validate({format,version:1,width:plan.w,height:plan.h,anchor:anchor??plan.anchor,
      palette:indices.map(i=>entries[i]),slots:slots.map(i=>i?i-1:null),
      settings:{angle:0,size:[plan.w,plan.h],swatch:{mode:'original'},...settings}});
  }

  function footprint(raw) {
    const brush = validate(raw);
    return rasterTip(brush,brush.settings.size);
  }

  function retained(raw) {
    const brush = validate(raw), {size,swatch:tone} = brush.settings;
    if (size.some(n=>n>128)) throw new RangeError('A retained brush tip needs a size of at most 128 × 128 pixels');
    const tip = rasterTip(brush,size);
    if (!tip.length) throw new RangeError('The retained brush tip has no painted pixels at this size and angle');
    const {left,top,width,height,slots:values}=I.retained(tip);
    const slots=Int16Array.from(values),min=[left,top];
    const {mode,...tint}=tone;
    const palette=brush.palette.map(entry=>({...(mode==='tint' ? tint : entry)}));
    function slotAt(x,y) {
      const index=I.slot_at(width,height,...min,+x,+y);
      return index<0?-1:slots[index];
    }
    return {min,width,height,slots,palette,slotAt};
  }

  function rasterTip({width,height,anchor,slots,settings},size,charge){
    const plan=I.plan(width,height,...anchor,settings.angle,...size);
    charge?.(plan.cost);
    return I.tip(width,height,packed(slots),plan);
  }
  function stroke(width,height,tip,points,emit,grid) {
    if (!integer(width,1,512) || !integer(height,1,512) || !Array.isArray(points) ||
        !integer(points.length,1,4096) || !Array.from(points).every(point=>grid ? grid.contains(point) : xy(point,width,height)))
      throw new RangeError('Brush stroke needs a bounded path inside the native grid');
    let cost = 0;
    function dab(x,y) {
      if ((cost=P.charge(cost,tip.length,false))<0) throw new RangeError('Brush stroke exceeds its native pixel budget');
      place(width,height,tip,x,y,emit,grid);
    }
    const path = tools('freehand')(dab);
    for (const point of points) path.add(point);
    const last = path.tip();
    if (last) dab(...last);
  }

  function place(width,height,tip,x,y,emit,grid){
    for(const [dx,dy,slot] of tip){
      const [u,v,p]=I.place(width,height,x,y,dx,dy);
      if(grid)grid.pixels(u,v,index=>emit(index,slot));
      else if(p>=0)emit(p,slot);
    }
  }

  function beginDynamicStroke(width,height,raw,emit,grid,large = false) {
    if (!tools('dimensions')(width,height,large) || typeof emit !== 'function')
      throw new TypeError('Brush dynamics need a native canvas and pixel callback');
    const brush = validate(raw), { size } = brush.settings;
    const { stabilization = 0,pressure = [1,1],velocity } = brush.settings.dynamics ?? {};
    let motion=P.start(),path=P.empty_path(),lastDab=[],lastTip,lastSize=0,count=0,cost=0,ended=false;
    const smallTips=new Map();
    function charge(work,dynamic=false){
      cost=P.charge(cost,work,dynamic);
      if(cost<0)throw new RangeError('Brush stroke exceeds its native pixel budget');
    }

    function extend(next,nextScale){
      const at=grid?grid.quantize(next):P.quantize(width,height,...next);
      const extension=P.extend(path,...at,nextScale,...size);
      for(const dab of extension.dabs){
        const action=P.action(lastDab,lastSize,dab);
        if(!action)continue;
        if(action===2){
          lastTip=smallTips.get(dab.key)??rasterTip(brush,dab.size,charge);
          if(P.cacheable(lastTip.length,smallTips.size))smallTips.set(dab.key,lastTip);
          lastSize=dab.key;
        }
        charge(lastTip.length,true);
        place(width,height,lastTip,dab.x,dab.y,emit,grid);
        lastDab=[dab.x,dab.y];
      }
      path=extension.path;
    }
    function add(sample) {
      if (ended || count >= 4096 || !fields(sample,['at','pressure','time']) ||
          !Array.isArray(sample.at) || sample.at.length !== 2 ||
          (grid ? !grid.contains(sample.at,true) :
            !bounded(sample.at[0],-.5,width-.5) || !bounded(sample.at[1],-.5,height-.5)) ||
          !bounded(sample.pressure,0,1) || !bounded(sample.time,count?motion.time:0,Number.MAX_SAFE_INTEGER))
        throw new RangeError('Brush samples need in-grid positions, pressure in 0–1 and ordered elapsed milliseconds (up to 4096 samples)');
      const next=P.motion(motion,...sample.at,sample.time,sample.pressure,stabilization,...pressure,velocity?.speed??0,...(velocity?.size??[1,1]));
      extend([next.u,next.v],next.scale);
      motion=next;
      count++;
    }
    function finish() {
      if (!count) throw new RangeError('A dynamic brush stroke needs at least one sample');
      if (ended) return;
      // Bring the stabilized path to the release point without changing its last size.
      extend([motion.x,motion.y],path.scale);
      ended = true;
    }

    return { add,finish };
  }

  function dynamicStroke(width,height,brush,samples,emit,grid,large = false) {
    if (!Array.isArray(samples) || !integer(samples.length,1,4096))
      throw new RangeError('A dynamic brush stroke needs 1–4096 samples');
    const stroke = beginDynamicStroke(width,height,brush,emit,grid,large);
    for (const sample of samples) stroke.add(sample);
    stroke.finish();
  }

  function shade(shading,swatches) {
    function apply(ramp=[]){
      return (slot,alpha)=>{
        const next=I.shade(shading.mode,ramp,slot??-1,alpha??0,shading.step??shading.value??0);
        return next<0?undefined:next;
      };
    }
    if(fields(shading,['mode'])&&shading.mode==='recolor')return apply();
    if(fields(shading,['mode','value'])&&shading.mode==='alpha'&&integer(shading.value,0,255))return apply();
    if (!fields(shading,['mode','ramp','step']) || shading.mode !== 'ramp' ||
        !Array.isArray(shading.ramp) || !integer(shading.ramp.length,2,255) ||
        !integer(shading.step,-254,254) || !shading.step)
      throw new TypeError('Brush shading needs recolor, a ramp with a nonzero step, or an alpha byte');
    const ramp = Array.from(shading.ramp,id=>swatches.indexOf(id));
    if (ramp.includes(-1) || new Set(ramp).size !== ramp.length)
      throw new RangeError('A brush ramp needs distinct, existing target swatches');
    return apply(ramp);
  }

  function resolvePalette(brush,entries,{ limit = 255,named = false,used,preserveIds = false } = {}) {
    const palette = entries.slice(), tone = brush.settings.swatch;
    const colors=palette.map(e=>({id:e.id??'',rgb:e.color.toLowerCase()}));
    const mapping=brush.palette.map((entry,slot)=>{
      if(used&&!used.has(slot))return;
      const value=tone.mode==='tint'?tone:entry,rgb=value.color.toLowerCase();
      const choice=S.resolve(colors,value.id??'',rgb,!!preserveIds);
      if(choice.slot===palette.length){
        if(palette.length>=limit)throw new RangeError('Brush colors exceed the target palette limit');
        colors.push({id:named?choice.id:'',rgb});
        palette.push({...(named&&{id:choice.id}),color:rgb});
      }
      return choice.slot;
    });
    return {palette,mapping};
  }
  for(const [name,fn] of Object.entries({validate,capture,footprint,retained,stroke,beginDynamicStroke,dynamicStroke,shade,resolvePalette}))
    provide('KIT.pixelBrushes.'+name,fn);
}
