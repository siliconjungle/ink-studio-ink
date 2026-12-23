export function installWorld({ink:kernel,provide,load},{view}){
  const I=kernel('portpixel_world'),K=kernel('portpixel_raised');
  const finite=Number.isFinite,int=(v,a,b)=>Number.isSafeInteger(v)&&K.range(v,a,b),fraction=K.fraction;
  const record=value=>value!=null&&typeof value==='object'&&[Object.prototype,null].includes(Object.getPrototypeOf(value));
  const rgba=source=>load('KIT.procedural.raster.rgba')(source);
  // Validate and copy the dynamic JSON projection at the host boundary
  // using the same accepted prototypes and paths as Studio p00-procedural.
  function json(value, path) {
    path = path || '$';
    if (value === null || typeof value === 'string' || typeof value === 'boolean') return value;
    if (typeof value === 'number' && Number.isFinite(value)) return value;
    if (Array.isArray(value)) return Array.from(value, (v, i) => json(v, path + '[' + i + ']'));
    if (
      value &&
      typeof value === 'object' &&
      (Object.getPrototypeOf(value) === Object.prototype || Object.getPrototypeOf(value) === null)
    ) {
      const out = {};
      for (const key of Object.keys(value)) {
        if (['__proto__', 'prototype', 'constructor'].includes(key)) throw new Error(path + ': unsafe key ' + key);
        out[key] = json(value[key], path + '.' + key);
      }
      return out;
    }
    throw new Error(path + ': expected finite JSON data');
  }
  const list=value=>Array.isArray(value) || ArrayBuffer.isView(value);
  function flatten(value,tuple,limit) {
    if (!list(value) || !value.length || value.length>limit) throw new RangeError('Invalid projected mesh buffer');
    const flat=Array.isArray(value[0]) || ArrayBuffer.isView(value[0]) ? value.flatMap(row=>{
      if (!list(row) || row.length!==tuple) throw new TypeError('Mesh projection needs XYZ vertices, UV pairs and triangles');
      return Array.from(row);
    }) : value;
    if (flat.length>limit || flat.length%tuple || !Array.from(flat).every(finite))
      throw new RangeError('Invalid projected mesh coordinates or indices');
    return flat;
  }

  function surface(source,mesh,{alphaThreshold=128,sampling,projection}={}) {
    view(source);
    if (!int(alphaThreshold,1,255)) throw new RangeError('Mesh projection alpha threshold must be in [1,255]');
    const geometry={
      points:flatten(mesh?.points ?? mesh?.positions ?? mesh?.pos,3,196608),
      uvs:flatten(mesh?.uvs,2,131072),
      triangles:flatten(mesh?.triangles ?? mesh?.indices ?? mesh?.faces ?? mesh?.tri,3,600000)
    };
    const {width,height,data}=rgba(source), atlas=load('SpriteSurface.make')(width,height);
    const packed=new Int32Array(width*height);
    for(let p=0;p<packed.length;p+=8192)
      packed.set(I.atlas(Array.from(data.subarray(4*p,4*(p+8192))),alphaThreshold),p);
    atlas.mesh(geometry,width,height,(x,y)=>{
      const value=packed[y*width+x];
      return value<0?undefined:value;
    }, { sampling, projection });
    const value=atlas.finish();
    if (!value.vertices.every(finite)) throw new RangeError('Projected vertices exceed finite geometry storage');
    return value;
  }

  function project(source,{projection={},space='rest',scale=1,wrap=false,strength=1,stage='material',ink=false}={}) {
    view(source);
    if (!['rest','world'].includes(space) || !['material','lit'].includes(stage) ||
        !finite(scale) || scale<=0 || !fraction(strength) || typeof wrap!=='boolean' || typeof ink!=='boolean' ||
        !record(projection))
      throw new TypeError('Invalid projected raster layer settings');
    if (source.width*source.height>2**20) throw new RangeError('Projected raster exceeds the material pixel budget');
    load('SplatEffects.project')(projection);
    const {width,height,data}=rgba(source);
    return {...I.material(space,scale,strength,stage,ink),projection:json(projection),
      raster:{width,height,channels:4,wrap,frames:[Array.from(data)]}};
  }

  const prefix='KIT.procedural.rasterWarp.';
  provide(prefix+'surface',surface,{partial:true});
  provide(prefix+'operations.warp%2Esurface.run',({source,mesh,options})=>({value:surface(source,mesh,options)}),{partial:true});
  provide(prefix+'project',project);
  provide(prefix+'operations.warp%2Eproject.run',({source,options})=>({value:project(source,options)}));
}
