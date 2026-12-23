import {poseTrack} from './portscene-track.mjs';
import {make} from './portscene-schema.mjs';
import {point as vec,xyz as unpack} from './geometry-values.mjs';

export function raster(I,{load},{A,color,integer,range,vector,record,list,types}) {
  const service=name=>load('KIT.procedural.'+name);
  const valid=types.raster;
  function pixels(width, height, max = 1048576) {
    if (!integer(width, 1, 4096) || !integer(height, 1, 4096) || I.countFor(width,height) > max)
      throw new RangeError('3D graph image exceeds its pixel budget');
    return I.countFor(width,height);
  }


  const offsets = [[1, 0, 0], [-1, 0, 0], [0, 1, 0], [0, -1, 0], [0, 0, 1], [0, 0, -1]];
  const corners = [
    [1, 3, 7, 5], [0, 4, 6, 2], [2, 6, 7, 3], [0, 1, 5, 4], [4, 5, 7, 6], [0, 2, 3, 1]
  ];
  const bits = i => [i & 1, i >> 1 & 1, i >> 2 & 1];
  const octants = Array.from({ length: 8 }, (_, i) => bits(i));
  const orient = {x:true,y:true,z:true};

  // Incident cells that meet only at an edge or corner need separate vertices.
  const fans = Array.from({ length: 256 }, (_, mask) => {
    const groups = Array(8).fill(-1);
    for (let start = 0; start < 8; start++) {
      if (!(mask & (1 << start)) || groups[start] !== -1) continue;
      const queue = [start];
      groups[start] = start;
      for (const cell of queue) for (const adjacency of [1, 2, 4]) {
        const next = cell ^ adjacency;
        if (mask & (1 << next) && groups[next] === -1) {
          groups[next] = start;
          queue.push(next);
        }
      }
    }
    return groups;
  });

  function meshVolume(slices, { pixelSize = .05, spacing = typeof pixelSize === 'number' ? pixelSize : pixelSize?.[0], center = [0, 0, 0], axis = 'z', alphaThreshold = 128,
    channel = 'alpha', edgeColor, extrude = false } = {}) {
    const { width, height } = slices?.[0] ?? {}, count = slices?.length;
    const size = typeof pixelSize === 'number' ? [pixelSize, pixelSize] : pixelSize;
    if (!Array.isArray(slices) || !integer(count, 1, 256) || !integer(width, 1, 1024) || !integer(height, 1, 1024) ||
        I.countFor(I.countFor(width,height),count) > 131072 || !Array.from(slices).every(image => image?.width === width && image?.height === height && valid(image)) ||
        !vector(size, 2) || size.some(n => !range(n, 1e-5, 1e3)) || !range(spacing, 1e-5, 1e3) || !vector(center, 3) ||
        !Object.hasOwn(orient, axis) || !integer(alphaThreshold, 1, 255))
      throw new RangeError('Slice mesh needs aligned rasters within its voxel budget, positive spacing and a valid axis');
    const colors=slices.map(service('raster.rgba'));
    const masks=slices.map(slice=>service('raster.channel')(slice,{channel}).data);
    const at = (x, y) => I.pixel(x,y,width,height);
    const filled = (x, y, z) => x >= 0 && x < width && y >= 0 && y < height && z >= 0 && z < count &&
      masks[z][at(x, y)] >= alphaThreshold;
    const pos = [], uv = [], tri = [], front = [], tmat = [], frontMaterials = [], materials = [], faces = new Map();
    const vertexMap = new Map(), cache = new Map();
    const edge = edgeColor === undefined ? null : color(edgeColor);
    const rgbMaterial = rgb => {
      const key = rgb.map(n => I.byte(n)).join(',');
      if (!faces.has(key)) {
        if (materials.length >= 65535) throw new RangeError('Slice mesh exceeds 65,535 materials');
        faces.set(key, materials.length);
        materials.push({ name: 'cell-' + key, rgb });
      }
      return faces.get(key);
    };
    function vertex(x, y, z, corner) {
      const [dx, dy, dz] = octants[corner], a = x + dx, b = y + dy, c = z + dz;
      const cornerKey = I.cornerKey(a,b,c,width,height);
      let groupMask = cache.get(cornerKey);
      if (groupMask === undefined) {
        groupMask = 0;
        for (const [i, [u, v, w]] of octants.entries()) if (filled(a - u, b - v, c - w)) groupMask |= 1 << i;
        cache.set(cornerKey, groupMask);
      }
      const key = cornerKey * 8 + fans[groupMask][corner];
      if (!vertexMap.has(key)) {
        if (pos.length >= 750000) throw new RangeError('Slice mesh exceeds the vertex budget');
        vertexMap.set(key, pos.length / 3);
        const point = unpack(I.voxel(vec([a,b,c]),vec([width,height,count]),vec([...size,spacing]),
          vec(center),String(axis)==='x',String(axis)==='y'));
        if (!vector(point, 3)) throw new RangeError('Slice geometry exceeds the coordinate budget');
        pos.push(...point);
        uv.push(I.ratio(a,width), I.textureV(b,height));
      }
      return vertexMap.get(key);
    }
    let solid = 0;
    for (let z = 0; z < count; z++) for (let y = 0; y < height; y++) for (let x = 0; x < width; x++) {
      if (!filled(x, y, z)) continue;
      solid++;
      const i = at(x, y) * 4, rgb = Array.from(colors[z].data.subarray(i, i + 3), n => I.channel(n));
      for (const [side, [dx, dy, dz]] of offsets.entries()) {
        if (filled(x + dx, y + dy, z + dz)) continue;
        if (tri.length >= 1500000) throw new RangeError('Slice mesh exceeds the triangle budget');
        const [a, b, c, d] = corners[side].map(corner => vertex(x, y, z, corner));
        const mat = rgbMaterial(edge && side < 4 ? edge : rgb);
        tri.push(a, b, c, a, c, d);
        tmat.push(mat, mat);
        if (extrude && side === 4) {
          front.push(a, b, c, a, c, d);
          frontMaterials.push(mat, mat);
        }
      }
    }
    if (!solid) throw new RangeError('No raster cells meet the slice threshold');
    const mesh = make(pos, tri, null, tmat, materials);
    mesh.uvs = Float32Array.from(uv);
    const report = { solid, slices: count, vertices: pos.length / 3, triangles: tri.length / 3, axis };
    const lo=[1e9,1e9,1e9],hi=[-1e9,-1e9,-1e9];
    for(const [i,n] of mesh.pos.entries()){
      const a=i%3;
      if(I.ordered(n,lo[a]))lo[a]=n;
      if(I.ordered(hi[a],n))hi[a]=n;
    }
    const result = { value: mesh, bounds: { min: lo, max: hi }, report };
    if (extrude) {
      const frontPositions = [], frontUV = [], vertices = new Map();
      const frontIndices = front.map(id => {
        if (!vertices.has(id)) {
          vertices.set(id, vertices.size);
          frontPositions.push(...mesh.pos.subarray(id * 3, id * 3 + 3));
          frontUV.push(...mesh.uvs.subarray(id * 2, id * 2 + 2));
        }
        return vertices.get(id);
      });
      result.front = make(frontPositions, frontIndices, null, frontMaterials, materials);
      result.front.uvs = Float32Array.from(frontUV);
    }
    return result;
  }

  function extrudeImage(source, { depth = .24, ...options } = {}) {
    return meshVolume([source], { ...options, spacing: depth, axis: 'z', extrude: true });
  }

  function sliceStack(slices, options) {
    return meshVolume(slices, options);
  }


  const name = value => typeof value === 'string' && /^[a-z][\w.-]{0,99}$/i.test(value) &&
    !['__proto__', 'constructor', 'prototype'].includes(value);
  const restVector = ([x, y]) => [x, y, 0];

  function topology(bones) {
    if (!Array.isArray(bones) || !integer(bones.length, 1, 96)) throw new RangeError('Sprite rigs need 1 to 96 bones');
    const byId = new Map(), order = [], path = new Set();
    for (const bone of bones) {
      const { id, parent, pivot, tip = pivot } = bone ?? {};
      if (!name(id) || byId.has(id) || parent !== undefined && !name(parent) || !vector(pivot, 2) || !vector(tip, 2))
        throw new RangeError('Sprite bone needs a unique ID, a pivot and an optional parent and tip');
      byId.set(id, { id, ...(parent !== undefined && { parent }), pivot: pivot.slice(), tip: tip.slice() });
    }
    const visited = new Set();
    function visit(id) {
      if (visited.has(id)) return;
      if (path.has(id) || !byId.has(id)) throw new RangeError('Sprite bones need existing parents without cycles');
      path.add(id);
      const bone = byId.get(id);
      if (bone.parent !== undefined) visit(bone.parent);
      path.delete(id);
      visited.add(id);
      order.push(bone);
    }
    for (const id of byId.keys()) visit(id);
    return order;
  }

  function spriteGeometry(width, height, mesh, segments) {
    if (mesh === undefined) {
      if (!vector(segments, 2) || !segments.every(n => integer(n, 1, 64))) throw new RangeError('Sprite grid segments must be 1 to 64');
      const [nx,ny]=segments, size=(nx+1)*(ny+1);
      const uv=I.gridCoordinates(nx,ny,size);
      return {points:Array.from({length:size},(_,i)=>[
        Math.fround(I.countFor(uv[2*i],width)),Math.fround(I.countFor(uv[2*i+1],height))]),
        triangles:Array.from(I.gridTriangles(nx,nx*ny))};
    }
    const { points, triangles } = mesh;
    if (!Array.isArray(points) || !integer(points.length, 3, 16384) || !Array.from(points).every(p => vector(p, 2)) ||
        !list(triangles) || !validFaces(triangles, points.length))
      throw new RangeError('Sprite topology needs pixel-space vertices and valid triangle indices');
    return { points: points.map(p => p.slice()), triangles: Array.from(triangles) };
  }

  function validFaces(triangles, count) {
    if (!integer(triangles.length, 3, 98304) || triangles.length % 3) return false;
    for (let i = 0; i < triangles.length; i += 3) {
      const a = triangles[i], b = triangles[i + 1], c = triangles[i + 2];
      if (![a, b, c].every(n => integer(n, 0, count - 1)) || a === b || b === c || a === c) return false;
    }
    return true;
  }

  function normalized(row, ids) {
    if (!record(row) || !Object.keys(row).length || Object.keys(row).length > ids.size ||
        Object.entries(row).some(([id, n]) => !ids.has(id) || !range(n, 0, 1e6)))
      throw new RangeError('Sprite weights need named bones and nonnegative finite values');
    const pairs = Object.entries(row).filter(([, weight]) => weight > 0);
    const total = pairs.reduce((sum, [, weight]) => sum + weight, 0);
    if (!total) throw new RangeError('Every sprite vertex needs a positive weight');
    return Object.fromEntries(pairs.map(([id, weight]) => [id, I.ratio(weight,total)]));
  }

  function distance2([x, y], { pivot: [u, v], tip: [a, b] }) {
    return I.boneDistance(x,y,u,v,a,b);
  }

  function bindSprite(source, bones, { mesh, segments = [12, 12], weights, influences = 2, smoothness = 1.5 } = {}) {
    if (!valid(source)) throw new TypeError('Sprite binding needs a source raster');
    const { width, height } = source;
    pixels(width, height);
    const order = topology(bones), { points, triangles } = spriteGeometry(width, height, mesh, segments),
      ids = new Set(order.map(bone => bone.id));
    if (!integer(influences, 1, 4) || !range(smoothness, .01, 1e4) ||
        weights !== undefined && (!Array.isArray(weights) || weights.length !== points.length))
      throw new RangeError('Sprite bind needs aligned vertex weights or a valid automatic bind');
    const bind = weights === undefined ? points.map(point => {
      const nearby = order.map(bone => [bone.id, distance2(point, bone)]);
      nearby.sort((a, b) => a[1] - b[1]);
      return normalized(Object.fromEntries(nearby.slice(0, influences).map(([id, d]) => [id, I.influence(smoothness,d)])), ids);
    }) : Array.from(weights, row => normalized(row, ids));
    return { width, height, bones: order, points, triangles, weights: bind };
  }

  function poseRow(value = {}) {
    if (!record(value) || Object.keys(value).some(key => !['angle', 'translate', 'scale'].includes(key)))
      throw new TypeError('Sprite pose needs angle, translate and scale channels');
    const { angle = 0, translate = [0, 0], scale = 1 } = value;
    if (!Number.isFinite(angle) || !Array.isArray(translate) || translate.length!==2 ||
        !Array.from(translate).every(Number.isFinite) || !Number.isFinite(scale) ||
        !I.poseValid(angle,translate[0],translate[1],scale))
      throw new RangeError('Invalid sprite bone pose');
    return { angle, translate, scale };
  }

  function compileSpritePose(tracks) {
    if (!record(tracks) || Object.keys(tracks).length > 96)
      throw new RangeError('Sprite pose needs bounded tracks and finite time');
    const compiled = Object.entries(tracks).map(([id, rows]) => {
      if (!name(id) || !Array.isArray(rows) || !integer(rows.length, 1, 4096))
        throw new RangeError('Sprite bone track needs an ID and 1 to 4096 keys');
      const keys = Array.from(rows, ({ time, ease, ...value }) => ({ time, ease, value: poseRow(value) }));
      return [id, poseTrack(I,keys)];
    });
    return (time = 0) => {
      if (!Number.isFinite(time)) throw new RangeError('Sprite pose needs bounded tracks and finite time');
      return Object.fromEntries(compiled.map(([id, track]) => [id, track(time)]));
    };
  }

  function spritePose(tracks, time = 0) {
    return compileSpritePose(tracks)(time);
  }

  function skinSprite(source, bind, pose = {}, options = {}) {
    if (!valid(source) || source.width !== bind?.width || source.height !== bind?.height || !record(pose))
      throw new TypeError('Sprite skin needs the original raster dimensions, a bind and a pose');
    const { width = source.width, height = source.height, filter = 'nearest', motion, ...settings } = options;
    pixels(width, height);
    const geometry = bindSprite(source, bind.bones, { mesh: { points: bind.points, triangles: bind.triangles }, weights: bind.weights });
    const deform = motion === undefined ? point => point : service('motionDeformation.map2D')(motion);
    if (motion !== undefined) service('motionDeformation.visitBudget')(geometry.points.length + 2 * geometry.bones.length, deform);
    const bones = new Map(), ids = new Set(geometry.bones.map(bone => bone.id));
    if (Object.keys(pose).some(id => !ids.has(id))) throw new RangeError('Sprite pose references an unknown bone');
    for (const { id, pivot, parent } of geometry.bones) {
      const { angle, translate, scale } = poseRow(Object.hasOwn(pose, id) ? pose[id] : undefined), xyz = restVector(pivot);
      const local = types.local({ rotation: [0, 0, angle], scale: [scale, scale, 1] });
      local.offset = I.offset(local,vec(xyz),vec(restVector(translate)));
      bones.set(id, parent === undefined ? local : I.combineFrames(bones.get(parent), local));
    }
    const points = geometry.points.map((point, i) => {
      let out = vec([0,0,0]);
      const xyz = vec(restVector(point));
      for (const [id, weight] of Object.entries(geometry.weights[i])) {
        out = I.blend(out,bones.get(id),xyz,weight);
      }
      const moved = deform([out.x,out.y]);
      if (!vector(moved, 2)) throw new RangeError('Sprite deformation exceeds coordinate limits');
      return moved;
    });
    const from = geometry.points.map(([x, y]) => [I.ratio(x,source.width), I.ratio(y,source.height)]);
    const to = points.map(([x, y]) => [I.ratio(x,width), I.ratio(y,height)]);
    const result = service('rasterWarp.mesh')(source, { from, to, triangles: geometry.triangles },
      { ...settings, width, height, filter, edge: settings.edge ?? 'transparent' });
    const joints = Object.fromEntries(geometry.bones.map(({ id, pivot, tip }) => [id, {
      pivot: deform(unpack(I.position(bones.get(id),vec(restVector(pivot)))).slice(0, 2)),
      tip: deform(unpack(I.position(bones.get(id),vec(restVector(tip)))).slice(0, 2))
    }]));
    return { ...result, points, joints };
  }


  Object.assign(A,{extrudeImage,sliceStack,bindSprite,spritePose,compileSpritePose,skinSprite});
  return pixels;
}
