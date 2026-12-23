import {axes,point,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const zero={x:0,y:0,z:0},empty={x:zero,y:zero,z:zero};
const inactive={axes:empty,normal:empty,valid:false};
const vector=(a,i)=>a?point(a.subarray(i,i+3)):zero;
const covariance=(a,i)=>[a[i+4],a[i+5],a[i+6],a[i+8],a[i+9],a[i+10]];

export function surface(I,load){
  function indices(world, ids) {
    const selected =
      Array.isArray(ids) || ArrayBuffer.isView(ids)
        ? Array.from(ids)
        : ids && Number.isSafeInteger(ids.first) && Number.isSafeInteger(ids.count)
          ? Array.from({ length: ids.count }, (_, i) => i + ids.first)
          : null;
    if (
      !selected?.length ||
      selected.length > 250000 ||
      selected.some(i => !Number.isSafeInteger(i) || i < 0 || i >= world.count) ||
      new Set(selected).size !== selected.length
    )
      throw new RangeError('Surface splats need distinct valid indices');
    return selected;
  }
  function splats(input, selection, { pose, live = false } = {}) {
    const stage = input?.W ? input : null,
      world = stage?.W ?? input;
    if (
      !(world?.data instanceof Float32Array) ||
      typeof live !== 'boolean' ||
      (pose !== undefined && typeof pose !== 'function')
    )
      throw new TypeError('Splat anchors need a world or stage');
    const ids = indices(world, selection),
      count = ids.length,
      original = new Float32Array(count * 16),
      data = new Float32Array(count * 16);
    const pix = world.pix && new Float32Array(count * 8),
      surfaceData = world.surfaceData && new Float32Array(count * 8),
      normals = world.renderMetadata?.normals && new Float32Array(count * 3);
    ids.forEach((id, i) => {
      const rig = stage?.rig,
        raw = rig?.bid?.[id] ? stage.base : world.data;
      original.set(raw.subarray(id * 16, id * 16 + 16), i * 16);
      if (pix) pix.set(world.pix.subarray(id * 8, id * 8 + 8), i * 8);
      if (surfaceData) surfaceData.set(world.surfaceData.subarray(id * 8, id * 8 + 8), i * 8);
      if (normals) normals.set(world.renderMetadata.normals.subarray(id * 3, id * 3 + 3), i * 3);
    });
    data.set(original);
    let frames;
    const transforms = new Map();
    function begin(time) {
      pose?.(time);
      data.set(original);
      const rig = stage?.rig;
      transforms.clear();
      if (live) ids.forEach((id, i) => data.set(world.data.subarray(id * 16, id * 16 + 16), i * 16));
      else if (rig?.M)
        for (let i = 0; i < count; i++) {
          const part = rig.bid[ids[i]];
          if (!part) continue;
          const q = i * 16,
            k = part * 12;
          let transform = transforms.get(part);
          if (!transform) {
            transform=I.part(axes(rig.M.subarray(k,k+9)));
            transforms.set(part,transform);
          }
          const row=I.pose(transform.axes,point(rig.M.subarray(k+9,k+12)),
            point(original.subarray(q,q+3)),covariance(original,q)).map(numberValue);
          data.set(row.slice(0,3),q);
          data.set(row.slice(3,6),q+4);
          data.set(row.slice(6),q+8);
        }
      const anim = { bones: world.anim?.bones },
        fake = { data, rest: data, anim, pix, surfaceData, renderMetadata: { normals } };
      frames = load('KIT.splatFrames.create')(fake,time,load('KIT.M'));
    }
    const provider = load('KIT.materialisation.anchors.custom')(
      {
        count,
        begin,
        sample(i, time, out) {
          if (!frames) begin(time);
          out.velocity = null;
          const q = i * 16,
            p = i * 8,
            r = i * 3,
            plain = I.plain(data[q+11]),
            frame = plain ? null : frames(i),
            position = plain ? null : frame.position();
          for (let a = 0; a < 3; a++) out.position[a] = plain ? data[q + a] : position[a];
          if(plain)covariance(data,q).forEach((v,j)=>out.covariance[j]=v);
          else frame.covariance(out.covariance);
          const normal=frame?.normal,part=stage?.rig?.bid?.[ids[i]];
          const transform=(!live && part && transforms.get(part))||inactive;
          const result=I.normal(Array.from(out.covariance),plain,!!pix?.[p],
            vector(pix,p+3),vector(normals,r),surfaceData?.[p]?vector(surfaceData,p+1):zero,
            !!normal,normal?point(normal):zero,transform);
          xyz(result).forEach((v,j)=>out.normal[j]=numberValue(v));
          out.color = data[q + 7];
          out.alpha = plain ? data[q + 3] : frame.opacity();
          return load('KIT.materialisation.anchors.validate')(out);
        },
        restore(i, out) {
          out.set(data.subarray(i * 16, i * 16 + 16));
        }
      }
    );
    return provider;
  }
  return splats;
}
