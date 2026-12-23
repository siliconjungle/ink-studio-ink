export function installLoft({ink,load,provide}){
  const I=ink('portfield_loft');
  const vector=({x,y,z})=>[x,y,z];
  function build(layout, spec, out, emitPrism) {
    const {
      sample,
      levels = [0, 1],
      step = Infinity,
      budget = 150000,
      planar = false,
      metadata = { surface: 'fitted-piece' }
    } = spec || {};
    if (
      !Array.isArray(layout?.cells) ||
      typeof sample !== 'function' ||
      !Array.isArray(levels) || levels.length !== 2 || !levels.every(Number.isFinite) || levels[1] <= levels[0] ||
      typeof step !== 'number' || !(step > 0) ||
      !Number.isSafeInteger(budget) || budget < 1 || budget > 1000000
    ) throw new Error('Surface cell lofts need a carrier, ordered levels and a bounded triangle budget');
    let emitted = 0;
    function pair(uv, key) {
      const points = levels.map(level => sample(uv, level, key));
      if (!points.every(p => Array.isArray(p) && p.length === 3 && p.every(Number.isFinite)))
        throw new Error('Surface cell carrier samples must be finite 3D points');
      return { uv, points };
    }
    for (const cell of layout.cells) {
      const meta = typeof metadata === 'function' ? metadata(cell.key) : metadata;
      for (const polygon of cell.fragments) {
        if(emitPrism&&(typeof planar==='function'?planar(cell.key,polygon):planar)){
          if(++emitted>budget)throw new RangeError('Surface cell prisms exceed their piece budget');
          emitPrism(cell.key,polygon.map(uv=>pair(uv,cell.key)),()=>true);
          continue;
        }
        const plan=I.plan(polygon,step===Infinity?0:step,budget-emitted,!!emitPrism);
        emitted+=plan.cost;
        if(emitted>budget){
          if(emitPrism)throw new RangeError('Surface cell prisms exceed their piece budget');
          throw new Error('Surface cell loft exceeds its triangle budget');
        }
        const {center,boundary,rings}=plan;
        const middle=pair(center,cell.key),shell=boundary.map(uv=>pair(uv,cell.key));
        const winding=I.winding(...middle.points,shell.map(v=>v.points[1]));
        if(winding===0)throw new Error('Surface cell carrier levels must enclose a volume');
        function emit(outer,inner,wall){
          const samples=wall?outer:outer.concat(inner??[middle]);
          const faces=I.faces(shell.length,!!inner,winding<0,!!emitPrism,wall);
          for(const {ids,levels} of faces){
            const vertices=ids.map(i=>samples[i]);
            if(emitPrism){
              emitPrism(cell.key,vertices,(a,b)=>outer===shell&&
                I.exterior(ids[vertices.indexOf(a)],ids[vertices.indexOf(b)],shell.length));
            }else{
              out.triangle(...vertices.map((v,i)=>v.points[levels[i]]),meta,vertices.map(v=>v.uv));
            }
          }
        }
        let inner=null;
        for(let ring=1;ring<=rings;ring++){
          const outer=ring===rings?shell:I.layer(center,boundary,ring,rings).map(uv=>pair(uv,cell.key));
          emit(outer,inner,false);
          inner=outer;
        }
        if(!emitPrism)emit(shell,null,true);
      }
    }
    return out;
  }
  function loft(layout,spec,out=load('KIT.procedural.geometry.builder')()){
    return build(layout,spec,out,null);
  }
  function prisms(layout,spec){
    const result=[];
    build(layout,spec,null,(key,vertices,exterior)=>{
      const lower=vertices.map(v=>v.points[0]),upper=vertices.map(v=>v.points[1]);
      const planes=load('KIT.procedural.geometry.heightPrismPlanes')({lower,upper}).map(plane=>{
        const i=plane.edge;
        return {...plane,exterior:plane.kind!=='side'||exterior(vertices[i],vertices[(i+1)%vertices.length])};
      });
      const bounds=I.bounds(lower.concat(upper));
      result.push({key,planes,bounds:{min:vector(bounds.min),max:vector(bounds.max)}});
    });
    return result;
  }
  provide('KIT.procedural.surfaceCells.loft',loft);
  provide('KIT.procedural.surfaceCells.prisms',prisms);
}
