/* Native splat frames for authored surface sampling and lighting. */
// Packed row validation and matrix callback handling adapted from Studio splat-frames.js.
import {xyz,rows} from './geometry-values.mjs';
export function frames(I,surface){
  const read=(data,q)=>({x:data[q],y:data[q+1],z:data[q+2]});
  const poseAt=(data,q)=>({x:read(data,q),y:read(data,q+4),z:read(data,q+8)});
  const tensor=(data,q)=>rows(I.symmetric(read(data,q+4),read(data,q+8)));
  const poseFields = [0, 1, 2, 4, 5, 6, 8, 9, 10];

  function interpolatePose(previous, current, alpha, { out = new Float32Array(current?.length ?? 0), visible } = {}) {
    if (!(previous instanceof Float32Array) || !(current instanceof Float32Array) ||
        !(out instanceof Float32Array) || current.length % 16 || previous.length !== current.length ||
        out.length !== current.length || !Number.isFinite(alpha) || alpha < 0 || alpha > 1 ||
        visible !== undefined && typeof visible !== 'function')
      throw new TypeError('Splat pose interpolation needs matching packed rows and an alpha from zero to one');
    if (out.buffer === previous.buffer && out.byteOffset < previous.byteOffset + previous.byteLength &&
        previous.byteOffset < out.byteOffset + out.byteLength)
      throw new RangeError('The interpolated pose must not overwrite the previous tick');
    out.set(current);
    if (alpha === 1) return out;
    for (let offset = 0; offset < current.length; offset += 16) {
      if (previous[offset + 3] <= 0 || out[offset + 3] <= 0 || previous[offset + 11] !== out[offset + 11])
        continue;
      if (visible && (!visible(previous, offset) || !visible(out, offset))) continue;
      const values=rows(I.pose(poseAt(previous,offset),poseAt(out,offset),alpha));
      for(let j=0;j<9;j++)out[offset+poseFields[j]]=values[j];
    }
    return out;
  }

  function covariance(data, q, basis, M, transpose = M.tr(basis)) {
    return M.mul(M.mul(basis,tensor(data,q)),transpose);
  }

  function create(world, time, M) {
    const { renderMetadata, pix, surfaceData, anim, data, rest, reconstructionPose } = world;
    const rig = anim?.rig, bones = anim?.bones;
    const matrices = new Map();
    function sample(i) {
      const offset = i * 3, p = i * 8, surfaceOffset = i * surface.STRIDE, q = i * 16;
      const fragment = reconstructionPose?.poses.get(i);
      let normal;
      if (pix?.[p]) normal = [pix[p + 3], pix[p + 4], pix[p + 5]];
      else if (renderMetadata?.normals?.[offset] || renderMetadata?.normals?.[offset + 1] || renderMetadata?.normals?.[offset + 2])
        normal = Array.from(renderMetadata.normals.subarray(offset, offset + 3));
      else if (surfaceData?.[surfaceOffset])
        normal = [surfaceData[surfaceOffset + 1], surfaceData[surfaceOffset + 2], surfaceData[surfaceOffset + 3]];


      const packed = Math.round(data[q + 11]), kind = packed % 16;
      const part = rig?.free?.[i] ? 0 : rig?.bid[i] || 0;
      const restData=rest||data,restKind = Math.round(restData[q + 11]) % 16;
      const skinned = bones && (kind === 12 || kind === 13 || !(packed & 32768) && (restKind === 12 || restKind === 13));
      const skinRows = kind === 12 || kind === 13 ? data : restData;
      const matrix = part ? rig.M : skinned ? bones : null;
      const bone = part || (skinned ? skinRows[q + 12] : 0);
      const blend = skinned ? skinRows[q + 14] : 0;
      const second = blend ? skinRows[q + 13] : 0;

      function matrixFrame(secondary, weight) {
        if (!matrix) return null;
        const key = [part ? 'rig' : 'bones', bone, secondary, weight].join(',');
        if (!matrices.has(key)) {
          const rows = matrix.slice(bone * 12, bone * 12 + 9);
          if (weight) for (let j = 0; j < 9; j++) rows[j] += (matrix[secondary * 12 + j] - rows[j]) * weight;
          const inverse = Math.abs(M.det(rows)) > 1e-8 ? M.inv(rows) : null;
          matrices.set(key, inverse && { basis: rows, inverse, normal: M.tr(inverse) });
        }
        return matrices.get(key);
      }
      const transform = matrixFrame(second, blend);
      const angle = kind === 5 ? time * data[q + 13] : 0;
      const c = Math.cos(angle), s = Math.sin(angle);
      if (normal && transform) normal = M.app(transform.normal, normal);
      if (normal && angle) normal = [c * normal[0] + s * normal[2], normal[1], c * normal[2] - s * normal[0]];
      const length = normal && Math.hypot(...normal);
      function worldCovector(axis) {
        const local = transform ? M.app(transform.normal, axis) : axis;
        return angle ? [c * local[0] + s * local[2], local[1], c * local[2] - s * local[0]] : local;
      }
      return { normal: length > 1e-8 ? normal.map(value => value / length) : null,
        rest: (fragment ? reconstructionPose.base : skinned ? restData :
          anim?.base instanceof Float32Array ? anim.base : rest || data).subarray(q, q + 3),
        position() {
          const p=read(data,q),ph=data[q+12],sp=data[q+13],rg=data[q+14];
          if((kind===12||kind===13)&&bones){
            const frame=b=>({axes:{x:read(bones,b*12),y:read(bones,b*12+3),z:read(bones,b*12+6)},offset:read(bones,b*12+9)});
            const a=frame(ph);
            return xyz(I.skin(kind,p,time,a,rg?frame(sp):a,rg));
          }
          if(kind===5)return xyz(I.orbit(p,c,s));
          return xyz(I.position(kind,p,time,ph,sp,rg,data[q+15]));
        },
        opacity() {
          return I.opacity(kind,data[q+3],time,data[q+12],data[q+13],data[q+14]);
        },
        covariance(out=new Float64Array(6)){
          let A=null;
          if(kind===5)A=[c,0,s,0,1,0,-s,0,c];
          else if((kind===12||kind===13)&&bones)A=bones.subarray(data[q+12]*12,data[q+12]*12+9);
          const k=I.variance(kind,time,data[q+12],data[q+13],data[q+14],data[q+15]);
          const result=A?covariance(data,q,A,M):tensor(data,q);
          out[0]=result[0]*k;out[1]=result[1]*k;out[2]=result[2]*k;
          out[3]=result[4]*k;out[4]=result[5]*k;out[5]=result[8]*k;
          return out;
        },
        basis() {
          const orbit = angle ? [c, 0, s, 0, 1, 0, -s, 0, c] : null;
          const posed = transform?.basis;
          return { anchor: fragment?.rotation ?? (orbit && posed ? M.mul(orbit, posed) : orbit || posed || [1,0,0,0,1,0,0,0,1]),
            covariance: kind === 12 || kind === 13 ? posed : orbit };

        },
        worldCovector,
        restNormal(axis) {
          // Reconstruction has already transferred baked normals to world space.
          return fragment?.transpose ? M.app(fragment.transpose, axis) : axis;
        },
        worldNormal(axis) {
          return fragment?.rotation ? M.app(fragment.rotation, axis) : worldCovector(axis);
        },
        localDirection(x, y, z) {
          const offset = [c * x - s * z, y, c * z + s * x];
          if (fragment?.transpose) return M.app(fragment.transpose, offset);
          // The primary bone carries the shape's local axes in the splat shader.
          const local = skinned && blend ? matrixFrame(0, 0) : transform;
          return local ? M.app(local.inverse, offset) : offset;
        },
        localOffset(x, y, z) {
          const offset = [c * x - s * z, y, c * z + s * x];
          if (fragment?.transpose) return M.app(fragment.transpose, offset);
          return transform ? M.app(transform.inverse, offset) : offset;
        }
      };
    }
    return sample;
  }
  return {create,covariance,interpolatePose};
}
