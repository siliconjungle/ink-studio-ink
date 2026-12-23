import {axes,point,rows,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';
const unpack=p=>xyz(p).map(numberValue);
export function rendering(I){
  function envelope(points, offset, end, stride, first, count, pad = 0.015) {
    if (
      !Number.isInteger(stride) ||
      stride < 3 ||
      !Number.isInteger(offset) ||
      !Number.isInteger(end) ||
      offset < 0 ||
      end > points.length ||
      end <= offset ||
      (end - offset) % stride ||
      !Number.isFinite(pad) ||
      pad < 0
    )
      throw new RangeError('Invalid shadow position range');
    const rows=[];
    for(let i=offset;i<end;i+=stride)rows.push({x:points[i],y:points[i+1],z:points[i+2]});
    const {center,radius}=I.envelope(rows,pad);
    const [x,y,z]=unpack(center),[rx,ry,rz]=unpack(radius);
    return {first,count,x,y,z,rx,ry,rz};
  }
  function inLight(box,center,basis){
    if(!basis)return true;
    const {x,y,z,rx,ry,rz}=box;
    return I.inLight({center:{x,y,z},radius:{x:rx,y:ry,z:rz}},point(center),center[3],axes(basis));
  }
  function runs(boxes,center,basis,spans=[],classify){
    spans.length=0;
    for(let i=0;i<boxes.length;i++){
      const box=boxes[i],mode=classify?classify(box):0;
      const check=I.visibility(Number(mode),typeof mode==='number',!!basis);
      if(!check || check===2&&!inLight(box,center,basis))continue;
      // A classifier can observe the caller's span buffer on the next call.
      const n=spans.length;
      const result=I.merge(!!n,spans[n-2]??0,spans[n-1]??0,box.first,box.count);
      if(result.replace)spans[n-1]=numberValue(result.count);
      else spans.push(box.first,numberValue(result.count));
    }
    return spans;
  }
  function lightAxes(direction){
    if(!direction||direction.length!==3||!Array.from(direction).every(Number.isFinite)||!(direction[1]>0))
      throw new RangeError('Directional shadow direction must be a finite XYZ vector pointing above the ground');
    return rows(I.axes(point(direction),direction instanceof Float32Array)).map(numberValue);
  }
  function withinTexel(previous,proposed,size,tolerance){
    return !!previous&&tolerance>0&&I.stable(axes(previous),axes(proposed),size,tolerance);
  }
  function mip(pixels, side, scale) {
    if (
      !Number.isSafeInteger(scale) ||
      scale < 1 ||
      !Number.isSafeInteger(side) ||
      side < 1 ||
      side % (scale * 2) !== 0 ||
      pixels.length !== side * side * 6
    )
      throw new RangeError('Invalid packed paint atlas or mip scale');
    const stride=side*6;
    const out=new Uint8Array(pixels.length/(scale*scale));
    const offsets=Array.from({length:stride/(4*scale)},(_,i)=>i*scale*4);
    for(let y=0;y<side;y+=scale){
      const values=Array.from(pixels.slice(y*stride,(y+scale)*stride));
      out.set(I.mip(values,stride,scale,offsets),y/scale*offsets.length*4);
    }
    return out;
  }
  function distances(mask,size,w){
    if(!Number.isInteger(size)||size<2||mask.length!==size*size)throw new RangeError('Invalid distance grid');
    if(!Number.isFinite(w)||w<=0)throw new RangeError('Cell spacing must be finite and positive');
    const rows=Array.from({length:size},(_,y)=>Array.from({length:size},(_,x)=>mask[y*size+x]));
    return Float32Array.from(I.distances(rows,w),numberValue);
  }
  const field = 'spatial-grade';

  function bake({ min, max, size }, channels) {
    const names = Object.keys(channels);
    if (
      names.length < 1 ||
      names.length > 4 ||
      ![min, max, size].every(v => v.length === 3 && v.every(Number.isFinite)) ||
      !size.every((n, i) => Number.isInteger(n) && n > 0 && n <= 64 && max[i] > min[i]) ||
      names.some(name => typeof channels[name] !== 'function')
    )
      throw new RangeError('Expected a bounded grade volume and one to four named samplers');
    const [nx, ny, nz] = size,
      bytes = new Uint8Array(nx * ny * nz * 4);
    const spacing=unpack(I.spacing(point(min),point(max),point(size)));
    const step = size.map((_,i)=>spacing[i]);
    for (let z = 0; z < nz; z++)
      for (let y = 0; y < ny; y++)
        for(const [x,{x:px,y:py,z:pz}] of I.centers(point(min),point(step),y,z,nx).entries()){
          const offset=4*(x+nx*(y+ny*z));
          for (let i = 0; i < names.length; i++) {
            const amount = channels[names[i]](px, py, pz);
            if (!Number.isFinite(amount)) throw new RangeError('Non-finite spatial grade sample');
            bytes[offset + i] = I.quantize(amount);
          }
        }
    return { min, max, size, bytes, names };
  }

  function channel(grade, definition) {
    if(!grade || typeof definition?.path?.[0]!=='string')return -1;
    const text=value=>typeof value==='string'?value:'';
    return I.channel(grade.names,definition.path[0],{
      kind:text(definition.type),field:text(definition.field),count:definition.path.length,
      space:text(definition.space),invert:!!definition.invert,range:definition.range!==undefined,
      interpolation:text(definition.interpolation)
    });
  }

  function context(grade, prior) {
    if (!grade) return prior;
    const { min, max, size, bytes, names } = grade;
    const invSpan = min.map((v, k) => numberValue(I.reciprocal(v,max[k])));
    let last, values;
    return {
      ...prior,
      query: {
        probe(name, point, args) {
          if (name !== field) return prior?.query?.probe(name, point, args) ?? { status: 'absent' };
          if (last && point[0] === last[0] && point[1] === last[1] && point[2] === last[2])
            return { status: 'ok', value: values };
          last = [...point];
          values = Object.fromEntries(names.map(name => [name, 0]));
          const uv=min.map((v,k)=>I.normalized(point[k],v,invSpan[k]));
          const taps=I.corners({x:uv[0],y:uv[1],z:uv[2]},{x:size[0],y:size[1],z:size[2]});
          for(const [i,key] of names.entries()){
            values[key]=numberValue(I.value(taps,taps.map(t=>bytes[t.index+i])));
          }
          return { status: 'ok', value: values };
        }
      }
    };
  }
  return {shadowVolume:{envelope,inLight,runs,axes:lightAxes,withinTexel},
    paint:{mip},lightField:{distances},spatialGrade:{bake,channel,context}};
}
