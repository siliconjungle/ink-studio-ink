import {point as vec,xyz} from './geometry-values.mjs';
import {validPalette} from './portpixel-values.mjs';

// Builder and sculpt handles stay owned by Studio. Track the shared bake
// budget before allocating any fields and retain authoring order for ties.
export function worlds(I,{KIT:K,load},{A,integer,range,record,vector:bounded,color}){
  const {object,lightOptions,camera}=A;
  const packed=rgb=>I.packed(vec(rgb));
  const length=v=>Math.hypot(v.x,v.y,v.z);
  const plain = value => value && Object.getPrototypeOf(value) === Object.prototype;
  const vector = value => Array.isArray(value) && value.length === 3 && Array.from(value).every(Number.isFinite);
  function retain(value) {
    if (value === undefined || value === false) return false;
    if (value === true) value = {};
    if (!plain(value) || Object.keys(value).some(key => !['rules','epsilon','steps','posed'].includes(key)))
      throw new TypeError('SDF assist needs a boolean or an object with rules, epsilon, steps and posed');
    const { rules: authored, epsilon = .0015, steps = 160, posed = false } = value;
    if (typeof posed !== 'boolean') throw new TypeError('Posed SDF assist needs a boolean');
    if (!range(epsilon,.0001,.05) ||
        !integer(steps,16,512))
      throw new RangeError('SDF assist needs epsilon in .0001–.05 and 16–512 trace steps');
    if (authored !== undefined && (!Array.isArray(authored) || authored.length > 64))
      throw new TypeError('SDF assist rules need an array of up to 64 entries');
    if(authored)for(const rule of authored){
      if (!plain(rule) || Object.keys(rule).some(key => !['select','bounds','enabled'].includes(key)))
        throw new TypeError('Invalid SDF assist rule');
      const { select, bounds, enabled = true } = rule;
      if (typeof enabled !== 'boolean') throw new TypeError('SDF assist rule enabled must be a boolean');
      if (bounds !== undefined && (!plain(bounds) || !vector(bounds.min) || !vector(bounds.max) ||
          bounds.min.some((n,i) => n >= bounds.max[i])))
        throw new RangeError('SDF assist bounds need increasing world-space XYZ limits');
      if(select!==undefined)load('TargetSelectors.prepare')(select);
    }
    return true;
  }
  function area(mesh) {
    const { tri, pos } = mesh;
    const at=i=>vec(pos.subarray(i,i+3));
    let total = 0;
    for (let i = 0; i < tri.length; i += 3) {
      const a = tri[i] * 3, b = tri[i + 1] * 3, c = tri[i + 2] * 3;
      total=I.addArea(total,length(I.faceCross(at(a),at(b),at(c))));
    }
    return total;
  }

  function world(objects, { seed = 0, lights = [], camera: view, background = '#171d30', look = {},
    palette: authoredPalette, style = {}, surfaces, meshes = [] } = {}) {
    if (!Array.isArray(objects) || !Array.isArray(meshes) || !integer(objects.length + meshes.length, 1, 32) || !Number.isSafeInteger(seed) ||
        !record(look) || !record(style)) throw new RangeError('Scene needs 1 to 32 mesh objects and finite settings');
    K.sceneMeshes.list({ meshes }, true);
    const rows = Array.from(objects, row => object(row?.mesh, row)), ids = new Set(rows.map(row => row.id));
    if (ids.size !== rows.length) throw new RangeError('Scene mesh objects need unique IDs');
    let cost={work:0,triangles:0,cells:0};
    const min = [Infinity, Infinity, Infinity], max = [-Infinity, -Infinity, -Infinity];
    function include(lo, hi) {
      for (let axis = 0; axis < 3; axis++) {
        min[axis] = I.lower(lo[axis], min[axis]);
        max[axis] = I.upper(hi[axis], max[axis]);
      }
    }
    for (const mesh of meshes) {
      const bounds = K.sceneMeshes.bounds(mesh);
      include(bounds.min, bounds.max);
    }
    const backgroundHex = packed(color(background));
    const palette = [backgroundHex];
    if (authoredPalette !== undefined) {
      if (!validPalette(authoredPalette)) throw new RangeError('Invalid scene palette');
      const values = authoredPalette.palette ?? authoredPalette;
      for (const entry of Array.from(values)) {
        const hex = typeof entry === 'number' ? entry : packed(color(entry));
        if (palette.length < 256 && !palette.includes(hex)) palette.push(hex);
      }
    } else if (meshes.length) {
      const counts = new Map();
      for (const mesh of meshes) {
        const { pixels } = K.sceneMeshes.layer(mesh);
        const step = 4 * Math.ceil(pixels.length / (4 * 4096));
        for (let i = 0; i < pixels.length; i += step) if (pixels[i + 3]) {
          const hex = (pixels[i] << 16) | (pixels[i + 1] << 8) | pixels[i + 2];
          if (hex !== backgroundHex) counts.set(hex, (counts.get(hex) ?? 0) + 1);
        }
      }
      for (const [hex] of [...counts].sort((a, b) => b[1] - a[1] || a[0] - b[0]).slice(0, 64)) palette.push(hex);
    }
    const views = rows.map(row => {
      const { mesh, resolution, cells } = row, { lo, hi } = load('KIT.mesh.box')(mesh), surface = area(mesh);
      cost=I.bakeCost(cost,!!row.facets,mesh.tri.length,surface,resolution,cells);
      if(!(surface>0)||!I.bakeAllowed(cost))
        throw new RangeError('Scene mesh bake exceeds its surface or field budget');
      include(lo, hi);
      const view = load('KIT.mesh.look')(mesh, { bg: backgroundHex, hues: 8, shades: 5 });
      if (authoredPalette === undefined) for (const hex of view.pal.slice(1))
        if (palette.length < 256 && !palette.includes(hex)) palette.push(hex);
      return view;
    });
    if (palette.length < 2) palette.push(backgroundHex === 0xffffff ? 0 : 0xffffff);
    const target = min.map((n, i) => I.center(n,max[i])), radius = I.sceneRadius(length(I.delta(vec(min),vec(max))));
    const light = lightOptions(lights);
    const { ambient = .38, sky = .24, sunStrength = .63, direction = [-.58, .8, .42] } = style;
    if (![ambient, sky, sunStrength].every(n => range(n, 0, 4)) || !bounded(direction, 3) || length(vec(direction)) < 1e-8)
      throw new RangeError('Invalid baked scene lighting');
    const B = load('makeBuilder')(seed,palette), S=load('makeSculpt')(B);
    S.keepRenderSdf = retain(look.sdfAssist);
    S.sun = xyz(I.normalize(vec(direction),length(vec(direction))));
    S.amb = ambient;
    S.sky = sky;
    S.sunK = sunStrength;
    for (const [i, row] of rows.entries()) {
      if(row.facets){
        const mesh=row.mesh;
        const color=f=>{const j=Number(f.id),indices=Array.from(mesh.tri.subarray(j*3,j*3+3));
          if(mesh.vcol)return [0,1,2].map(k=>I.facetChannel(...indices.map(i=>mesh.vcol[i*3+k])));
          return (mesh.mats[mesh.tmat[j]??0]?.rgb??[.5,.5,.5]).map(x=>x*255);};
        K.facets.draw(B,K.facets.fromMesh(mesh),{...(!row.facets.palette&&{color}),light:direction,ambient:Math.min(1,ambient),...row.facets,object:row.id,material:row.material,emissive:row.emissive});
        continue;
      }
      const field = load('KIT.mesh.field')(row.mesh, { cells: row.cells, thick: row.thickness });
      // Resolve the sampled face hue into the world palette while retaining object and material ownership.
      const baked = views[i];
      const ramps = baked.ramps.map(ramp => ramp.map(slot => {
        const hex = baked.pal[slot], rgb = [hex >> 16, hex >> 8 & 255, hex & 255];
        let best = Infinity, index = 1;
        for (let i = 1; i < palette.length; i++) {
          const candidate = palette[i];
          const d=I.colorDistance(vec(rgb),vec([candidate>>16,candidate>>8&255,candidate&255]));
          if (d < best) { best = d; index = i; }
        }
        return index;
      }));
      const mat = { r: ramps[0], materialId: row.material, em: row.emissive, tex(x, y, z, _ny, level) {
        const face = field.tri(x, y, z), ramp = ramps[face < 0 ? 0 : baked.triHue[face]];
        return ramp[I.rampSlot(level,ramp.length)];
      } };
      load('KIT.mesh.solid')(S, row.mesh, mat, { field, res: row.resolution, objectId: row.id });
    }
    S.bake();
    return B.finish({ ...light, radius, dither: 0, look: { splatCoverage: 'continuous', ...look },
      cam: camera({ target, dist: I.sceneDistance(radius), yaw: .36, pitch: .18, ...view }),
      ...(meshes.length && { meshes: meshes.slice() }),
      ...(surfaces && { spriteSurfaces: surfaces }) });
  }


  A.world=world;
}
