import {scan} from './portfield-scan.mjs';
import {validRaster} from './portfield-raster.mjs';
import {numberValue} from './numeric-values.mjs';
const record=value=>value!==null&&typeof value==='object'&&!Array.isArray(value);
const xy=({x,y})=>[numberValue(x),numberValue(y)];
const check=(ok,message)=>{if(!ok)throw new TypeError(message);};
  function solidColor(value = '#ffffff') {
    check(typeof value === 'string' && /^#[0-9a-f]{6}([0-9a-f]{2})?$/i.test(value), 'Drawing color must be #rrggbb or #rrggbbaa');
    const rgba = value.slice(1).match(/../g).map(pair => parseInt(pair, 16));
    return rgba.length === 3 ? [...rgba, 255] : rgba;
  }

  function readFont(atlas, custom = {}) {
    const glyphs = new Map();
    atlas.chars.forEach((ch, i) => {
      if (glyphs.has(ch)) return;
      const rows = new Uint8Array(48),
        x = (i % atlas.per) * 6,
        y = Math.floor(i / atlas.per) * 8;
      for (let v = 0; v < 8; v++)
        for (let u = 0; u < 6; u++) rows[v * 6 + u] = atlas.font.data[(y + v) * atlas.font.w + x + u];
      glyphs.set(ch, rows);
    });
    for (const [ch, rows] of Object.entries(custom)) {
      if (
        [...ch].length !== 1 ||
        !Array.isArray(rows) ||
        rows.length > 8 ||
        rows.some(row => typeof row !== 'string' || row.length > 6)
      )
        throw new TypeError('Custom inspection glyphs need up to eight rows of six pixels');
      const data = new Uint8Array(48);
      rows.forEach((row, y) =>
        [...row].forEach((v, x) => {
          data[y * 6 + x] = v === '#' ? 255 : 0;
        })
      );
      glyphs.set(ch, data);
    }
    return glyphs;
  }

function geometry(I,R,original){
  const finite = Number.isFinite, maxPoints = 2048;
  const tuple = (value, n, valid = finite) => Array.isArray(value) && value.length === n && Array.from(value).every(valid);
  const point=value=>tuple(value,2)&&I.point(...value);
  const solid=solidColor;

  // Only normalized M/L/H/V/Q/C/A/Z tokens reach this sampler.
  function flatten(tokens,steps){
    const paths=[];
    let p=[0,0],points;
    for(let i=0;i<tokens.length;){
      const cmd=tokens[i++],type=cmd.toUpperCase();
      const [ox,oy]=cmd===type?[0,0]:p;
      const next=()=>xy(I.shift(ox,oy,tokens[i++],tokens[i++]));
      if(type==='M'){
        p=next();points=[p];paths.push(points);
      }else if(type==='Z')p=points[0];
      else if(type==='C'||type==='Q'){
        let a=next(),b=type==='C'?next():null;
        const end=next();
        if(!b){
          b=end.map((x,j)=>I.control(x,a[j]));
          a=p.map((x,j)=>I.control(x,a[j]));
        }
        for(let k=1;k<=steps;k++)points.push(p.map((x,j)=>I.bezier(x,a[j],b[j],end[j],k,steps)));
        p=end;
      }else if(type==='A'){
        const rx=tokens[i++],ry=tokens[i++],angle=tokens[i++],large=!!tokens[i++],sweep=!!tokens[i++];
        const end=next(),arc=I.arc(...p,...end,rx,ry,angle,large,sweep);
        for(let k=1;k<=2*steps;k++)points.push(xy(I.sample(arc,k,2*steps)));
        p=end;
      }else{
        p=type==='H'?[ox+tokens[i++],p[1]]:type==='V'?[p[0],oy+tokens[i++]]:next();
        points.push(p);
      }
    }
    return paths;
  }

  function pathSource(source) {
    const points = Array.isArray(source) ? source : source?.points;
    const closed = source?.closed ?? false;
    if (!Array.isArray(points) || points.length < (closed ? 3 : 2) || points.length > maxPoints ||
        !Array.from(points).every(point) || typeof closed !== 'boolean')
      throw new TypeError('Drawing needs a bounded 2D path');
    return {points, closed};
  }

  const arity = {M:2,L:2,H:1,V:1,Q:4,C:6,A:7,Z:0};
  function contours(d, steps = 12) {
    if (typeof d !== 'string' || d.length > 24000 || !Number.isSafeInteger(steps) || steps < 1 || steps > 64)
      throw new RangeError('Invalid drawing path text or curve steps');
    const tokenPattern = /[MLHVQCAZmlhvqcaz]|[+-]?(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?/gi;
    const tokens = [];
    let end = 0;
    for (const match of d.matchAll(tokenPattern)) {
      if (!/^[\s,]*$/.test(d.slice(end, match.index))) throw new SyntaxError('Invalid drawing path token');
      end = match.index + match[0].length;
      tokens.push(match[0]);
    }
    if (!/^[\s,]*$/.test(d.slice(end))) throw new SyntaxError('Invalid drawing path token');
    if (!/^[Mm]$/.test(tokens[0])) throw new SyntaxError('A drawing path must start with M or m');
    const normalized = [], closed = [];
    let command, visits = 0;
    for (let i = 0; i < tokens.length;) {
      if (/^[A-Za-z]$/.test(tokens[i])) command = tokens[i++];
      if (!command) throw new SyntaxError('Expected a drawing path command');
      const type = command.toUpperCase(), n = arity[type];
      const args = tokens.slice(i, i + n).map(Number);
      if (args.length !== n || !args.every(value => finite(value) && Math.abs(value) <= 1e9))
        throw new SyntaxError('Wrong arguments for drawing path command ' + command);
      i += n;
      if (type !== 'M' && closed.at(-1)) throw new SyntaxError('A closed contour must be followed by a move command');
      if (type === 'M') closed.push(false);
      if (type === 'Z') closed[closed.length - 1] = true;
      if (type === 'A' && (!args.slice(3,5).every(flag => flag === 0 || flag === 1)))
        throw new SyntaxError('Arc flags must be zero or one');
      visits=I.visits(visits,steps,type==='A',type==='C'||type==='Q');
      if (visits > maxPoints) throw new RangeError('Drawing path exceeds its point budget');
      const straightArc = type === 'A' && (!args[0] || !args[1]);
      normalized.push(straightArc ? (command === 'a' ? 'l' : 'L') : command, ...(straightArc ? args.slice(5) : args).map(n=>n===0?0:n));
      if (type === 'M') command = command === 'm' ? 'l' : 'L';
      if (type === 'Z') command = undefined;
    }
    return flatten(normalized,steps).map((points,i) => pathSource({points, closed:closed[i]}));
  }

  function path(d, {steps} = {}) {
    const result = contours(d, steps);
    if (result.length !== 1) throw new TypeError('A typed path needs one contour');
    return result[0];
  }

  function ribbon(source, {width = 1, miterLimit = 3, fill = '#ffffff', stroke, strokeWidth} = {}) {
    const {points, closed} = pathSource(source), count = points.length;
    const widths = Array.isArray(width) ? width : points.map(() => width);
    if (!tuple(widths, count, n => finite(n) && n >= 0 && n <= 16384) || !widths.some(n => n > 0) ||
        !finite(miterLimit) || miterLimit < 1 || miterLimit > 32)
      throw new RangeError('Ribbon needs a nonzero width and a finite miter limit');
    const normals = points.slice(0, closed ? count : count - 1).map(([x,y],i) => {
      const normal=I.normal(x,y,...points[(i+1)%count]);
      if(!normal.x&&!normal.y)throw new RangeError('Ribbon points must have distinct consecutive positions');
      return normal;
    });
    const left = [], right = [];
    for (let i = 0; i < count; i++) {
      const after = normals[i] ?? normals.at(-1), before = normals[i - 1] ?? (closed ? normals.at(-1) : after);
      const {lx,ly,rx,ry}=I.join(...points[i],before,after,widths[i],miterLimit);
      left.push([lx,ly]);right.push([rx,ry]);
    }
    const rings = closed ? [left,right] : [[...left,...right.reverse()]];
    return {type:'polygon',rings,fill,...(stroke !== undefined && {stroke}),...(strokeWidth !== undefined && {width:strokeWidth})};
  }

  let glyphs;
  function text(value, {scale = 1, tracking = 0, leading = 0, align = 'left', columns, color = '#ffffff', customGlyphs, kerning = {}} = {}) {
    if (typeof value !== 'string' || value.length > 4096 || ![scale,tracking,leading].every(Number.isSafeInteger) ||
        scale < 1 || scale > 32 || tracking < 0 || tracking > 256 || leading < 0 || leading > 256 ||
        !['left','center','right'].includes(align) || columns !== undefined && (!Number.isSafeInteger(columns) || columns < 1))
      throw new RangeError('Invalid bitmap text or layout options');
    glyphs ??= readFont(original('KIT.ascii.atlas')());
    if (customGlyphs !== undefined && (!record(customGlyphs) || Object.keys(customGlyphs).length > 256))
      throw new TypeError('Bitmap custom glyphs need a bounded character map');
    const font = customGlyphs === undefined ? glyphs : readFont(original('KIT.ascii.atlas')(),customGlyphs);
    const rows = value.replace(/\r\n?/g,'\n').split('\n').flatMap(line => {
      const chars = Array.from(line);
      if (!columns || chars.length <= columns) return [chars];
      return Array.from({length:Math.ceil(chars.length/columns)},(_,i)=>chars.slice(i*columns,(i+1)*columns));
    });
    const rgba = solid(color), cell = 6*scale + tracking, step = 8*scale + leading;
    if (!record(kerning) || Object.keys(kerning).length > 4096 ||
        Object.entries(kerning).some(([pair, shift]) => [...pair].length !== 2 ||
          !Number.isSafeInteger(shift) || shift < -cell || shift > 256))
      throw new RangeError('Bitmap kerning needs character pairs and bounded pixel adjustments');
    const runs = rows.map(row => {
      let x = 0;
      return row.map((char, i) => {
        const pair = i && row[i - 1] + char;
        if (i) x=I.jump(x,cell,Object.hasOwn(kerning,pair)?kerning[pair]:0);
        return {char, x};
      });
    });
    const rowWidth = row => row.length ? row.at(-1).x + 6*scale : 0;
    const width = Math.max(1,...runs.map(rowWidth)), height = rows.length*step-leading;
    if (width*height > 4e6) throw new RangeError('Bitmap text exceeds its pixel budget');
    const result = R.canvas({width,height}), anchors = {};
    const anchor = align === 'left' ? 0 : align === 'center' ? .5 : 1;
    for (let line = 0; line < runs.length; line++) {
      const run = runs[line], x = I.aligned(width,rowWidth(run),anchor), y = line*step;
      const baseline = y + 7*scale;
      anchors['line:' + line] = [x, baseline];
      run.forEach(({char, x: advance},index) => {
        const gx = x + advance, glyph = font.get(char) ?? font.get('?');
        anchors['glyph:' + line + ':' + index] = [gx, baseline];
        if (!glyph) return;
        for (let v=0; v<8; v++) for (let u=0; u<6; u++) if (glyph[v*6+u])
          for (let dy=0; dy<scale; dy++) for (let dx=0; dx<scale; dx++) {
            const at = I.glyph(gx,y,u,v,dx,dy,scale,width);
            result.data.set(rgba,at);
          }
      });
    }
    return {value:result,metrics:{width,height,lines:rows.length,scale},anchors};
  }

  function shape(draw) {
    const {type, rect, radius = 0, color, stroke, fill = color ?? '#ffffff', width, falloff, fillFalloff, strokeFalloff} = draw;
    if (!tuple(rect, 4) || rect[2] <= 0 || rect[3] <= 0 || !finite(radius) || radius < 0)
      throw new RangeError('Shape needs a positive rectangle and a nonnegative radius');
    const [x,y,w,h] = rect;
    if (type === 'rect' && !radius && stroke === undefined && fill !== false && strokeFalloff === undefined)
      return {type:'rect',rect,color:fill,falloff:fillFalloff === undefined ? falloff : fillFalloff};
    const r = I.radius(w,h,radius);
    let points;
    if (type === 'ellipse') {
      const count=I.sides(w,h);
      points=Array.from({length:count},(_,i)=>xy(I.ellipse(x,y,w,h,i,count)));
    } else if (r) {
      const centers = [[x+w-r,y+r],[x+w-r,y+h-r],[x+r,y+h-r],[x+r,y+r]];
      const segments=I.segments(r);
      points=centers.flatMap(([cx,cy],j)=>Array.from({length:segments+1},(_,i)=>xy(I.corner(cx,cy,r,j,i,segments))));
    } else points = [[x,y],[x+w,y],[x+w,y+h],[x,y+h]];
    return {type:'polygon',points,fill,falloff,fillFalloff,strokeFalloff,
      ...(stroke!==undefined && {stroke}),...(width!==undefined && {width})};
  }

  function drawingPath(draw) {
    const {source, d, points, closed, fill, color, stroke, width, weights, steps, falloff, fillFalloff, strokeFalloff} = draw;
    const vertices = source === undefined ? points : Array.isArray(source) ? source : source?.points;
    const paths = d === undefined ? [pathSource({points:vertices,closed:closed ?? source?.closed})] : contours(d,steps);
    const lines = stroke ?? (fill ? false : color ?? '#ffffff');
    const size = width === undefined ? {} : {width};
    const output = [];
    if (fill) {
      if (!paths.every(p => p.closed)) throw new TypeError('A filled path needs closed contours');
      output.push({type:'polygon',rings:paths.map(p=>p.points),fill,falloff:fillFalloff === undefined ? falloff : fillFalloff,...size});
    }
    if (lines) for (const p of paths) output.push({type:'path',...p,color:lines,falloff:strokeFalloff === undefined ? falloff : strokeFalloff,
      ...size,...(weights !== undefined && {weights})});
    return output;
  }

  function translate(draw, [x, y]) {
    const at = value => {
      if (!point(value)) throw new TypeError('Drawing translation needs screen-space XY coordinates');
      return xy(I.shift(...value,x,y));
    };
    const result = { ...draw };
    if (draw.rect) {
      const [u, v, w, h] = draw.rect;
      result.rect = [u + x, v + y, w, h];
    }
    if (draw.points) result.points = draw.points.map(at);
    if (draw.rings) result.rings = draw.rings.map(ring => ring.map(at));
    if (draw.from) result.from = at(draw.from);
    if (draw.to) result.to = at(draw.to);
    if (draw.origin) result.origin = at(draw.origin);
    for (const key of ['falloff','fillFalloff','strokeFalloff','uFalloff','vFalloff']) {
      const fade = draw[key];
      if (fade && (fade.type === undefined || fade.type === 'linear'))
        result[key] = { ...fade, from: at(fade.from), to: at(fade.to) };
      if (fade?.type === 'radial') result[key] = { ...fade, center: at(fade.center) };
    }
    if (draw.type === 'text') {
      const origin = draw.at ?? [0, 0];
      if (!point(origin) || !origin.every(Number.isSafeInteger)) throw new TypeError('Bitmap text needs an integer XY anchor');
      result.at = at(origin).map(Math.round);
    }
    return result;
  }

  function render({width, height, commands, edges = 'smooth'} = {}) {
    if (!Array.isArray(commands) || commands.length > 8192) throw new RangeError('Expected a bounded drawing command array');
    function compile(draw) {
      if (!draw || draw.space !== undefined && draw.space !== 'screen') throw new TypeError('Expected a screen drawing command');
      if (draw.type === 'ellipse' || draw.type === 'rect') return [shape(draw)];
      if (draw.type === 'path') return drawingPath(draw);
      if (draw.type === 'ribbon') return [ribbon(draw.source ?? {points:draw.points,closed:draw.closed},draw)];
      return [draw];
    }
    const shapes = [];
    let vertices = 0;
    for (const draw of commands) {
      const { translate: offset, ...source } = draw ?? {};
      if (offset !== undefined && !point(offset)) throw new TypeError('Drawing translation needs a finite XY offset');
      for (const shape of compile(offset === undefined ? draw : source)) {
        vertices += shape.points?.length ?? 0;
        if (Array.isArray(shape.rings)) for (const ring of shape.rings) vertices += ring?.length ?? 0;
        if (vertices > 262144 || shapes.length >= 8192) throw new RangeError('Drawing exceeds its geometry budget');
        shapes.push(offset === undefined ? shape : translate(shape, offset));
      }
    }
    // Technical primitives such as ray fans and registration grids need Studio's geometry service.
    if(shapes.some(s=>!['path','rect','polygon','text'].includes(s.type)))
      return original('KIT.procedural.drawing2d.render')({width,height,commands,edges});
    return scan(I,width,height,shapes,edges,solid,draw=>{
      const {at=[0,0],color='#ffffff'}=draw;
      if(!point(at)||!at.every(Number.isSafeInteger))throw new TypeError('Bitmap text needs an integer XY anchor');
      return {at,stamp:{...text(draw.text,draw).value,color:solid(color)}};
    });
  }


  return {text,path,ribbon,render};
}

function layout(I,R){
  function pixelRect({min,max}){
    if(!min.every((n,i)=>n<max[i]))throw new RangeError('Proportions: rectangle needs positive finite UV bounds');
    const a=I.pixels(min[0],max[0]),b=I.pixels(min[1],max[1]);
    return [a.x,b.x,a.y,b.y];
  }
  const finite = Number.isFinite;
  const id = value => typeof value === 'string' && /^[a-z][\w.-]{0,99}$/i.test(value) &&
    !['__proto__','constructor','prototype'].includes(value);
  const tuple = (value,n,valid) => Array.isArray(value) && value.length === n && Array.from(value).every(valid);
  const fraction = value => finite(value) && value >= 0 && value <= 1;
  const lengths = value => finite(value) || typeof value === 'string' && /^[+-]?(?:\d+\.?\d*|\.\d+)%$/.test(value);
  const measure = (value,span) => typeof value === 'string' ? I.measure(Number(value.slice(0,-1)),span) : value;
  const boxValues = value => tuple(value,4,Number.isSafeInteger) && value[2] >= 0 && value[3] >= 0;

  function boxes({width, height, boxes: definitions} = {}) {
    if (![width,height].every(n => Number.isSafeInteger(n) && n > 0 && n <= 8192) ||
        !Array.isArray(definitions) || definitions.length > 1024)
      throw new RangeError('Layout needs a bounded canvas and named boxes');
    const specs = new Map(), resolved = new Map(), visiting = new Set();
    for (const box of definitions) {
      const {id:name, parent} = box ?? {};
      if (!id(name) || specs.has(name) || parent !== undefined && !id(parent))
        throw new TypeError('Layout boxes need unique IDs and valid parent names');
      specs.set(name,box);
    }
    function resolve(name) {
      if (resolved.has(name)) return resolved.get(name);
      if (visiting.has(name)) throw new RangeError('Layout parent cycle at ' + name);
      if (!specs.has(name)) throw new RangeError('Unknown layout parent ' + name);
      visiting.add(name);
      const {parent, size = ['100%','100%'], offset = [0,0], anchor = [0,0], pivot = [0,0], padding = 0} = specs.get(name);
      const insets = Array.isArray(padding) ? padding : [padding,padding,padding,padding];
      if (!tuple(size,2,lengths) || !tuple(offset,2,lengths) || !tuple(anchor,2,fraction) ||
          !tuple(pivot,2,fraction) || !tuple(insets,4,lengths))
        throw new TypeError('Invalid relative dimensions, alignment or padding for layout box ' + name);
      const [px,py,pw,ph] = parent === undefined ? [0,0,width,height] : resolve(parent).inner;
      const w = measure(size[0],pw), h = measure(size[1],ph);
      const x = I.start(px,pw,anchor[0],measure(offset[0],pw),w,pivot[0]);
      const y = I.start(py,ph,anchor[1],measure(offset[1],ph),h,pivot[1]);
      const [l,t,r,b] = insets.map((value,i)=>measure(value,i%2 ? h : w));
      if (![x,y,x+w,y+h,l,t,r,b].every(n => finite(n) && Math.abs(n) <= 1e9) ||
          w <= 0 || h <= 0 || Math.min(l,t,r,b) < 0 || l+r >= w || t+b >= h)
        throw new RangeError('Layout size or padding is out of range for box ' + name);
      const inner = [x+l,y+t,w-l-r,h-t-b], result = {id:name, ...(parent!==undefined && {parent}),
        rect:pixelRect({min:[x,y],max:[x+w,y+h]}),
        content:pixelRect({min:[x+l,y+t],max:[x+w-r,y+h-b]})};
      const entry = {inner,result};
      visiting.delete(name);
      resolved.set(name,entry);
      return entry;
    }
    return Object.fromEntries([...specs.keys()].map(name=>[name,resolve(name).result]));
  }

  function place(source, box, {fit = 'contain', align = [.5,.5], filter = 'nearest', area = 'content', clip = true} = {}) {
    if (!['contain','cover','stretch','none'].includes(fit) || !tuple(align,2,fraction) ||
        !['content','rect'].includes(area) || !['nearest','bilinear'].includes(filter) || typeof clip !== 'boolean')
      throw new TypeError('Invalid layout fit, filter or alignment');
    const region = Array.isArray(box) ? box : box?.[area];
    if (!boxValues(region) || !region[2] || !region[3] || !validRaster(source))
      throw new TypeError('Layout placement needs a nonempty box and valid raster');
    const [x,y,w,h] = region, {width:sw,height:sh} = source;
    let width = w, height = h;
    if (fit !== 'stretch') {
      const ratio=fit==='none'?1:I.ratio(w,h,sw,sh,fit==='contain');
      width=I.scaled(sw,ratio);height=I.scaled(sh,ratio);
    }
    const left=I.align(w,width,align[0]),top=I.align(h,height,align[1]);
    let value = width===sw && height===sh ? source : R.resize(source,{width,height,filter});
    if (clip && (width > w || height > h)) {
      const a=I.clip(x,w,left,width),b=I.clip(y,h,top,height);
      value=R.crop(value,{x:Math.max(0,-left),y:Math.max(0,-top),width:a.y,height:b.y});
      return {source:value,x:a.x,y:b.x};
    }
    return {source:value,x:x+left,y:y+top};
  }

  return {boxes,place};
}

function regions(I,R){
  const four=[[1,0],[-1,0],[0,1],[0,-1]],eight=[...four,[1,1],[-1,1],[1,-1],[-1,-1]];
  function visit(seed,marks,id,matches,{width,height,steps,queue}){
    const sx=seed%width,sy=Math.floor(seed/width);
    let left=sx,right=sx,top=sy,bottom=sy,area=1;
    marks[seed]=id;queue[0]=seed;
    for(let i=0;i<area;i++){
      const p=queue[i],x=p%width,y=Math.floor(p/width);
      left=Math.min(left,x);right=Math.max(right,x);
      top=Math.min(top,y);bottom=Math.max(bottom,y);
      for(const [dx,dy] of steps){
        const key=I.neighbor(x,y,dx,dy,width,height);
        if(key>=0&&!marks[key]&&matches(key)){
          marks[key]=id;
          queue[area++]=key;
        }
      }
    }
    return {id,area,seed:[sx,sy],rect:{x:left,y:top,width:right-left+1,height:bottom-top+1}};
  }

  function labelComponents(width,height,steps,selected,{minArea}){
    const count = width * height, blocked = 0xffffffff;
    const labels = new Uint32Array(count), queue = new Uint32Array(count), regions = [];
    const work = { width, height, steps, queue };
    function active(p) {
      if (selected(p)) return true;
      labels[p] = blocked;
      return false;
    }
    for (let p = 0; p < count; p++) {
      if (labels[p] || !active(p)) continue;
      const region = visit(p, labels, regions.length + 1, active, work);
      if (region.area < minArea) for (let q = 0; q < region.area; q++) labels[queue[q]] = blocked;
      else {
        if (regions.length >= 32768) throw new RangeError('Raster exceeds its connected-component budget');
        regions.push(region);
      }
    }
    for (let p = 0; p < count; p++) if (labels[p] === blocked) labels[p] = 0;
    return { regions, labels };
  }

  const maxPixels = 8e6;
  const valid = validRaster;
  const raster = (width,height,data) => ({width,height,channels:1,data});

  function prepare(source, connectivity) {
    if (!valid(source) || source.width*source.height > maxPixels)
      throw new RangeError('Region analysis needs a bounded raster');
    if (connectivity !== 4 && connectivity !== 8) throw new RangeError('Raster connectivity must be 4 or 8');
    return {width:source.width,height:source.height,steps:connectivity===4 ? four : eight};
  }

  function floodFill(source, {seed, color = '#ffffff', connectivity = 4, tolerance = 0} = {}) {
    const context=prepare(source,connectivity), {width,height}=context;
    if (!Array.isArray(seed) || seed.length!==2 || !Array.from(seed).every(Number.isSafeInteger) ||
        seed[0]<0 || seed[0]>=width || seed[1]<0 || seed[1]>=height ||
        !Number.isFinite(tolerance) || tolerance<0 || tolerance>255)
      throw new RangeError('Flood fill needs an in-bounds seed and tolerance from 0 to 255');
    const rgba=solidColor(color);
    const value=R.rgba(source), {data}=value, marks=new Uint8Array(width*height);
    const start=seed[1]*width+seed[0], target=data.slice(start*4,start*4+4);
    const queue=new Uint32Array(width*height);
    const stats=visit(start,marks,255,p=>target.every((n,i)=>I.match(n,data[p*4+i],tolerance)),{...context,queue});
    for (let i=0; i<stats.area; i++) data.set(rgba,queue[i]*4);
    return {value,mask:raster(width,height,marks),stats:{area:stats.area,seed:stats.seed,rect:stats.rect}};
  }

  function components(source, {connectivity = 4, channel, threshold = 1, minArea = 1, invert = false} = {}) {
    const {width,height,steps}=prepare(source,connectivity);
    if (!Number.isFinite(threshold) || !Number.isSafeInteger(minArea) || minArea<1 || typeof invert!=='boolean')
      throw new RangeError('Invalid component threshold, minimum area or invert flag');
    const channels=source.channels ?? source.data.length/(width*height);
    const samples=R.channel(source,{channel:channel ?? (channels===2 || channels===4 ? 'alpha' : 'luma')}).data;
    const { regions, labels } = labelComponents(width,height,steps,p=>I.selected(samples[p],threshold,invert),{minArea});
    return {value:regions,labels:raster(width,height,labels)};
  }

  function extract(source, labels, component) {
    const {id,rect}=component ?? {};
    if (!valid(source) || !valid(labels) || source.width!==labels.width || source.height!==labels.height ||
        labels.data.length!==source.width*source.height || !Number.isSafeInteger(id) || id<1 || !rect)
      throw new TypeError('Component extraction needs aligned raster labels and a component record');
    const value=R.rgba(R.crop(source,rect)), {data,width,height}=value;
    let count=0;
    for (let y=0; y<height; y++) for (let x=0; x<width; x++) {
      if (labels.data[I.index(rect.x,rect.y,x,y,labels.width)]===id) count++;
      else data.fill(0,(y*width+x)*4,(y*width+x+1)*4);
    }
    if (!count) throw new RangeError('Component label is absent from its rectangle');
    return value;
  }

  return {floodFill,components,extract};
}

function tracking(I,original){
  const number = (n, low, high) => Number.isFinite(n) && n >= low && n <= high;
  const pair = (value, low, high) => Array.isArray(value) && value.length === 2 &&
    Array.from(value).every(n => number(n, low, high));
  const point = value => pair(value, -1e9, 1e9);
  const id = value => typeof value === 'string' ? value.length > 0 && value.length <= 128 :
    Number.isSafeInteger(value) && value > 0;

  function prepareBindings(input) {
    if (!Array.isArray(input) || input.length > 128) throw new RangeError('Expected up to 128 drawing anchors');
    const seen = new Set();
    let total = 0;
    return original('KIT.procedural.data.freeze')(original('KIT.procedural.data.clone')(input)).map(binding => {
      const { id: name, track, offset = [0, 0], boundsAnchor, silhouetteDirection, smoothing = 0, lag = 0, hold = 0, minConfidence = 0,
        commands = [], masks = [] } = binding ?? {};
      if (!id(name) || !id(track) || seen.has(name) || !point(offset) ||
          boundsAnchor !== undefined && !pair(boundsAnchor, 0, 1) ||
          silhouetteDirection !== undefined && (boundsAnchor !== undefined || !point(silhouetteDirection) ||
            Math.hypot(...silhouetteDirection) < 1e-9) ||
          ![smoothing, lag, hold].every(n => number(n, 0, 60)) || !number(minConfidence, 0, 1))
        throw new RangeError('Invalid drawing anchor ID, position, or timing settings');
      for (const list of [commands, masks]) {
        if (!Array.isArray(list) || !list.every(draw => record(draw) &&
            (draw.translate === undefined || point(draw.translate))))
          throw new TypeError('Anchor drawings and masks need screen drawing commands');
        total += list.length;
      }
      if (total > 8192) throw new RangeError('Tracked anchors exceed the drawing command budget');
      seen.add(name);
      const direction = silhouetteDirection?.map(n => n / Math.hypot(...silhouetteDirection));
      return { name, track, offset, boundsAnchor, direction, smoothing, lag, hold, minConfidence, commands, masks };
    });
  }

  function prepareObservations(observations) {
    let previous = -Infinity, count = 0, vertices = 0;
    return Array.from(observations, entry => {
      const { time, regions } = entry ?? {};
      if (!number(time, -1e9, 1e9) || time - previous < 1e-6 || !Array.isArray(regions) || regions.length > 128)
        throw new RangeError('Anchor observations need increasing times and bounded feature records');
      const features = new Map();
      for (const region of regions) {
        const { id: key, center, confidence = 1, bounds, contours } = region ?? {};
        if (!id(key) || features.has(key) || !point(center) || !number(confidence, 0, 1) ||
            bounds !== undefined && (!point([bounds?.x, bounds?.y]) ||
              !number(bounds.width, 0, 1e9) || !number(bounds.height, 0, 1e9)))
          throw new RangeError('Invalid or duplicate anchor feature');
        if (contours !== undefined) {
          if (!Array.isArray(contours) || contours.length > 65536) throw new RangeError('Invalid anchor feature contours');
          for (const ring of contours) {
            const { points, closed } = ring ?? {};
            if (!Array.isArray(points) || points.length < 3 || closed !== true || !Array.from(points).every(point))
              throw new RangeError('Anchor feature contours need closed XY rings');
            vertices += points.length;
            if (vertices > 262144) throw new RangeError('Anchor observations exceed the contour vertex budget');
          }
        }
        features.set(key, { center, bounds, confidence, contours });
      }
      count += regions.length;
      if (count > 262144) throw new RangeError('Anchor observations exceed the feature record budget');
      previous = time;
      return { features, time };
    });
  }

  function silhouette({ center: [x, y], contours }, [u, v]) {
    let distance = -Infinity;
    for (const { points } of contours ?? []) for (let i = 0; i < points.length; i++) {
      distance=Math.max(distance,I.ray(x,y,u,v,...points[i],...points[(i+1)%points.length]));
    }
    return distance >= 0 ? [I.move(x,u,distance),I.move(y,v,distance)] : null;
  }

  function measured(feature, anchor) {
    if (!feature || feature.confidence < anchor.minConfidence) return null;
    if (anchor.direction) return silhouette(feature, anchor.direction);
    if (!anchor.boundsAnchor) return feature.center;
    if (!feature.bounds) return null;
    const { x, y, width, height } = feature.bounds;
    return [I.move(x,width,anchor.boundsAnchor[0]),I.move(y,height,anchor.boundsAnchor[1])];
  }

  function trace(observations, anchor) {
    let latest = null;
    return observations.map(({ time, features }) => {
      const feature = features.get(anchor.track), position = measured(feature, anchor);
      if (!position) {
        if (latest && latest.lostAt === null) latest = { ...latest, lostAt: time };
        return latest;
      }
      const mayBlend = latest && (latest.lostAt === null || time + 1e-9 < latest.lostAt + anchor.hold);
      const blend = mayBlend && anchor.smoothing ? I.smooth(time,latest.observedAt,anchor.smoothing) : 1;
      latest = { point: position.map((n, i) => blend === 1 ? n : I.move(latest.point[i],n-latest.point[i],blend)),
        observedAt: time, confidence: feature.confidence, lostAt: null };
      return latest;
    });
  }

  function trackedAnchors(observations, bindings) {
    if (!Array.isArray(observations) || observations.length > 8192)
      throw new RangeError('Expected up to 8192 anchor observations');
    const anchors = prepareBindings(bindings);
    if (anchors.length * observations.length > 262144) throw new RangeError('Anchor clip exceeds its sample budget');
    const clip = prepareObservations(observations), tracks = anchors.map(anchor => trace(clip, anchor));
    function index(time) {
      let lo = 0, hi = clip.length;
      while (lo < hi) {
        const middle = (lo + hi) >>> 1;
        if (clip[middle].time <= time + 1e-9) lo = middle + 1;
        else hi = middle;
      }
      return lo - 1;
    }
    function sample(time) {
      if (!number(time, -1e9, 1e9)) throw new RangeError('Anchor sample needs a finite time');
      const value = [], masks = [];
      const states = anchors.map((anchor, i) => {
        const at = time - anchor.lag, slot = index(at), current = tracks[i][slot];
        const base = { id: anchor.name, track: anchor.track, observedAt: current?.observedAt ?? null,
          confidence: current?.confidence ?? null };
        if (!current || current.lostAt !== null && at + 1e-9 >= current.lostAt + anchor.hold)
          return { ...base, status: 'hidden', position: null };
        const next = tracks[i][slot + 1], held = current.lostAt !== null;
        const weight = !held && next?.lostAt === null ?
          I.weight(at,clip[slot].time,clip[slot+1].time) : 0;
        const position = current.point.map((n, axis) => I.interpolate(n,anchor.offset[axis],weight?next.point[axis]:n,weight));
        const attach = ({ translate: offset = [0, 0], ...draw }) =>
          ({ ...draw, translate: [position[0] + offset[0], position[1] + offset[1]] });
        value.push(...anchor.commands.map(attach));
        masks.push(...anchor.masks.map(attach));
        return { ...base, status: held ? 'held' : 'tracked', position };
      });
      return { value, masks, anchors: states };
    }
    return Object.freeze({ sample });
  }

  return trackedAnchors;
}
function instantiate(D){
        let clip, observed, bound;
        const run = ({ observations, bindings, options }, { time }) => {
          if (observations !== observed || bindings !== bound) {
            clip = D.trackedAnchors(observations, bindings);
            [observed, bound] = [observations, bindings];
          }
          return clip.sample(options.time ?? time);
        };
        run.clear = () => { clip = observed = bound = undefined; };
        return run;
}

export function installDraw({ink,original,provide},R){
  const I=ink('portfield_draw');
  const D={...geometry(I,R,original),...layout(I,R),...regions(I,R),trackedAnchors:tracking(I,original)};
  const prefix='KIT.procedural.drawing2d.';
  const operations={
    path:({d,options})=>({value:D.path(d,options)}),
    ribbon:({source,options})=>({value:D.ribbon(source,options)}),
    text:({text,options})=>D.text(text,options),
    render:p=>({value:D.render(p)}),
    boxes:p=>({value:D.boxes(p)}),
    place:({source,box,options})=>({value:D.place(source,box,options)}),
    floodFill:({source,options})=>D.floodFill(source,options),
    components:({source,options})=>D.components(source,options),
    extract:({source,labels,component})=>({value:D.extract(source,labels,component)}),
    trackedAnchors:()=>instantiate(D)
  };
  for(const [key,fn] of Object.entries(D)){
    const partial=['text','render','trackedAnchors'].includes(key);
    provide(prefix+key,fn,{partial});
    const group=['place','boxes'].includes(key)?'layout':['extract','floodFill','components'].includes(key)?'raster':'draw';
    const name=key==='extract'?'extractComponent':key;
    const method=key==='trackedAnchors'?'instantiate':'run';
    provide(prefix+'operations.'+group+'%2E'+name+'.'+method,operations[key],{partial});
  }
}
