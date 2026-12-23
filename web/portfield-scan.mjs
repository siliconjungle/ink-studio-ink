// Host storage mirrors FrameComposite's binary32 masks and premultiplied float layer.
export function scan(I,w,h,commands,hard,color,bitmap,T){
  const positive=n=>Number.isSafeInteger(n)&&n>0;
  if(!positive(w)||!positive(h)||w>8192||h>8192||w*h>8e6||!['hard','smooth'].includes(hard))
    throw new RangeError('Invalid screen drawing dimensions, edge filter or command count');
  const layer={w,h},budget=64e6,sx=1,sy=1;
  const data=new Float32Array(w*h*4);
  const finite = Number.isFinite;
  const tuple = (p, n) => Array.isArray(p) && p.length === n && Array.from(p).every(x => finite(x) && Math.abs(x) <= 1e12);
  const check = (ok, message) => { if (!ok) throw new TypeError(message); };
  const keys = (value, allowed, name) => check(value && typeof value === 'object' && !Array.isArray(value) &&
    Object.keys(value).every(key => allowed.includes(key)), 'Invalid ' + name);
  const bounded = (value, min, max) => finite(value) && value >= min && value <= max;
  function vector(value, n, name) {
    check(tuple(value, n), name + ' needs a finite ' + (n === 3 ? 'XYZ' : 'XY') + ' vector');
    return value.slice();
  }

  const sizeValue = (value, name) => {
    check(bounded(value, 1e-8, 1e9), name + ' must be positive and finite');
    return value;
  };
  function unit(value, n, name) {
    const direction = vector(value, n, name), length = Math.hypot(...direction);
    check(length >= 1e-8, name + ' needs a nonzero direction');
    return pair(T.unit(...direction));
  }

  function dimension(value, field, space) {
    const units = value ?? 'px';
    check(units === 'px' || units === 'world' && space === 'world', field + ' must be px or world units on a world primitive');
    return units;
  }

  function head(raw, space) {
    const units = dimension(raw.headUnits, 'headUnits', space);
    return { units, length: sizeValue(raw.headLength ?? (units === 'px' ? 10 : .25), 'Head length'),
      width: sizeValue(raw.headWidth ?? (units === 'px' ? 8 : .2), 'Head width') };
  }

  function points(value, n, minimum, name) {
    check(Array.isArray(value) && value.length >= minimum && value.length <= 4096,
      name + ' needs ' + minimum + ' to 4096 points');
    return Array.from(value, row => vector(row, n, name));
  }

  function falloff(raw) {
    if (raw === undefined || raw === false) return null;
    keys(raw, ['type', 'from', 'to', 'center', 'radii', 'opacity', 'curve'], 'drawing falloff');
    const { type = 'linear', opacity = [1,0], curve = 'smooth' } = raw;
    check(tuple(opacity,2) && opacity.every(value => bounded(value,0,1)) &&
      (curve === 'linear' || curve === 'smooth'), 'Drawing falloff needs two opacities in [0, 1] and a linear or smooth curve');
    let coordinate;
    if (type === 'linear') {
      check(raw.center === undefined && raw.radii === undefined, 'Linear falloff uses from and to');
      const [x,y] = vector(raw.from,2,'Falloff start'), [tx,ty] = vector(raw.to,2,'Falloff end');
      const dx = tx-x, dy = ty-y, distance = dx*dx+dy*dy;
      check(distance >= 1e-16, 'Linear falloff needs distinct endpoints');
      coordinate = (u,v) => I.linear(u,v,x,y,dx,dy,distance);
    } else {
      check(type === 'radial' && raw.from === undefined && raw.to === undefined, 'Drawing falloff must be linear or radial');
      const [x,y] = vector(raw.center,2,'Falloff center'), [inner,outer] = vector(raw.radii,2,'Falloff radii');
      check(inner >= 0 && outer > inner, 'Radial falloff needs increasing nonnegative radii');
      coordinate = (u,v) => I.radial(u,v,x,y,inner,outer);
    }
    const [start,end] = opacity;
    return (u,v)=>I.fade(coordinate(u,v),start,end,curve==='smooth');
  }

  const mask = new Float32Array(layer.w * layer.h);
  let dirty, work = 0;
  function spend(cost) {
    if (budget !== undefined && (work += cost) > budget) throw new RangeError('Drawing exceeds its raster work budget');
  }
  function bounds(x, y, right, bottom) {
    const {x:x0,y:y0,right:x1,bottom:y1}=T.clip(x,y,right,bottom,w,h);
    if (x1 <= x0 || y1 <= y0) return null;
    spend((x1 - x0) * (y1 - y0));
    dirty = dirty ? [Math.min(x0, dirty[0]), Math.min(y0, dirty[1]), Math.max(x1, dirty[2]), Math.max(y1, dirty[3])] :
      [x0, y0, x1, y1];
    return [x0, y0, x1, y1];
  }
  function raster(x, y, right, bottom, sample) {
    const area = bounds(x, y, right, bottom);
    if (!area) return;
    const [x0,y0,x1,y1] = area;
    for (let j = y0; j < y1; j++) for (let i = x0; i < x1; i++) {
      const p = j * layer.w + i;
      mask[p] = Math.max(mask[p], sample(i * sx, j * sy));
    }
  }
  function line([ax,ay], [bx,by], width, lastWidth = width) {
    const radius=width*.5,endRadius=lastWidth*.5;
    const {x,y,right,bottom}=T.lineBox(ax,ay,bx,by,radius,endRadius);
    raster(x,y,right,bottom,(u,v)=>I.line(u,v,ax,ay,bx-ax,by-ay,radius,endRadius));
  }
  function polygon(rings) {
    if (!rings.length) return;
    const points = rings.flat(), xs = points.map(p => p[0]), ys = points.map(p => p[1]);
    const area = bounds(Math.min(...xs), Math.min(...ys), Math.max(...xs), Math.max(...ys));
    if (!area) return;
    const [x0,y0,x1,y1] = area;
    const edges=T.edges(rings.map(row=>row.map(uv)));
    spend((y1-y0)*4*(edges.length+x1-x0));
    for(let y=y0;y<y1;y++){
      const row=T.scan(edges,x0,x1,y);
      for(let x=x0;x<x1;x++){
        const p=y*w+x;
        mask[p]=Math.max(mask[p],row[x-x0]);
      }
    }
  }
  function paint(rgba, falloff) {
    if (!dirty) return;
    const [x0,y0,x1,y1] = dirty;
    spend((x1-x0)*(y1-y0));
    for (let y = y0; y < y1; y++) for (let x = x0; x < x1; x++) {
      const p = y*layer.w+x;
      if (!mask[p]) continue;
      const a=I.opacity(rgba[3],falloff?falloff(x+.5,y+.5):1,mask[p],hard==='hard'),q=p*4;
      for(let c=0;c<4;c++)data[q+c]=I.paint(data[q+c],c===3?255:rgba[c],a);
      mask[p] = 0;
    }
    dirty = undefined;
  }

  function stroke(path,closed,width,weights){
    for(let i=1;i<path.length+Number(closed);i++){
      const j=i%path.length,a=width*(weights?.[i-1]??1),b=width*(weights?.[j]??1);
      if(a||b)line(path[i-1],path[j],a,b);
    }
  }
  const uv=([x,y])=>({x,y}),pair=({x,y})=>[x,y];
  function technical(raw){
    const {type,color:tint,width,widthUnits}=raw,space='screen',axes=[[1,0],[0,1]],n=2;
    const baseKeys=['type','space','widthUnits','width','color','falloff'];
    const headKeys=['headUnits','headLength','headWidth'];
    const units=dimension(widthUnits,'widthUnits',space);
    const style={units,width:sizeValue(width??1,'Stroke width'),color:color(tint)};
    const draw={type,style,falloff:falloff(raw.falloff)};
    switch(type){
      case 'arrow': {
        keys(raw, [...baseKeys, ...headKeys, 'from', 'to'], 'arrow command');
        return { ...draw, from: vector(raw.from, n, 'Arrow start'), to: vector(raw.to, n, 'Arrow tip'), head: head(raw, space) };
      }
      case 'registrationGrid': {
        keys(raw, [...baseKeys, 'origin', 'u', 'v', 'step', 'guides', 'crosses', 'omit', 'markColor', 'markWidth'],
          'registration grid command');
        const { origin, u = axes[0], v = axes[1], step: size = 1, guides = [], crosses = [], omit = [],
          markColor, markWidth } = raw;
        const U = unit(u,n,'Registration U axis'), V = unit(v,n,'Registration V axis');
        check(Math.abs(U.reduce((sum,x,i) => sum+x*V[i],0)) <= 1e-6, 'Registration axes must be perpendicular');
        const spacing = Array.isArray(size) ? vector(size,2,'Registration step') : [size,size];
        spacing.forEach(value => sizeValue(value,'Registration step'));
        check(Array.isArray(guides) && guides.length <= 128 && Array.isArray(crosses) && crosses.length <= 128 &&
          guides.length+crosses.length > 0 && Array.isArray(omit) && omit.length <= 32,
          'Registration allows 128 guides, 128 crosses and 32 cutouts');
        const cell = value => bounded(value,-4096,4096);
        let segments = crosses.length*2;
        const lines = Array.from(guides, guide => {
          keys(guide,['axis','index','span','dash'],'registration guide');
          const {axis, index, span, dash} = guide;
          check((axis === 'u' || axis === 'v') && cell(index) &&
            tuple(span,2) && span.every(cell) && span[1] > span[0],
            'A guide needs a u or v axis, perpendicular index, and increasing span in cells');
          check(dash === undefined || tuple(dash,2) && dash.every(value => bounded(value,1e-5,8192)),
            'Guide dash on and off lengths must be positive');
          segments += (dash ? Math.ceil((span[1]-span[0])/(dash[0]+dash[1])) : 1)+omit.length;
          check(segments <= 4096,'Registration grid exceeds its segment budget');
          return { axis, index, span: span.slice(), dash: dash?.slice() };
        });
        return { ...draw, origin: vector(origin,n,'Registration origin'), u: U, v: V, spacing, lines,
          crosses: Array.from(crosses, mark => {
            keys(mark,['at','size'],'registration cross');
            check(tuple(mark.at,2) && mark.at.every(cell),'A registration cross needs cell coordinates');
            return { at: mark.at.slice(), size: sizeValue(mark.size,'Registration cross size') };
          }),
          omit: Array.from(omit, rect => {
            check(tuple(rect,4) && rect.every(cell) && rect[2] > 0 && rect[3] > 0,
              'A registration cutout needs cell coordinates and positive size');
            return rect.slice();
          }),
          mark: { ...style, color: color(markColor ?? tint), width: sizeValue(markWidth ?? style.width,'Registration mark width') } };
      }
      case 'grid': {
        keys(raw, [...baseKeys, 'origin', 'u', 'v', 'step', 'counts', 'majorEvery', 'majorColor', 'majorWidth',
          'uFalloff', 'vFalloff'], 'grid command');
        const { origin, u = axes[0], v = axes[1], step: size = 1, counts, majorEvery = 5, majorColor, majorWidth } = raw;
        const spacing = Array.isArray(size) ? vector(size, 2, 'Grid step') : [size, size];
        spacing.forEach(value => sizeValue(value, 'Grid step'));
        const U = unit(u, n, 'Grid U axis'), V = unit(v, n, 'Grid V axis');
        check(Math.abs(U.reduce((sum, x, i) => sum + x * V[i], 0)) <= 1e-6 &&
          tuple(counts, 2) && counts.every(value => Number.isInteger(value) && bounded(value, 1, 256)) &&
          Number.isInteger(majorEvery) && bounded(majorEvery, 1, 256),
          'Grid needs perpendicular axes, 1 to 256 cells per side, and positive major spacing');
        const axisFalloff = [raw.uFalloff,raw.vFalloff].map(value => value === undefined ? draw.falloff : falloff(value));
        return { ...draw, origin: vector(origin, n, 'Grid origin'), u: U, v: V, spacing, counts: counts.slice(), majorEvery, axisFalloff,
          major: { ...style, width: sizeValue(majorWidth ?? style.width, 'Major line width'), color: color(majorColor ?? tint) } };
      }
      case 'rayFan': {
        keys(raw, [...baseKeys, 'origin', 'u', 'v', 'angles', 'radii', 'count'], 'ray fan command');
        const { origin, u = axes[0], v = axes[1], angles, radii, count = 48 } = raw;
        const U = unit(u,n,'Ray fan U axis'), V = unit(v,n,'Ray fan V axis');
        const [start,end] = vector(angles,2,'Ray fan angles');
        const [inner,outer] = vector(radii,2,'Ray fan radii');
        const span = end-start, turn = Math.PI*2;
        check(Math.abs(U.reduce((sum,x,i) => sum+x*V[i],0)) <= 1e-6 &&
          span !== 0 && Math.abs(span) <= turn+1e-10 && inner >= 0 && outer > inner &&
          Number.isInteger(count) && bounded(count,2,256),
          'Ray fan needs perpendicular axes, a sweep of up to one turn, increasing radii and 2 to 256 rays');
        return { ...draw, origin: vector(origin,n,'Ray fan origin'), u: U, v: V, inner, outer, start,
          count,span };
      }

    }
  }
  function drawTechnical(draw){
    const {type,style,falloff:fade}=draw;
    function segments(rows,w=style.width){for(const row of rows)line(pair(row.a),pair(row.b),w);}
    if(type==='arrow'){
      const p=T.arrow(uv(draw.from),uv(draw.to),draw.head.width,draw.head.length).map(pair);
      if(p.length)line(p[0],p[1],style.width);
      if(p.length>2)polygon([[p[2],p[3],p[4]]]);
      paint(style.color,fade);
      return;
    }
    const p=uv(draw.origin),u=uv(draw.u),v=uv(draw.v);
    if(type==='rayFan'){
      segments(T.rays(p,u,v,draw.start,draw.span,draw.inner,draw.outer,draw.count));
      paint(style.color,fade);
    }else if(type==='registrationGrid'){
      const grid={p,u,v,s:draw.spacing[0],t:draw.spacing[1]};
      const omit=draw.omit.map(([x,y,w,h])=>({x,y,w,h}));
      for(const guide of draw.lines)
        segments(T.guide(grid,guide.axis==='u',guide.index,...guide.span,...(guide.dash??[0,0]),omit));
      paint(style.color,fade);
      for(const mark of draw.crosses)segments(T.marks(grid,...mark.at,mark.size),draw.mark.width);
      paint(draw.mark.color,fade);
    }else{
      const [uf,vf]=draw.axisFalloff;
      const same=draw.major.width===style.width&&draw.major.color.every((v,i)=>v===style.color[i]);
      const batch=(style,fade)=>({style,fade,rows:[]});
      const ul=batch(style,uf),vl=uf===vf?ul:batch(style,vf);
      const um=same?ul:batch(draw.major,uf),vm=same?vl:ul===vl?um:batch(draw.major,vf);
      for(const [i,a,b,lines,major] of [[0,u,v,vl,vm],[1,v,u,ul,um]]){
        const items=T.grid(p,a,b,draw.spacing[i],draw.spacing[1-i]*draw.counts[1-i],draw.counts[i],draw.majorEvery);
        for(const row of items)(row.major?major:lines).rows.push(row);
      }
      for(const group of new Set([ul,vl,um,vm])){
        segments(group.rows,group.style.width);
        paint(group.style.color,group.fade);
      }
    }
  }
  for(const raw of commands){
    if(raw.type==='text'){
      const {at:[x,y],stamp}=bitmap(raw);
      raster(x,y,x+stamp.width,y+stamp.height,(u,v)=>Number(stamp.data[((v-y)*stamp.width+u-x)*4+3]>0));
      paint(stamp.color);
    }else if(['arrow','rayFan','registrationGrid','grid'].includes(raw.type)){
      drawTechnical(technical(raw));
    }else if(!['polygon','path','rect'].includes(raw.type)){
      throw new TypeError('Standalone drawing commands use screen-space shapes and bitmap text');
    }else if(raw.type==='rect'){
      const [x,y,width,height]=raw.rect,right=x+width,bottom=y+height;
      const rgba=color(raw.color),fade=falloff(raw.falloff);
      raster(x,y,right,bottom,(u,v)=>I.rectangle(u,v,x,y,right,bottom));
      paint(rgba,fade);
    }else{
      const base=['type','space','widthUnits','width','color','falloff'];
      check((raw.widthUnits??'px')==='px','widthUnits must be px or world units on a world primitive');
      const width=raw.width??1;
      check(bounded(width,1e-8,1e9),'Stroke width must be positive and finite');
      const rgba=color(raw.color),fade=falloff(raw.falloff);
      if(raw.type==='path'){
        const path=points(raw.points,2,2,'Path'),weights=raw.weights;
        check(weights===undefined||tuple(weights,path.length)&&weights.every(v=>bounded(v,0,16)),
          'Path weights need one multiplier in [0, 16] per point');
        stroke(path,raw.closed,width,weights);
        paint(rgba,fade);
      }else{
        keys(raw,[...base,'points','rings','fill','stroke','fillFalloff','strokeFalloff'],'polygon command');
        check((raw.points===undefined)!==(raw.rings===undefined),'Polygon needs points or rings');
        const rings=raw.rings??[raw.points];
        check(Array.isArray(rings)&&rings.length>0&&rings.length<=64,'Polygon needs 1 to 64 rings');
        const cooked=Array.from(rings,ring=>points(ring,2,3,'Polygon ring'));
        check(cooked.reduce((n,ring)=>n+ring.length,0)<=4096,'Polygon exceeds its vertex budget');
        check(raw.fill!==false||raw.stroke!==undefined&&raw.stroke!==false,'Polygon needs a fill or stroke');
        const fill=raw.fill===false?null:color(raw.fill??raw.color);
        const fillFade=raw.fillFalloff===undefined?fade:falloff(raw.fillFalloff);
        const lineFade=raw.strokeFalloff===undefined?fade:falloff(raw.strokeFalloff);
        const outline=raw.stroke===undefined||raw.stroke===false?null:color(raw.stroke);
        if(fill){polygon(cooked);paint(fill,fillFade);}
        if(outline){
          for(const ring of cooked)stroke(ring,true,width);
          paint(outline,lineFade);
        }
      }
    }
  }
  const out=new Uint8Array(data.length);
  for(let i=0;i<data.length;i+=4){
    const a=data[i+3];
    out[i+3]=I.alpha(a);
    if(out[i+3])for(let c=0;c<3;c++)out[i+c]=I.straight(data[i+c],a);
  }
  return {width:w,height:h,channels:4,data:out};
}
