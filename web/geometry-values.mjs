// KIT's array ABI and StudioRig's row-major records use the same axes.
export const point = a => ({x:a[0], y:a[1], z:a[2]});
export const xyz = p => [p.x,p.y,p.z];
export const axes = a => ({
  x:{x:a[0],y:a[1],z:a[2]}, y:{x:a[3],y:a[4],z:a[5]}, z:{x:a[6],y:a[7],z:a[8]}
});
export const rows = m => [m.x.x,m.x.y,m.x.z,m.y.x,m.y.y,m.y.z,m.z.x,m.z.y,m.z.z];
export const vector = (a,n=3) => Array.isArray(a)&&a.length===n&&a.every(Number.isFinite);
export const box = b => ({min:point(b.min),max:point(b.max)});
export const bounds = b => ({min:xyz(b.min),max:xyz(b.max)});
export const transform = p => ({axes:axes(p.R),offset:point(p.t)});
export const pose = t => ({R:rows(t.axes),t:xyz(t.offset)});
