import {axes,point as xyzPoint,xyz} from './geometry-values.mjs';
import {numberValue as num} from './numeric-values.mjs';
import {matchRows,prepare as selectorFor} from './portlens-selectors.mjs';

const toRect=([x,y,w,h])=>({x,y,w,h});
const list=({x,y,w,h})=>[x,y,w,h];
const vector=p=>xyz(p).map(num);
const indices=length=>Array.from({length},(_,i)=>i);
export function inspection(I,C,T,load){
  const bindings = new WeakMap(),
    fonts = new WeakMap();
  function anchor(spec, { world, time, sceneTime }) {
    const poseTime = sceneTime ?? world.timeDomains?.read('animation').sampleTime ?? time;
    if(spec.node!==undefined){
      const graph=world.sceneGraph;
      if(!graph?.has(spec.node)||spec.socket&&!graph.node(spec.node).sockets.includes(spec.socket))return null;
      const ref={node:spec.node,...(spec.socket&&{socket:spec.socket})},frame=graph.frame(ref);
      if(!frame.visible)return null;
      const p=spec.point??[0,0,0];if(!Array.isArray(p)||p.length!==3||!p.every(Number.isFinite))throw new TypeError('Invalid hierarchy inspection point');
      if(spec.halfSize&&(!Array.isArray(spec.halfSize)||spec.halfSize.length!==3||!spec.halfSize.every(v=>Number.isFinite(v)&&v>=0)))throw new TypeError('Invalid hierarchy inspection bounds');
      return {at:graph.toWorld(ref,p),...(spec.halfSize&&{halfSize:vector(I.halfSize(axes(frame.matrix),xyzPoint(spec.halfSize)))})};
    }
    if (Number.isSafeInteger(spec.splat)) {
      if (spec.splat < 0 || spec.splat >= world.count) return null;
      return { at: load('KIT.splatFrames.create')(world,poseTime,load('KIT.M'))(spec.splat).position() };
    }
    if (Number.isSafeInteger(spec.part) || Number.isSafeInteger(spec.bone)) {
      const index = spec.part ?? spec.bone,
        p = spec.point ?? [0, 0, 0];
      if (index < 0 || !Array.isArray(p) || p.length !== 3 || !p.every(Number.isFinite))
        throw new TypeError('Invalid inspection rig anchor');
      const matrix = spec.part != null ? world.anim?.rig?.M : world.anim?.bones;
      if (!matrix || index * 12 + 11 >= matrix.length) return null;
      const q = index * 12;
      return { at: vector(I.transform(axes(matrix.subarray(q,q+9)),xyzPoint(p),xyzPoint(matrix.subarray(q+9,q+12)))) };
    }
    if (spec.selector) {
      const selector = selectorFor(spec.selector);
      let binding = bindings.get(spec);
      if (
        !binding ||
        binding.data !== world.data ||
        binding.count !== world.count ||
        binding.metadata !== world.renderMetadata
      ) {
        const metadata = matchRows(T,world,[{select:selector}],true),
          ids = [];
        for (let i = 0; i < world.count; i++) if (metadata(i)) ids.push(i);
        binding = { data: world.data, count: world.count, metadata: world.renderMetadata, ids };
        bindings.set(spec, binding);
      }
      if (!binding.ids.length) return null;
      const sample=load('KIT.splatFrames.create')(world,poseTime,load('KIT.M'));
      const a=I.anchor(binding.ids.map(id=>xyzPoint(sample(id).position())));
      return {at:vector(a.at),halfSize:vector(a.half)};
    }
    throw new TypeError('Inspection anchors support splat, part, bone, or selector');
  }
  const getFont = settings => {
    if (!settings.glyphs || typeof settings.glyphs !== 'object') return font(load('KIT.ascii.atlas')(),settings.glyphs);
    if (!fonts.has(settings.glyphs)) {
      const glyphs = font(load('KIT.ascii.atlas')(),settings.glyphs);
      fonts.set(settings.glyphs, glyphs);
    }
    const glyphs = fonts.get(settings.glyphs);
    for (const target of settings.targets)
      for (const ch of target.ripple?.chars ?? '')
        if (!glyphs.has(ch)) throw new RangeError('Missing inspection ripple glyph: ' + ch);
    return glyphs;
  };
  const value = (v, context) => (typeof v === 'function' ? v(context) : v);
  const point = v =>
    (Array.isArray(v) || ArrayBuffer.isView(v)) && v.length === 3 && Array.from(v).every(Number.isFinite);
  const rect = v => Array.isArray(v) && v.length === 4 && v.every(Number.isFinite) && v[2] > 0 && v[3] > 0;
  const finite = (v, fallback, lo, hi) => {
    v ??= fallback;
    if (!Number.isFinite(v) || v < lo || v > hi) throw new RangeError('Invalid inspection numeric setting');
    return v;
  };
  const cache = new WeakMap();
  const defaultGlyphs = Object.freeze({});
  function prepare(definition) {
    if (definition == null || definition === false) return null;
    if (cache.has(definition)) return cache.get(definition);
    if (!definition || !Array.isArray(definition.targets) || definition.targets.length > 256)
      throw new TypeError('Inspection needs at most 256 named targets');
    const ids = new Set();
    const style = item => {
      const s = { ...definition.style, ...item.style };
      const color = s.color ?? '#79ecdd';
      if (!/^#[0-9a-f]{6}$/i.test(color)) throw new TypeError('Inspection color must be #rrggbb');
      return Object.freeze({
        color,
        rgb: vector(I.color(parseInt(color.slice(1),16))),
        scale: finite(s.scale, 1, 1, 4),
        corner: finite(s.corner, 8, 1, 40),
        width: finite(s.width, 1, 0.5, 8),
        padding: finite(s.padding, 4, 0, 40)
      });
    };
    const targets = definition.targets.map(item => {
      if (!item || typeof item.id !== 'string' || !item.id.trim() || ids.has(item.id))
        throw new TypeError('Inspection target ids must be unique nonempty strings');
      ids.add(item.id);
      if (!(point(item.at) || typeof item.at === 'function' || (item.at && typeof item.at === 'object')))
        throw new TypeError('Inspection target needs a world anchor');
      if (item.halfSize && (!point(item.halfSize) || item.halfSize.some(v => v < 0)))
        throw new RangeError('Inspection halfSize needs three nonnegative values');
      if (
        item.probes != null &&
        typeof item.probes !== 'function' &&
        (!Array.isArray(item.probes) || !item.probes.length || item.probes.length > 5 || !item.probes.every(point))
      )
        throw new TypeError('Inspection probes need 1–5 world points');
      if (item.normal && !point(item.normal)) throw new TypeError('Invalid inspection facing normal');
      if (item.occlusion != null && !['depth', 'none'].includes(item.occlusion))
        throw new TypeError('Invalid inspection occlusion');
      const magnify = item.magnify === true ? {} : item.magnify;
      if (magnify && (typeof magnify !== 'object' || (magnify.rect && !rect(magnify.rect)) ||
          magnify.enabled !== undefined && typeof magnify.enabled !== 'boolean'))
        throw new TypeError('Invalid inspection magnifier');
      const ripple =
        item.ripple === false
          ? null
          : { period: 3.5, speed: 65, radius: 85, width: 15, cell: 8, chars: '0123456789:+*', ...item.ripple };
      if (ripple) {
        for (const key of ['period', 'speed', 'radius', 'width', 'cell']) finite(ripple[key], null, 0.01, 4096);
        if (typeof ripple.chars !== 'string' || !ripple.chars.length || [...ripple.chars].length > 64)
          throw new TypeError('Inspection ripple needs 1–64 glyphs');
      }
      return Object.freeze({
        ...item,
        style: style(item),
        ripple: ripple && Object.freeze(ripple),
        magnify: magnify && Object.freeze({ ...magnify, zoom: finite(magnify.zoom, 2.5, 1, 32) }),
        depthBias: finite(item.depthBias, 0.08, 0, 100),
        priority: finite(item.priority, 0, -1e6, 1e6)
      });
    });
    const settings = Object.freeze({
      targets: Object.freeze(targets),
      maxTargets: finite(definition.maxTargets, 12, 1, 32),
      glyphs: definition.glyphs ?? defaultGlyphs,
      maxMagnifiers: finite(definition.maxMagnifiers, 1, 0, 4)
    });
    if (targets.some(t => !Number.isInteger(t.style.scale)))
      throw new RangeError('Inspection font scale must be an integer');
    if (!Number.isInteger(settings.maxTargets) || !Number.isInteger(settings.maxMagnifiers))
      throw new RangeError('Inspection budgets must be integers');
    cache.set(definition, settings);
    return settings;
  }
  function projector(camera) {
    const { view: v, tangent, aspect, ortho, clipNear = 0.4, clipFar = 400, depthRange } = camera;
    if (
      !v ||
      !Number.isFinite(tangent) ||
      tangent <= 0 ||
      !Number.isFinite(aspect) ||
      aspect <= 0 ||
      !depthRange ||
      !(depthRange[1] > depthRange[0])
    )
      throw new TypeError('Inspection projector needs a renderer camera');
    return p => {
      if (!point(p)) throw new TypeError('Inspection anchor must resolve to a finite world point');
      const result=I.project({matrix:axes([v[0],v[4],v[8],v[1],v[5],v[9],v[2],v[6],v[10]].map(Number)),
        offset:{x:+v[12],y:+v[13],z:+v[14]},tangent,aspect,ortho:!!ortho,near:+clipNear,far:+clipFar,
        start:+depthRange[0],end:+depthRange[1]},xyzPoint(p));
      return result.length?result.map(num):null;
    };
  }
  function plan(settings, context) {
    if (!settings) return { targets: [], diagnostics: [] };
    const { world, time = 0, width, height, camera, focus, resolve } = context;
    if (![width, height].every(v => Number.isSafeInteger(v) && v > 0))
      throw new RangeError('Inspection needs a positive frame size');
    const project = context.project ?? projector(camera),
      targets = [],
      diagnostics = [];
    const ctx = { ...context, time, project };
    const ordered = [...settings.targets].sort(
      (a, b) => Number(b.id === focus) - Number(a.id === focus) || b.priority - a.priority
    );
    let magnifiers = 0;
    for (const target of ordered) {
      const reject = reason => diagnostics.push({ id: target.id, reason });
      const active = value(target.active ?? true, ctx);
      if (typeof active !== 'boolean') throw new TypeError('Inspection active must resolve to a boolean');
      if (!active) {
        reject('inactive');
        continue;
      }
      const coverage = finite(value(target.coverage, ctx), 1, 0, 1);
      if (!coverage) {
        reject('hidden');
        continue;
      }
      const at = value(target.at, ctx),
        resolved = point(at) ? { at } : resolve?.(at, ctx);
      if (!resolved) {
        reject('unresolved');
        continue;
      }
      const p = project(resolved.at);
      if (!p) {
        reject('clipped');
        continue;
      }
      const half = target.halfSize ?? resolved.halfSize ?? [0.12, 0.12, 0.12];
      const normal = target.normal ?? resolved.normal;
      if (normal && camera) {
        const eye=camera.ortho?[camera.view[2],camera.view[6],camera.view[10]]:camera.eye;
        if(I.back(xyzPoint(normal),xyzPoint(eye),xyzPoint(resolved.at),!!camera.ortho)){
          reject('back-facing');
          continue;
        }
      }
      const corners = [];
      for(const corner of I.corners(xyzPoint(resolved.at),xyzPoint(half))){
        const v=vector(corner);
        const q=project(ArrayBuffer.isView(resolved.at)?resolved.at.constructor.from(v):v);
        if (q) corners.push(q);
      }
      if (corners.length !== 8) {
        reject('clipped');
        continue;
      }
      const bounds=I.bounds(corners.map(xyzPoint),xyzPoint(p));
      if(bounds.off){
        reject('offscreen');
        continue;
      }
      if (targets.length >= settings.maxTargets) {
        reject('budget');
        continue;
      }
      const st=target.style,range=camera?.depthRange;
      const b=I.box(bounds,width,height,st.padding),box=list(b);
      const anchor=I.screen(xyzPoint(p),width,height);
      const bias=range?num(I.bias(target.depthBias,range[0],range[1])):target.depthBias;
      let probes=I.probes(bounds,xyzPoint(p),bias);
      if (target.probes) {
        const supplied = value(target.probes, ctx);
        if (!Array.isArray(supplied) || !supplied.length || supplied.length > 5 || !supplied.every(point))
          throw new TypeError('Inspection probes need 1–5 world points');
        probes = supplied
          .map(project)
          .filter(q => q && I.within(q[0],q[1]))
          .map(q => [q[0], q[1], q[2], bias]);
        if (!probes.length) {
          reject('clipped');
          continue;
        }
      }
      const text = [value(target.label ?? target.id, ctx), value(target.detail ?? '', ctx)].map(v =>
        [...String(v ?? '')].slice(0, 80).join('')
      );
      const label=list(I.label(b,width,height,st.scale,...text.map(v=>[...v].length)));
      const item = {
        id: target.id,
        target,
        at: resolved.at,
        anchor,
        rect: box,
        probes,
        coverage,
        style: st,
        text,
        label,
        ripple: target.ripple,
        phase: time,
        occlusion: target.occlusion !== 'none'
      };
      if (target.magnify && target.magnify.enabled !== false && magnifiers < settings.maxMagnifiers) {
        const m = target.magnify,
          r = m.rect ?? [0.72, 0.08, 0.24, 0.24];
        const lens=I.lens(toRect(r),width,height,...anchor,m.zoom);
        if(lens.invalid)throw new RangeError('Inspection magnifier must fit the frame');
        item.lens={rect:list(lens.pane),crop:list(lens.crop)};
        magnifiers++;
      }
      targets.push(item);
      diagnostics.push({ id: target.id, reason: 'candidate' });
    }
    return { width, height, time, targets, diagnostics };
  }

  function visibility(item,depthAt){
    if(!item.occlusion||!depthAt)return item.coverage;
    const probes=item.probes.map(([u,v,z,bias])=>({sample:+depthAt(u,v),bias,z}));
    return num(I.visibility(probes,item.coverage));
  }
  function font(atlas, custom = {}) {
    const glyphs = new Map();
    const rowsFromAtlas=C.glyphs(Array.from(atlas.font.data),atlas.font.w,atlas.per,indices(atlas.chars.length));
    atlas.chars.forEach((ch,i)=>{if(!glyphs.has(ch))glyphs.set(ch,Uint8Array.from(rowsFromAtlas[i]));});
    for (const [ch, rows] of Object.entries(custom)) {
      if (
        [...ch].length !== 1 ||
        !Array.isArray(rows) ||
        rows.length > 8 ||
        rows.some(row => typeof row !== 'string' || row.length > 6)
      )
        throw new TypeError('Custom inspection glyphs need up to eight rows of six pixels');
      glyphs.set(ch,Uint8Array.from(C.custom(Array.from(rows,row=>[...(row??'')]))));
    }
    return glyphs;
  }
  function labels(item,glyphs){
    const {w,h}=C.size(item.label[2],item.label[3]);
    const lines=item.text.filter(Boolean).map(line=>[...line].map(ch=>Array.from(glyphs.get(ch)??glyphs.get('?')??[])));
    const data=C.labels(lines,indices(w),indices(h),item.style.scale,xyzPoint(item.style.rgb));
    return {w,h,data:Uint8Array.from(data)};
  }
  function compose(frame,plan,settings,depthAt){
    const glyphs=getFont(settings),{w,h}=frame,xAxis=indices(w);
    const rgb=frame.rgb.slice(),alpha=frame.alpha?.slice(),states=[];
    const empty={rgb:{x:0,y:0,z:0},a:-1};
    const read=(data,opacity,i)=>({rgb:xyzPoint(data.subarray(3*i,3*i+3)),a:opacity?.[i]??255});
    for(const target of plan.targets){
      const amount=visibility(target,depthAt);
      states.push({id:target.id,visibility:amount});
      if(amount<=0)continue;
      const label=Array.from(labels(target,glyphs).data);
      const {lens,ripple:rip,anchor:[ax,ay],style}=target;
      const item={box:toRect(target.rect),label:toRect(target.label),pane:toRect(lens?.rect??[0,0,0,0]),
        lens:!!lens,ax,ay,width:style.width,corner:style.corner,rgb:xyzPoint(style.rgb)};
      const ripple=rip?{radius:rip.radius,cell:rip.cell,width:rip.width,time:plan.time,
        ring:C.ring(plan.time,rip.period,rip.speed,rip.radius),chars:[...rip.chars].map(ch=>Array.from(glyphs.get(ch)??[]))}:
        {radius:0,cell:1,width:1,chars:[],time:0,ring:0};
      for(let y=0;y<h;y++){
        const ids=lens&&C.sample(xAxis,y,item.pane,toRect(lens.crop),w,h);
        const row=xAxis.map(x=>({base:read(rgb,alpha,y*w+x),
          source:ids&&ids[x]>=0?read(frame.rgb,frame.alpha,ids[x]):empty}));
        const pixels=C.compose(row,y,item,ripple,label,amount);
        pixels.forEach((pixel,x)=>{
          rgb.set(xyz(pixel.rgb),3*(y*w+x));
          if(alpha)alpha[y*w+x]=pixel.a;
        });
      }
    }
    return {...frame,rgb,...(alpha&&{alpha}),inspection:{targets:states,diagnostics:plan.diagnostics}};
  }
  return {anchor,prepare,projector,visibility,labels,compose,font:getFont,
    plan:(settings,context)=>plan(settings,{resolve:anchor,...context})};
}
