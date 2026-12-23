import {axes,point,xyz} from './geometry-values.mjs';

export function installGeometry({ink,provide,load}){
  const I=ink('porttype_geometry');
  const T=Object.fromEntries(['outline','pose','strokes','raster'].map(name=>
    [name,(...args)=>load('Typography.'+name)(...args)]));
  const pose=f=>({axes:axes(f.matrix),offset:point(f.position)});
  const points=loops=>loops.map(line=>line.map(([x,y])=>({x,y})));
  function validateFrames(frames, count) {
    const v = (a, n) => a && a.length === n && Array.from(a).every(Number.isFinite);
    if (
      !Array.isArray(frames) ||
      frames.length !== count ||
      frames.some(
        (f, i) =>
          !f ||
          f.index !== i ||
          typeof f.char !== 'string' ||
          [...f.char].length !== 1 ||
          !v(f.position, 3) ||
          !v(f.matrix, 9) ||
          !Number.isFinite(f.progress) ||
          f.progress < 0 ||
          f.progress > 1 ||
          !Number.isFinite(f.opacity) ||
          f.opacity < 0 ||
          f.opacity > 1 ||
          !Number.isFinite(f.scale) ||
          f.scale <= 0
      )
    )
      throw new RangeError('Text animation must return one finite, ordered pose per glyph');
  }
  let serial = 0;
  function extrude(
    B,
    S,
    run,
    {
      id = 'type-' + serial++,
      depth = I.depth(run.size),
      res = I.resolution(run.size),
      material,
      position = [0, 0, 0],
      rig,
      tolerance
    } = {}
  ) {
    if (
      !rig ||
      !Array.isArray(position) ||
      position.length !== 3 ||
      !position.every(Number.isFinite) ||
      !(depth > 0) ||
      !Number.isFinite(depth) ||
      !(res > 0) ||
      !Number.isFinite(res) ||
      material === undefined
    )
      throw new RangeError('Text extrusion needs a native rig, material, positive depth/resolution and a position');
    const parts = run.glyphs.map(g => {
      const tag = id + '/' + g.index,
        part = rig.part(tag),
        origin = xyz(I.origin(g.x,g.y,point(position))),
        loops = I.scale(points(T.outline(run.font,g.char,{tolerance})),g.scale).map(line=>line.map(p=>[p.x,p.y]));
      if (loops.length)
        S.extrude(loops, origin, depth, typeof material === 'function' ? material(g) : material, { res, tag });
      return { tag, part, origin, loops, glyph: g };
    });
    let bound = null,
      bakedIds;
    const text = {
      layout: run,
      parts,
      get ids() {
        if (!rig.list) throw new Error('Bake the text and bind its rig before reading splat IDs');
        return (bakedIds ??= Object.freeze(parts.flatMap(p => Array.from(rig.list[p.part] ?? []))));
      },
      bind(stage, { sample = t => T.pose(run, t, { position }) } = {}) {
        if (bound || rig.st !== stage) throw new Error('Text must bind once to its baked rig stage');
        const ids = text.ids,
          coverage = new Float32Array(stage.N),
          samples = parts.map(p => Array.from(rig.list[p.part] ?? []));
        const owner = new Map();
        // Precompute contour-distance coordinates. Runtime write-on never rebakes glyph geometry.
        for (const p of parts) {
          const ids=samples[p.glyph.index];
          const input=ids.map(i=>({x:stage.base[i*16],y:stage.base[i*16+1]}));
          const values=I.coverage(points(p.loops),point(p.origin),input);
          ids.forEach((i,j)=>{owner.set(i,p.glyph.index);coverage[i]=values[j];});
        }
        let frames = T.pose(run, 0, { position });
        bound = {
          update(dt, time) {
            const previous = frames;
            frames = sample(time);
            validateFrames(frames, parts.length);
            for (const p of parts) {
              const f = frames[p.glyph.index];
              if (f.char !== p.glyph.char)
                throw new Error('Use sprite text for scrambling; baked SDF glyph topology is fixed');
              rig.set(p.part, f.matrix, p.origin, f.position);
              if (f.progress !== previous[p.glyph.index].progress || f.opacity !== previous[p.glyph.index].opacity)
                stage.repaintAll(samples[p.glyph.index]);
            }
            rig.apply();
          },
          paint(i, rgba) {
            const glyph = owner.get(i);
            if (glyph === undefined) return;
            const f=frames[glyph];
            rgba[3]=I.alpha(rgba[3],f.progress,coverage[i],f.opacity);
          },
          inspect: () => frames,
          materialise(options = {}) {
            return load('KIT.materialisation.bind')(stage, { ...options, id: options.id ?? id + '/matter', ids });
          }
        };
        return bound;
      }
    };
    return text;
  }
  function sprites(
    builder,
    run,
    { pixelsPerEm = 32, color = 0xffffff, position = [0, 0, 0], scrambleChars = '', padding = 1 } = {}
  ) {
    const cache = new Map(),
      first = builder.finish().vertices.length / 5,
      chars = new Set([...run.text.replace(/[\r\n\t]/g, ' '), ...scrambleChars]);
    for (const ch of chars) {
      const image = T.raster(run.font, ch, { pixelsPerEm, padding, color });
      const region = builder.reserve(image.width, image.height, (x, y) =>
        image.rgba[(y * image.width + x) * 4 + 3] ? color : null
      );
      cache.set(ch, { image, region });
    }
    const initial = T.pose(run, 0, { position }),
      slots = [];
    for (const g of run.glyphs) {
      const entry = cache.get(g.char === '\t' ? ' ' : g.char);
      slots.push(entry);
      const face=I.face(I.bounds(entry.image.bounds,g.scale),pose(initial[g.index]));
      builder.faceRegion(xyz(face.x),xyz(face.y),xyz(face.z),entry.region);
    }
    let bound = false;
    return {
      layout: run,
      first,
      count: run.glyphs.length * 6,
      bind(atlas, { sample = t => T.pose(run, t, { position }) } = {}) {
        if (bound || !atlas?.vertices || atlas.vertices.length < (first + slots.length * 6) * 5)
          throw new Error('Bind sprite text once after finishing its atlas');
        bound = true;
        return {
          update(dt, time) {
            const frames = sample(time);
            validateFrames(frames, slots.length);
            let changed = false;
            for (const f of frames)
              if (!cache.has(f.char === '\t' ? ' ' : f.char))
                throw new Error('Reserve every scramble character in sprites({scrambleChars})');
            for (const f of frames) {
              const entry = cache.get(f.char === '\t' ? ' ' : f.char);
              if (!entry) throw new Error('Reserve every scramble character in sprites({scrambleChars})');
              const at=(first+f.index*6)*5;
              const {x,y,width,height}=entry.region;
              const updates=I.patch(I.bounds(entry.image.bounds,f.scale),pose(f),{x,y,width,height},
                f.opacity,f.progress,Array.from(atlas.vertices.subarray(at,at+30)));
              for(const edit of updates){
                atlas.vertices[at+edit.index]=edit.value;
                changed=true;
              }
            }
            if (changed && slots.length) load('SpriteSurface.markGeometryDirty')(atlas, { first, count: slots.length * 6 });
          }
        };
      }
    };
  }
  function outlineStrokes(run, time, options = {}) {
    return T.pose(run, time, options).map(f => ({
      glyph: f,
      strokes:I.worldLines(points(T.strokes(T.outline(run.font,f.char),f.opacity>0?f.progress:0)),pose(f),f.scale)
        .map(line=>line.map(xyz))
    }));
  }
  for(const [key,fn] of Object.entries({extrude,sprites,outlineStrokes}))
    provide('KIT.typography.'+key,fn,{partial:true});
}
