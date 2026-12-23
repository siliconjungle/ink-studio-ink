// Host options and map lifetimes adapted from paq-coordinate-maps.
export function makeMaps(I) {
  const point=([x,y,z])=>({x,y,z});
  const finite = n => Number.isFinite(n) && Math.abs(n) <= 1e9;
  const tuple = (values, count, valid = finite) =>
    Array.isArray(values) && values.length === count && Array.from(values).every(valid);
  const identity = [[1, 0, 0], [0, 1, 0]];
  const unitQuad = [[0, 0], [1, 0], [1, 1], [0, 1]];
  const axes = ({ width, height }) => [width, height];
  const inUnit = n => n >= -1e-12 && n <= 1 + 1e-12;

  function optionUnits({ units = 'pixels' }) {
    if (!['pixels', 'normalized'].includes(units)) throw new RangeError('Image coordinates need pixels or normalized units');
    return units;
  }

  function matrixMap(matrix,clip=false) {
    return (u,v,out)=>{
      const {x,y}=I.project(matrix,u,v);
      if(!finite(x)||!finite(y)||clip&&(!inUnit(x)||!inUnit(y)))return false;
      out[0]=clip?I.unit(x):x;
      out[1]=clip?I.unit(y):y;
      return true;
    };
  }
  function inverse(matrix) {
    const adj=I.inverse(matrix);
    if(I.singular(matrix.x,adj))throw new RangeError('Image transform matrix must be invertible');
    return adj;
  }

  function transform(grid, options) {
    const units = optionUnits(options), [sx, sy] = units === 'pixels' ? axes(grid) : [1, 1];
    const { matrix = identity, rotation = 0, scale = 1, offset = [0, 0],
      pivot = grid.pivot ? [I.pivot(grid.pivot[0],sx,grid.width),I.pivot(grid.pivot[1],sy,grid.height)] : [sx / 2, sy / 2] } = options;
    const factors = typeof scale === 'number' ? [scale, scale] : scale;
    if (!tuple(matrix, 2, row => tuple(row, 3)) || !finite(rotation) ||
        !tuple(factors, 2, n => finite(n) && Math.abs(n) >= 1e-9) || !tuple(pivot, 2) || !tuple(offset, 2))
      throw new RangeError('Image transform needs a 2 by 3 affine matrix, finite rotation, nonzero scale, pivot and offset');
    const matrixUV=I.affine(point(matrix[0]),point(matrix[1]),...factors,...pivot,...offset,sx,sy,rotation);
    const projection=inverse(matrixUV);
    return {projection,map:matrixMap(projection),linear:[matrixUV.x.x,matrixUV.x.y,matrixUV.y.x,matrixUV.y.y]};
  }

  function crop(grid, options) {
    const units = optionUnits(options), [sx, sy] = units === 'pixels' ? axes(grid) : [1, 1];
    const { rect = [0, 0, sx, sy] } = options;
    if (!tuple(rect, 4) || rect[2] <= 0 || rect[3] <= 0)
      throw new RangeError('Image crop needs [x, y, width, height] with positive sides');
    const [x,y,w,h]=rect.map((n,i)=>I.decode(n,i%2?sy:sx));
    return {cropOrigin:[x,y],span:[w,h],map:matrixMap({x:point([w,0,x]),y:point([0,h,y]),z:point([0,0,1])})};
  }

  function symmetry(_grid, { axis = 'x', side = 'low', pivot = [.5, .5] }) {
    if (!['x', 'y', 'both'].includes(axis) || !['low', 'high'].includes(side) ||
        !tuple(pivot, 2, n => Number.isFinite(n) && n >= 0 && n <= 1))
      throw new RangeError('Image symmetry needs x, y or both, a low or high side and a normalized pivot');
    const [x, y] = pivot, sign = side === 'low' ? -1 : 1;
    return { map(u, v, out) {
      out[0] = axis === 'y' ? u : I.symmetry(u,x,sign);
      out[1] = axis === 'x' ? v : I.symmetry(v,y,sign);
      return true;
    } };
  }

  function polar(grid, { mode = 'toPolar', center = [.5, .5], radius = .5, rotation = 0 }, output) {
    if (!['toPolar', 'fromPolar'].includes(mode) || !tuple(center, 2) || !finite(radius) || radius <= 0 || !finite(rotation))
      throw new RangeError('Image polar mapping needs a direction, center, positive radius and finite rotation');
    const [cx, cy] = center, phase = I.phase(rotation);
    const [width, height] = axes(mode === 'toPolar' ? grid : output);
    const short = Math.min(width, height);
    const sx = short / width, sy = short / height;
    const forward=mode==='toPolar';
    return {angularU:!forward,map(u,v,out,clip=true) {
      const {x,y}=I.polar(u,v,cx,cy,sx,sy,radius,phase,forward);
      if(!finite(x)||!finite(y)||!forward&&clip&&y>1)return false;
      out[0]=x;
      out[1]=y;
      return true;
    }};
  }

  function perspective(_grid, options, output) {
    const { corners = unitQuad, clip = true } = options;
    const units = optionUnits({ units: 'normalized', ...options });
    if (!tuple(corners, 4, point => tuple(point, 2)) || typeof clip !== 'boolean')
      throw new RangeError('Image perspective needs four destination corners and a clip switch');
    const points = units === 'pixels' ? corners.map(([x, y]) => [x / output.width, y / output.height]) : corners;
    const edge = (a, b) => [b[0] - a[0], b[1] - a[1]];
    const sides = points.map((point, index) => edge(point, points[(index + 1) % 4]));
    if (sides.some(([x, y], index) => {
      const [u, v] = sides[(index + 1) % 4];
      return !I.convex(x,y,u,v);
    })) throw new RangeError('Perspective corners must be convex and ordered top-left, top-right, bottom-right, bottom-left');
    // Map the unit square to the quad, then invert without fixing the homogeneous origin.
    const matrix=inverse(I.quad(...points.map(([x,y])=>({x,y}))));
    const map = matrixMap(matrix), clipped = matrixMap(matrix, clip);
    return { map: (u, v, out, inside = true) => (inside ? clipped : map)(u, v, out) };
  }

  return { transform, crop, symmetry, polar, perspective };
}
