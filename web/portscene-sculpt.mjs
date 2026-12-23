import {point,xyz,axes,rows,box,bounds} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

export function sculpt(I){
  const matrix=a=>axes(a.flat());
  const array=m=>{const v=rows(m);return [v.slice(0,3),v.slice(3,6),v.slice(6)];};
  const modes = Object.freeze(['grab','flatten','scrape','crease','pinch']);
  const controls = Object.freeze(['size','strength','delta','depth','mirror','angle']);
  const fields = (value, names) => value && Object.getPrototypeOf(value)===Object.prototype &&
    Object.keys(value).every(key=>names.includes(key));
  const between = (n,min,max) => Number.isFinite(n) && n>=min && n<=max;
  const vector = p => Array.isArray(p) && p.length===3 && Array.from(p).every(n=>between(n,-1e6,1e6));

  function sizeOf(size) {
    if (!fields(size,['unit','radius']) || !['world','pixels'].includes(size.unit) ||
        !between(size.radius,...(size.unit==='world' ? [.005,20] : [.5,64])))
      throw new RangeError('Freeform brush size needs a radius of .005–20 world units or .5–64 art pixels');
    return { unit:size.unit,radius:size.radius };
  }

  function radius(size, worldPerPixel) {
    const authored=sizeOf(size);
    const pixels=authored.unit==='pixels';
    if (pixels&&!between(worldPerPixel,1e-8,1e4)) throw new RangeError('A pixel-sized stamp needs a world scale at the surface');
    return I.brushRadius(authored.radius,pixels,pixels?worldPerPixel:1);
  }

  function checkIntensity(mode,strength,depth) {
    if (!modes.includes(mode) || !between(strength,.01,1) ||
        depth!==undefined && (!['scrape','crease'].includes(mode) || !between(depth,.001,20)))
      throw new RangeError('Freeform brushes need a supported mode, strength .01–1, and optional scrape or crease depth');
  }

  function mirrorOf(mirror) {
    if (!fields(mirror,['axis','at']) || !['x','y','z'].includes(mirror.axis) || !between(mirror.at ?? 0,-1e6,1e6))
      throw new TypeError('A freeform mirror needs a solid-space x, y or z plane');
    return {axis:mirror.axis,at:mirror.at ?? 0};
  }

  function settings(mode, raw) {
    if (!fields(raw,controls)) throw new TypeError('Invalid freeform brush controls');
    const { size,strength=1,delta,depth,mirror,angle }=raw;
    checkIntensity(mode,strength,depth);
    if (mode==='grab' ? !vector(delta) || !between(I.magnitude(point(delta)),1e-6,20) : delta!==undefined)
      throw new TypeError('Grab needs a nonzero XYZ displacement in world units');
    if (angle!==undefined && (!['crease','pinch'].includes(mode) || !between(angle,-360,360)))
      throw new RangeError('Crease and pinch allow a tangent angle from −360 to 360 degrees');
    return { size:sizeOf(size),strength,...(delta && {delta:delta.slice()}),...(depth!==undefined && {depth}),
      ...(angle!==undefined && {angle}),...(mirror!=null && {mirror:mirrorOf(mirror)}) };
  }

  // The axes are the captured tangent, bitangent and outward normal expressed
  // in rest coordinates per unit of captured world travel. A mirror flips one row.
  function stamp(raw,mode) {
    if (!fields(raw,['origin','axes','radius','drag']) || !vector(raw.origin) ||
        !Array.isArray(raw.axes) || raw.axes.length!==3 || !Array.from(raw.axes).every(vector) ||
        !between(raw.radius,1e-8,10000))
      throw new TypeError('A freeform stamp needs a rest-space origin, three axes and a positive resolved radius');
    const origin=raw.origin.slice(), axes=raw.axes.map(row=>row.slice()), radius=raw.radius;
    const drag=raw.drag;
    if (mode==='grab' ? !vector(drag) || !between(I.magnitude(point(drag)),1e-6,I.dragLimit(radius)) : drag!==undefined)
      throw new RangeError('Grab displacement must be at most 45% of the resolved brush radius');
    const frame=I.frame(point(origin),matrix(axes),radius,point(drag??[0,0,0]));
    if(!frame.valid)throw new RangeError('A freeform stamp needs an invertible local frame');
    return {origin,axes,inverse:array(frame.inverse),radius,bounds:bounds(frame.bounds),normalScale:frame.normalScale,
      ...(drag&&{displacement:xyz(frame.displacement)})};
  }

  function reflect(row, mirror) {
    const {axis,at}=mirrorOf(mirror), index='xyz'.indexOf(axis), origin=row.origin.slice();
    origin[index]=numberValue(I.reflect(+origin[index],at));
    return {...row,origin,axes:row.axes.map(row=>I.mirrorRow(row,index))};
  }

  function prepare({ mode,strength=1,depth,stamps:raw }={}) {
    checkIntensity(mode,strength,depth);
    if (!Array.isArray(raw) || !raw.length || raw.length>64) throw new RangeError('Use 1–64 resolved freeform stamps');
    const stamps=Array.from(raw,row=>stamp(row,mode)),plan=I.regions(stamps.map(row=>box(row.bounds)));
    const regions=plan.rows.map(row=>stamps[row.source]?.bounds??bounds(row.bounds));
    const warp=I.warp(mode);
    // Stamps are mutable Studio objects. Sample the current frame on each call.
    function influence(p,base){
      const inputs=stamps.map(row=>({origin:point(row.origin),bounds:box(row.bounds),inverse:matrix(row.inverse),
        radius:row.radius,normalScale:row.normalScale,shift:point(row.displacement??row.axes[1])}));
      return I.influence(inputs,mode,strength,depth??0,p,base);
    }
    function pull(value){
      const p=point(value),hit=influence(p,0);
      return hit.amount?xyz(I.pull(p,hit)):value;
    }
    function field(base,conservative=false){
      return (x,y,z)=>{
        const p={x,y,z},previous=warp?0:base(x,y,z),hit=influence(p,previous);
        if(!hit.amount)return warp?base(x,y,z):previous;
        const value=warp?base(...xyz(I.pull(p,hit))):previous;
        return numberValue(I.modified(hit,mode,value,!!conservative));
      };
    }
    return {stamps,regions,bounds:regions.length===1?regions[0]:bounds(plan.bounds),field,pull:warp?pull:undefined};
  }

  function solid(S,base,program,options) {
    const reach=I.reach(box(program.bounds),point(base.bc),base.br);
    const sd=program.field((x,y,z)=>S.psd(base,x,y,z),true);
    const mat=program.pull ? S.mapSurfaceState(base.mat,program.pull) : base.mat;
    const sourceLocal=program.pull ? point=>base.sourceLocal(program.pull(point)) : base.sourceLocal;
    const geometryBounds=base.geometryBounds && bounds(I.merge(box(program.bounds),box(base.geometryBounds)));
    return S.add({bc:base.bc,br:reach,sd,sourceLocal,geometryBounds,sample(visit) {
      const original=base.res;
      base.res=this.res;
      try { base.sample(visit); }
      finally { base.res=original; }
      // Distribute additional seeds over each touched tangent plane. The ordinary
      // sculpt bake projects them onto the new field along its local gradient.
      let samples=0;
      for (const {origin,axes,radius} of program.stamps) {
        const plan=I.tangent(point(origin),point(axes[0]),point(axes[1]),radius,this.res,samples);
        samples=plan.total;
        if(samples>1500000)throw new RangeError('Freeform sculpt exceeds its surface sample budget');
        for(let i=0;i<plan.count;i+=512)
          for(const p of I.seeds(plan,i,Math.min(512,plan.count-i)))visit(...xyz(p));
      }
    }},mat,{...options,reach:numberValue(I.padding(+base.reach)),res:base.res});
  }

  return {settings,radius,reflect,prepare,solid};
}
