// Host storage mirrors FrameComposite's binary32 masks and premultiplied float layer.
export function scan(I,w,h,commands,hard,color,bitmap){
  const positive=n=>Number.isSafeInteger(n)&&n>0;
  if(!positive(w)||!positive(h)||w>8192||h>8192||w*h>8e6||!['hard','smooth'].includes(hard))
    throw new RangeError('Invalid screen drawing dimensions, edge filter or command count');
  const layer={w,h},budget=64e6,sx=1,sy=1;
  const data=new Float32Array(w*h*4),clamp=n=>Math.max(0,Math.min(1,n));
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
  let dirty, coverage, work = 0;
  function spend(cost) {
    if (budget !== undefined && (work += cost) > budget) throw new RangeError('Drawing exceeds its raster work budget');
  }
  function bounds(x, y, right, bottom) {
    const x0 = Math.max(0, Math.floor(x / sx)), y0 = Math.max(0, Math.floor(y / sy));
    const x1 = Math.min(layer.w, Math.ceil(right / sx)), y1 = Math.min(layer.h, Math.ceil(bottom / sy));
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
    const radius = width*.5, endRadius = lastWidth*.5, reach = Math.max(radius,endRadius) + .5;
    const dx = bx-ax, dy = by-ay;
    raster(Math.min(ax,bx)-reach, Math.min(ay,by)-reach, Math.max(ax,bx)+reach, Math.max(ay,by)+reach, (x,y) =>
      I.line(x,y,ax,ay,dx,dy,radius,endRadius));
  }
  function polygon(rings) {
    if (!rings.length) return;
    const points = rings.flat(), xs = points.map(p => p[0]), ys = points.map(p => p[1]);
    const area = bounds(Math.min(...xs), Math.min(...ys), Math.max(...xs), Math.max(...ys));
    if (!area) return;
    const [x0,y0,x1,y1] = area;
    const edges = rings.flatMap(ring => ring.map((a,i) => [a,ring[(i+1)%ring.length]]));
    coverage ??= new Float32Array(layer.w);
    const samples = 4;
    spend((y1-y0)*samples*(edges.length+x1-x0));
    for (let y = y0; y < y1; y++) {
      coverage.fill(0,x0,x1);
      for (let sub = 0; sub < samples; sub++) {
        const at = (y + (sub+.5)/samples)*sy, crossings = [];
        for (const [[ax,ay],[bx,by]] of edges)
          if ((ay > at) !== (by > at)) crossings.push(I.crossing(ax,ay,bx,by,at));
        crossings.sort((a,b) => a-b);
        for (let i = 0; i+1 < crossings.length; i += 2) {
          const left = crossings[i], right = crossings[i+1];
          const start = Math.max(x0,Math.floor(left/sx)), end = Math.min(x1,Math.ceil(right/sx));
          for (let x = start; x < end; x++)
            coverage[x]=I.cover(coverage[x],x,left,right);
        }
      }
      for (let x = x0; x < x1; x++) {
        const p = y*layer.w+x;
        mask[p] = Math.max(mask[p],clamp(coverage[x]));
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
  for(const raw of commands){
    if(raw.type==='text'){
      const {at:[x,y],stamp}=bitmap(raw);
      raster(x,y,x+stamp.width,y+stamp.height,(u,v)=>Number(stamp.data[((v-y)*stamp.width+u-x)*4+3]>0));
      paint(stamp.color);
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
