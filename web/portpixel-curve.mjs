import {numberValue as num} from './numeric-values.mjs';

export function installCurve({ink,provide},{size,raster,bounded,tuple}){
  const I=ink('portpixel_curve');
  const int=(x,min,max)=>Number.isSafeInteger(x)&&x>=min&&x<=max;
  const maxPixels=1048576,maxSegments=4096;
  function segmentList(source, strokeWidth) {
    const points = Array.isArray(source) ? source : source?.points;
    const closed = source?.closed ?? false;
    const axes = points?.[0]?.length;
    if (typeof closed !== 'boolean' || !Array.isArray(points) ||
        !int(points.length,closed?3:2,maxSegments+1) || ![2,3].includes(axes) ||
        !Array.from(points).every(point=>tuple(point,axes,bounded)))
      throw new TypeError('Curve map needs a bounded path in art pixel XY coordinates');
    const widthOK = value => Number.isFinite(value) && value>=0 && value<=16384;
    const widths = Array.isArray(strokeWidth) ? strokeWidth : points.map(()=>strokeWidth);
    if (!tuple(widths,points.length,widthOK) || !widths.some(value=>value>0))
      throw new RangeError('Curve map needs a positive full width or one nonnegative width per point');

    return {points,widths,closed};
  }

  function curveMap(source, {width,height,strokeWidth=8,feather=0,caps='round',overlap='nearest'} = {}) {
    size(width,height);
    if (width*height>maxPixels || !Number.isFinite(feather) || feather<0 || feather>16 ||
        !['round','butt'].includes(caps) || !['nearest','first','last'].includes(overlap))
      throw new RangeError('Invalid curve map grid, feather, cap style, or overlap rule');
    const {points,widths,closed}=segmentList(source,strokeWidth);
    const plan=I.plan(points,widths,{width,height,closed,round:caps==='round',feather,overlap});
    if(plan.issue)throw new RangeError(plan.issue);
    const count=width*height;
    const uv=new Float32Array(count*3), along=new Float64Array(count);
    const across=new Float32Array(count), tangent=new Float32Array(count*2);
    const coverage=new Float32Array(count), segmentIds=new Int32Array(count).fill(-1);
    const rows=Math.max(1,Math.floor(8192/width));
    let p=0;
    for(let y=0;y<height;y+=rows){
      const block=I.batch(plan,width,y,Math.min(rows,height-y));
      for(const cell of block){
        uv[p*3]=num(cell.u);uv[p*3+1]=num(cell.v);uv[p*3+2]=coverage[p]=num(cell.coverage);
        along[p]=num(cell.along);across[p]=num(cell.across);segmentIds[p]=cell.id;
        tangent[p*2]=num(cell.tx);tangent[p*2+1]=num(cell.ty);p++;
      }
    }
    return {
      value:raster(width,height,3,uv),
      along:raster(width,height,1,along),
      across:raster(width,height,1,across),
      tangent:raster(width,height,2,tangent),
      coverage:raster(width,height,1,coverage),
      segment:raster(width,height,1,segmentIds),
      length:plan.span
    };
  }

  const prefix='KIT.procedural.rasterWarp.';
  provide(prefix+'curveMap',curveMap);
  provide(prefix+'operations.warp%2EcurveMap.run',({path,width,height,options})=>curveMap(path,{...options,width,height}));
}
