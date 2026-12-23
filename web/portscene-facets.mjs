import {point,xyz,bounds as unpack} from './geometry-values.mjs';
import {make} from './portscene-schema.mjs';

// Evaluate a signed field in its oriented, anisotropic lattice. Both extractors
// return indexed triangles in lattice space for conversion back to world XYZ.
export function facets(I,{KIT:K,load},{A,range}){
  const fail=message=>{throw new RangeError('Facets: '+message);};
  const vec=p=>Array.isArray(p)&&p.length===3&&p.every(n=>range(n,-1e6,1e6));
  const num=(x,a,b,label)=>{if(!range(x,a,b))fail('invalid '+label);return x;};
  const budget=(x,max,label)=>{
    if(!Number.isSafeInteger(x))fail('invalid '+label);
    num(x,1,max,label);
  };
  function fromSdf(
    source,
    {
      bounds,
      size = 0.3,
      orientation = [0, 0, 0],
      origin,
      method = 'dualContour',
      iso = 0,
      refine = 2,
      maxCells = 150000,
      maxSamples = 2000000,
      maxFacets = 50000,
      maxVertices = 100000,
      normal
    } = {}
  ) {
    const fn=source;
    if (!fn || !vec(bounds?.min) || !vec(bounds?.max) || bounds.min.some((v, i) => v >= bounds.max[i]))
      fail('expected a signed field and ordered bounds');
    const cell = typeof size === 'number' ? [size, size, size] : size;
    if (!vec(cell) || cell.some(v => v < 0.0001 || v > 1e4) || Math.max(...cell) / Math.min(...cell) > 32)
      fail('expected positive facet sizes with aspect ratio at most 32');
    if (!['dualContour', 'surfaceNets'].includes(method) || (normal !== undefined && typeof normal !== 'function'))
      fail('invalid extraction method/normal');
    budget(maxCells, 1000000, 'cell budget');
    budget(maxSamples, 14000000, 'sample budget');
    budget(maxFacets, 500000, 'facet budget');
    budget(maxVertices, 1000000, 'vertex budget');
    num(iso, -1e6, 1e6, 'iso value');
    num(refine, 0, 8, 'refinement');
    if (!Number.isInteger(refine)) fail('invalid refinement');
    if(!vec(orientation))fail('expected XYZ orientation in radians');
    const axes=I.rotation(point(orientation.map(Math.cos)),point(orientation.map(Math.sin)));
    const originPoint=origin??bounds.min.map((v,i)=>I.center(v,bounds.max[i]));
    if(!vec(originPoint))fail('invalid grid origin');
    const at=point(originPoint),step=point(cell);
    const world=p=>xyz(I.facetWorld(axes,at,step,point(p)));
    const domain=unpack(I.lattice(axes,at,step,point(bounds.min),point(bounds.max)));
    const extracted = load('KIT.procedural.geometry.'+method)((x, y, z) => fn(...world([x, y, z])), domain, {
      cell: 1,
      iso,
      refine,
      maxCells,
      maxSamples,
      latticeBounds: { min: domain.min.map(Math.floor), max: domain.max.map(Math.ceil) },
      ...(normal && {
        normal: (x, y, z) => {
          const n = normal(...world([x, y, z]));
          if (!vec(n) || Math.hypot(...n) < 1e-12) fail('invalid normal');
          return xyz(I.facetNormal(axes,step,point(n)));
        }
      })
    });
    if(extracted.triangles.length>maxFacets)fail('invalid geometry or facet/vertex budget exceeded');
    return compile(extracted.points.map(world),extracted.triangles, {
      maxFacets,
      maxVertices,
      stats: {
        method,
        cells: extracted.work.cells,
        samples: extracted.work.samples,
        activeCells: extracted.work.active,
        size: cell.slice(),
        orientation: orientation.slice()
      }
    });
  }
  A.facetedSDF=function facetedSDF(source,{bounds,time=0,appearance={},...options}={}){
    const sample=A.sdfSampler(source,time);
    const value=fromSdf(sample,{...options,bounds:A.sdfExtent(source,bounds)});
    return {value,mesh:toMesh(value,appearance)};
  };
  function compile(vertices,faces,{maxFacets=50000,maxVertices=100000,stats={}}={}){
    if(vertices.length>maxVertices||faces.length>maxFacets||!vertices.every(vec))
      fail('invalid geometry or facet/vertex budget exceeded');
    if(!faces.every(f=>Array.isArray(f)&&f.length===3&&f.every(i=>Number.isSafeInteger(i)&&i>=0&&i<vertices.length)))
      fail('invalid triangle index');
    const min=[Infinity,Infinity,Infinity],max=[-Infinity,-Infinity,-Infinity];
    for(const p of vertices)for(let i=0;i<3;i++){
      min[i]=I.lower(min[i],p[i]);
      max[i]=I.upper(max[i],p[i]);
    }
    const facets=I.compileFacets(vertices.map(point),faces).map(f=>({
      id:String(f.id),indices:f.indices,normal:xyz(f.normal),center:xyz(f.center),area:f.area
    }));
    return K.procedural.data.freeze({format:'ink-studio/faceted-surface',version:1,vertices,facets,
      bounds:vertices.length?{min,max}:null,stats:{...stats,vertices:vertices.length,facets:facets.length}});
  }
  function rgb(c){
    if(typeof c==='string'&&/^#[\da-f]{6}$/i.test(c))return [1,3,5].map(i=>parseInt(c.slice(i,i+2),16));
    if(!vec(c)||c.some(v=>v<0||v>255))fail('expected RGB bytes or #RRGGBB');
    return c.slice();
  }
  function paint(plan,{palette=['#496975','#779386','#d5b37a'],color,grouping='normal',normalAngle=.35,
      groupSize=.6,seed=1,variation=.06,light=[-.5,.8,.45],ambient=.3,shadeSteps=6,emissive=false}={}){
    if(!Array.isArray(palette)||!palette.length||palette.length>256)fail('invalid palette');
    const colors=palette.map(rgb);
    if(color!==undefined&&typeof color!=='function')color=rgb(color);
    if(typeof grouping!=='function'&&!['normal','spatial','facet'].includes(grouping))fail('unknown color grouping');
    num(normalAngle,.02,Math.PI/2,'normal angle');
    num(groupSize,.0001,1e5,'group size');
    num(seed,0,4294967295,'seed');
    if(!Number.isInteger(seed))fail('invalid seed');
    num(variation,0,.5,'variation');
    num(ambient,0,1,'ambient');
    budget(shadeSteps,64,'shade steps');
    if(!vec(light)||Math.hypot(...light)<1e-12||typeof emissive!=='boolean')fail('invalid lighting');
    const L=I.normalize(point(light),Math.hypot(...light)),quant=Math.sin(normalAngle);
    return plan.facets.map(f=>{
      const spatial=grouping==='spatial';
      const group=typeof grouping==='function'?grouping(f):grouping==='facet'?f.id:
        xyz(I.facetGroup(point(spatial?f.center:f.normal),spatial?groupSize:quant,spatial)).join('/');
      if(!['string','number'].includes(typeof group)||!String(group).length||String(group).length>256||
        (typeof group==='number'&&!Number.isFinite(group)))fail('invalid group key');
      const key=String(group);
      const h=I.seedFor(Array.from({length:key.length},(_,i)=>key.charCodeAt(i)),seed);
      const base=typeof color==='function'?rgb(color(Object.freeze({...f,group:key}))):color??colors[h%colors.length];
      const tint=I.facetTint(point(f.normal),L,ambient,shadeSteps,emissive,variation,h,point(base));
      return {facet:f,group:key,tint,albedo:base};
    });
  }
  function toMesh(plan,options={}){
    const rows=paint(plan,{...options,emissive:true,variation:options.variation??0});
    const {first,slots}=I.facetPalette(rows.map(r=>r.tint));
    if(first.length>65535)fail('material budget exceeded');
    const mats=first.map(i=>({name:rows[i].group,rgb:xyz(rows[i].tint).map(n=>I.channel(n))}));
    if(!mats.length)mats.push({name:'empty',rgb:[0,0,0]});
    return make(plan.vertices.flat(),rows.flatMap(row=>row.facet.indices),null,slots,mats);
  }
  function draw(builder,mesh,options){
    const {pos,tri}=mesh;
    if(pos.length>300000||tri.length>150000)fail('mesh budget exceeded');
    const triples=a=>Array.from({length:a.length/3},(_,i)=>Array.from(a.subarray(i*3,i*3+3)));
    return drawPlan(builder,compile(triples(pos),triples(tri)),options);
  }
  function drawPlan(builder,plan,options){
    const rows=paint(plan,options),opacity=num(options.opacity??1,.001,4,'opacity');
    const triangle=load('KIT.surfacePatches.triangle');
    for(const {facet:f,tint,albedo} of rows){
      triangle(builder,f.indices.map(i=>plan.vertices[i]),{normal:f.normal,color:xyz(tint),
        albedo:albedo.map(n=>I.channel(n)),opacity,target:{entity:options.object??'facets',surface:f.id},
        animation:{...options.animation,em:options.emissive===true},object:options.object??'facets',
        material:options.material??'faceted-surface',finish:options.finish,light:options.light});
    }
  }
  return {compile,toMesh,draw,drawPlan};
}
