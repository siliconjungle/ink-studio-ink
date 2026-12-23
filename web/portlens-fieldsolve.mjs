// The optional scratch Map is observable. Refresh its existing typed arrays
// in place, including the unused zeroed root, on every solve.
export function lightFields(I,B){
  function allocate({span:length,stride,count,angle}){
    const array=()=>new Float32Array(count);
    return {length,stride,angle:Float64Array.from(angle),east:array(),west:array(),through:array(),right:array(),left:array()};
  }
  function solve(mask,n,work){
    if(!Number.isInteger(n)||mask.length!==n*n||n<2||n>128||n&(n-1))
      throw Error('Invalid light grid');
    const cached=work?.get(n);
    const levels=cached?cached.map(layer=>({span:layer.length,stride:layer.stride,count:layer.east.length,
      angle:Array.from(layer.angle)})):I.pyramid(n).reverse();
    const buffers=cached??(work&&levels.map(allocate));
    if(work&&!cached)work.set(n,buffers);
    const solved=I.solve(Array.from(mask,Number),n,levels,!!buffers);
    if(buffers)buffers.forEach((layer,i)=>{
      const beams=solved.rays[i],flux=solved.flux[buffers.length-2-i];
      for(const k of ['east','west','through']){
        if(!beams)layer[k].fill(0);
        else for(let j=0;j<beams.length;j++)layer[k][j]=beams[j][k];
      }
      for(const k of ['left','right']){
        if(!flux)layer[k].fill(0);
        else for(let j=0;j<flux.length;j++)layer[k][j]=flux[j][k];
      }
    });
    return Float32Array.from(solved.out);
  }
  function positive(value,name){
    if(!Number.isFinite(value)||value<=0)throw new RangeError(name+' must be finite and positive');
  }
  function bank({n,step,patches,blockers=[],reach:range=6,decay=.43}){
    positive(step,'Cell spacing');positive(range,'Shore reach');
    if(!Number.isInteger(n)||n<1||!Number.isFinite(decay)||decay<0)
      throw new RangeError('Invalid bank grid or attenuation');
    if(!Number.isSafeInteger(B.reach(range,step)))throw new RangeError('Bank reach exceeds the sample grid');
    return patches.map(source=>{
      if(!source.length)throw new RangeError('An emitting patch needs at least one cell');
      const cells=Array.from(source);
      for(const k of cells)if(!Number.isInteger(k)||k<0||k>=n*n)throw new RangeError('Emitting cell outside the grid');
      const blocks=Array.from(blockers,([x,z,u,v,radius])=>({x,z,u,v,radius}));
      const result=B.bank(cells,n,step,range,decay,blocks);
      return {...result,light:Uint8Array.from(result.light)};
    });
  }
  function bake({ step, sources = [], blockers = [], painted }) {
    positive(step, 'Light sampling step');
    // A capsule from (x,z) to (u,v) only casts into bands it overlaps.
    for (const q of blockers) {
      if (![q.x, q.z, q.u, q.v, q.r, q.base, q.top].every(Number.isFinite) || q.r < 0 || q.base > q.top)
        throw new RangeError('Invalid light blocker');
    }
    const fields=[],empty={n:0,scale:1,level:0,rise:0,ground:[],match:[]};
    function project(source,box,terrain=empty){
      const { reach, y, index, colour } = source;
      positive(reach, 'Light reach');
      if (!Number.isFinite(y) || !colour || colour.length !== 3 || !colour.every(v => Number.isFinite(v) && v >= 0))
        throw new TypeError('A light needs a height and RGB colour');
      const lamp={x:source.x??0,z:source.z??0,y,radius:source.radius??0,reach,step,area:terrain!==empty};
      const layout=B.layout(lamp,box);
      if(layout.invalid)throw new RangeError('Light reach too large for the sampling step');
      const {a,b,xMax,zMax}=layout;
      if(![a,b,xMax,zMax].every(Number.isSafeInteger))throw new RangeError('Invalid light grid bounds');
      for(const {x,z,width,height,light} of B.project(layout,lamp,terrain,blockers))
        fields.push({index,x,z,width,height,colour,y,light:Uint8Array.from(light)});
    }
    for (const source of sources) {
      if (!Number.isFinite(source.x) || !Number.isFinite(source.z))
        throw new TypeError('A source needs finite x and z');
      positive(source.radius, 'Light radius');
      project(source,B.center(source.x,source.z,step));
    }
    if (painted) {
      const { n, cell, materials, paint, ground } = painted;
      positive(cell, 'Terrain cell spacing');
      if (!Number.isInteger(n) || n < 1 || !(n % 2) || paint?.length !== n * n || ground?.length !== n * n)
        throw new RangeError('Painted surfaces need matching odd square grids');
      const scale=B.scale(cell,step);
      positive(scale, 'Paint spacing in samples');
      for (const s of materials) {
        if (!Number.isFinite(s.rise) || s.rise < 0) throw new RangeError('Invalid surface height tolerance');
        const terrain={n,scale,level:0,rise:s.rise,ground:Array.from(ground),match:Array.from(paint,v=>v===s.material)};
        for(const {level,y,box} of B.pools(terrain))
          project({...s,y},box,{...terrain,level});
      }
    }
    return fields;
  }
  return {solve,bank,bake};
}
