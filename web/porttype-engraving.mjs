import {point,xyz} from './geometry-values.mjs';

export function engraving(I,{styles},print){
  const prepared=new WeakSet(),objects=new WeakMap(),mapsBySpec=new WeakMap(),geometryCache=new Map();
  const tones=8;

  const range = (n, min, max) => Number.isFinite(n) && I.within(n,min,max);

  function brushSettings(value) {
    if (value === undefined || value === false) return undefined;
    if (value === true) value = {};
    if (!value || Object.getPrototypeOf(value) !== Object.prototype ||
        Object.keys(value).some(key => !['direction', 'axis', 'probe', 'width', 'groupScale', 'groupContrast', 'detailPixels'].includes(key)))
      throw new TypeError('Brushwork: invalid settings');
    const {
      direction = 'curvature', axis = [0, 1, 0], probe, width = .29,
      groupScale = 3.5, groupContrast = .4, detailPixels = [.65, 2]
    } = value;
    if (!['curvature', 'contour', 'axis'].includes(direction))
      throw new TypeError('Brushwork: direction must be curvature, contour or axis');
    if(!(Array.isArray(axis)||ArrayBuffer.isView(axis))||axis.length!==3)
      throw new TypeError('Surface brush: invalid axis');
    if(!Array.from(axis).every(x=>range(x,-1e6,1e6)))throw new RangeError('Surface brush: invalid axis');
    const l=I.length3(point(axis));
    if(l<=1e-10)throw new RangeError('Surface brush: axis must be nonzero');
    if(probe!==undefined&&!range(probe,1e-5,1000))throw new RangeError('Surface brush: invalid probe');
    const flow={axis:Object.freeze(xyz(I.normalize(point(axis),l)))};
    if (!range(width, .08, .58) || !range(groupScale, 1.5, 16) || !range(groupContrast, 0, 1) ||
        !Array.isArray(detailPixels) || detailPixels.length !== 2 ||
        !Array.from(detailPixels).every(n => range(n, 0, 16)) || detailPixels[0] >= detailPixels[1])
      throw new RangeError('Brushwork: invalid width, groupScale, groupContrast or detailPixels');
    return Object.freeze({ direction, axis: flow.axis, ...(probe !== undefined && { probe }),
      width, groupScale, groupContrast, detailPixels: Object.freeze(detailPixels.slice()) });
  }

  const num = (n, a, b, key) => {
    if (!Number.isFinite(n) || !I.within(n,a,b)) throw new RangeError('Engraving: invalid ' + key);
    return n;
  };
  const readVector = (v, key) => {
    if (!(Array.isArray(v) || ArrayBuffer.isView(v)) || v.length !== 3)
      throw new TypeError('Engraving: invalid ' + key);
    return Array.from(v, n => num(n, -1e6, 1e6, key));
  };
  const unit = v => {
    const l = I.length3(point(v));
    if (l < 1e-8) throw new RangeError('Engraving: axis must be nonzero');
    return xyz(I.normalize(point(v),l));
  };
  const color = (v, key) => {
    if (typeof v === 'string' && /^#[\da-f]{6}$/i.test(v))
      return [1, 3, 5].map(i => I.divide(parseInt(v.slice(i, i + 2), 16),255));
    const a = readVector(v, key);
    a.forEach(n => num(n, 0, 1, key));
    return a;
  };
  function prepare(value) {
    if (value === undefined || value === false) return null;
    if (prepared.has(value)) return value;
    if (value && typeof value === 'object' && objects.has(value)) return objects.get(value);
    const input = value;
    if (value === true) value = {};
    if (typeof value === 'string') value = { style: value };
    const keys = [
      'style',
      'projection',
      'scale',
      'origin',
      'along',
      'across',
      'radius',
      'ink',
      'paper',
      'strength',
      'density',
      'contrast',
      'bias',
      'ambient',
      'tone',
      'strokeWidth',
      'jitter',
      'seed',
      'resolution',
      'lodBias',
      'screenPrint',
      'brushwork'
    ];
    if (!value || Object.getPrototypeOf(value) !== Object.prototype || Object.keys(value).some(k => !keys.includes(k)))
      throw new TypeError('Engraving: invalid settings');
    const {
      style = 'engraving',
      projection = 'triplanar',
      scale = 0.65,
      origin = [0, 0, 0],
      along = [1, 0, 0],
      across = [0, 1, 0],
      radius = 1,
      ink = '#15263b',
      paper = '#f0dbb2',
      strength = 1,
      density = 1,
      contrast = 1,
      bias = 0,
      ambient = 0.16,
      tone = 'normal',
      strokeWidth = 1.15,
      jitter = 0.08,
      seed = 1,
      resolution = 64,
      lodBias = 0
    } = value;
    if (
      !styles.includes(style) ||
      !['plane', 'cylinder', 'sphere', 'triplanar'].includes(projection) ||
      !['normal', 'luminance', 'hybrid'].includes(tone)
    )
      throw new TypeError('Engraving: unknown style, projection or tone source');
    num(scale, 0.001, 1000, 'scale');
    num(radius, 0.001, 1000, 'radius');
    num(strength, 0, 1, 'strength');
    num(density, 0.05, 4, 'density');
    num(contrast, 0.1, 4, 'contrast');
    num(bias, -1, 1, 'bias');
    num(ambient, 0, 1, 'ambient');
    num(strokeWidth, 0.35, 3, 'strokeWidth');
    num(jitter, 0, 0.3, 'jitter');
    num(seed, 0, 4294967295, 'seed');
    num(lodBias, -3, 3, 'lodBias');
    if (!Number.isInteger(seed) || ![32, 64, 128].includes(resolution))
      throw new RangeError('Engraving: seed must be uint32; resolution must be 32, 64 or 128');
    const u = unit(readVector(along, 'along')),
      a = readVector(across, 'across'),
      v = unit(xyz(I.orthogonal(point(a),point(u))));
    const brushwork = brushSettings(value.brushwork);
    if (brushwork && value.screenPrint !== undefined && value.screenPrint !== false)
      throw new TypeError('Engraving: choose brushwork or screenPrint for a chart');
    const p = Object.freeze({
      style,
      projection,
      scale,
      origin: Object.freeze(readVector(origin, 'origin')),
      along: Object.freeze(u),
      across: Object.freeze(v),
      radius,
      ink: Object.freeze(color(ink, 'ink')),
      paper: Object.freeze(color(paper, 'paper')),
      strength,
      density,
      contrast,
      bias,
      ambient,
      tone,
      strokeWidth,
      jitter,
      seed,
      resolution,
      lodBias,
      ...(brushwork && { brushwork }),
      ...(value.screenPrint !== undefined &&
        value.screenPrint !== false && { screenPrint: print.prepare(value.screenPrint) })
    });
    prepared.add(p);
    if (input && typeof input === 'object') objects.set(input, p);
    return p;
  }
  function direction(v,key){return point(unit(readVector(v,key)));}
  function light(value){return xyz(direction(value,'light'));}
  function coordinates(p,position){
    const q=position.map((v,i)=>I.delta(v,p.origin[i]));
    const mode=['plane','cylinder','sphere'].indexOf(p.projection);
    if(mode<0)return q;
    const {x,y}=I.project(point(q),point(p.along),point(p.across),p.radius??1,mode);
    return [x,y];
  }
  function darkness(p,v){return I.darkness(v,p.contrast,p.bias,p.density);}
  function maps(definition) {
    const p = prepare(definition);
    if (!p) throw new TypeError('Engraving: maps need enabled settings');
    if (mapsBySpec.has(p)) return mapsBySpec.get(p);
    const key = JSON.stringify([p.style, p.strokeWidth, p.jitter, p.seed, p.resolution]);
    if (geometryCache.has(key)) {
      const out = geometryCache.get(key);
      mapsBySpec.set(p, out);
      return out;
    }
    const levels = [];
    let total = 0;
    for (let mip = 0; mip < 3; mip++) {
      const size = p.resolution >> mip,
        N = size >> 2,
        data = new Float32Array(size * size * tones),
        means = new Float32Array(tones);
      const coord=Array.from({length:size},(_,i)=>I.mapCoord(i,size));
      const wood=p.style==='woodcut',dots=p.style==='stippling',area=size*size;
      const phases=dots?null:coord.map(v=>coord.map(u=>I.hatchPhase(u,v,wood,p.jitter,p.seed)));
      for(let t=1;t<tones-1;t++){
        const tone=I.divide(t,tones-1),dark=wood?I.delta(1,tone):tone;
        const marks=dots?Array.from({length:N*N},(_,i)=>I.dotMark(i,p.seed,p.strokeWidth,dark)).filter(d=>d.z):null;
        const families=dots?null:[0,1,2].map(f=>p.style==='hatching'&&f?[]:
          Array.from({length:N},(_,i)=>I.lineMark(i,N,f,p.seed,p.jitter,p.strokeWidth,dark)).filter(l=>l.z));
        for(let y=0;y<size;y++){
          // Keep the list crossing the Ink ABI bounded to marks touching this scanline.
          const row=dots?marks.filter(d=>I.touchesRow(d,coord[y],size)):null;
          for(let x=0;x<size;x++){
            const a=dots?I.dotPixel(row,coord[x],coord[y],size):I.hatchPixel(...families,phases[y][x],size,wood);
            data[t*area+y*size+x]=a;
            means[t]=I.add(means[t],I.divide(a,area));
          }
        }
      }
      data.fill(1,7*area);
      means[7]=1;
      levels.push(Object.freeze({ size, data, means, offset: total }));
      total += data.length;
    }
    const packed = new Float32Array(total);
    for (const level of levels) {
      const n = level.size,
        area = n * n;
      for (let tone = 0; tone < tones; tone++)
        for (let i = 0; i < area; i++)
          packed[level.offset + Math.floor(tone / 4) * area * 4 + i * 4 + (tone % 4)] = level.data[tone * area + i];
    }
    const out = Object.freeze({ tones, levels: Object.freeze(levels), data: packed, bytes: packed.byteLength, key });
    if (geometryCache.size >= 16) geometryCache.delete(geometryCache.keys().next().value);
    geometryCache.set(key, out);
    mapsBySpec.set(p, out);
    return out;
  }
  function sample(definition,u,v,value,footprint=0){
    const p=prepare(definition);
    if(!p)return 0;
    if(![u,v,value,footprint].every(Number.isFinite))throw new TypeError('Engraving: sample must be finite');
    if(footprint<0)throw new RangeError('Engraving: footprint must be nonnegative');
    const {levels}=maps(p),tones=I.tones(darkness(p,value));
    const lod=I.mip(footprint,p.resolution,p.scale,p.lodBias);
    function read(i){
      const {size,data}=levels[i],x=I.texel(u,p.scale,size),y=I.texel(v,p.scale,size);
      const at=(t,a,b)=>data[I.index(t,size,a,b)];
      const layer=t=>I.bilinear(at(t,x.x,y.x),at(t,x.y,y.x),at(t,x.x,y.y),at(t,x.y,y.y),x.z,y.z);
      return I.mix(layer(tones.x),layer(tones.y),tones.z);
    }
    const means=levels[2].means;
    return I.filtered(lod,read(lod.x),read(lod.y),I.mix(means[tones.x],means[tones.y],tones.z));
  }
  function shade(definition,position,normal,rgb,options={}){
    const {light=[-0.45,0.8,0.55],visibility=1,footprint=0,restNormal=normal,screen}=options;
    const p=prepare(definition);
    if(!p)return rgb;
    const nd=I.facing(direction(normal,'normal'),direction(light,'light'));
    const lit=I.delta(1,I.clamp(I.lighting(p.ambient,nd,I.clamp(visibility))));
    const tone=I.tone(lit,point(rgb),p.tone==='normal'?0:p.tone==='luminance'?1:2);
    if(p.brushwork){
      const {artScale=1,restTangent}=options,b=p.brushwork;
      const q=point(position.map((v,i)=>I.divide(I.delta(v,p.origin[i]),p.scale)));
      const base=I.brushBase(q,p.scale,I.product(footprint,artScale),b.groupScale,b.groupContrast,p.seed,
        ...b.detailPixels,b.width,darkness(p,tone));
      let ink=I.clamp(base.x);
      if(base.y){
        const normalized=v=>point(v.map(x=>I.divide(x,I.length3(point(v)))));
        const n=normalized(restNormal);
        const tangent=restTangent?normalized(restTangent):I.brushTangent(point(b.axis),n,b.direction==='contour');
        ink=I.brushDetail(q,tangent,n,b.width,p.seed,base);
      }
      return rgb.map((v,i)=>I.mix(v,I.mix(p.paper[i],p.ink[i],ink),p.strength));
    }
    const uv=coordinates(p,position);
    function triplanar(visit){
      const w=restNormal.map(n=>I.weight(n)),sum=w.reduce((a,b)=>I.add(a,b),0)||1;
      for(let i=0;i<3;i++){
        const ratio=I.divide(w[i],sum);
        if(ratio>0.001)visit(uv[(i+1)%3],uv[(i+2)%3],ratio,w[i],sum);
      }
    }
    if(p.screenPrint){
      if(!p.screenPrint.strength)return rgb;
      const render=(u,v)=>print.shade(p.screenPrint,[u,v],rgb.map(x=>I.clamp(x)),
        {footprint,screen,light:I.delta(1,lit)});
      if(p.screenPrint.space==='screen'||p.projection!=='triplanar')return render(uv[0],uv[1]);
      const out=[0,0,0];
      triplanar((u,v,ratio,w,sum)=>render(u,v).forEach((c,i)=>{out[i]=I.add(out[i],I.divide(I.product(c,w),sum));}));
      return out;
    }
    let ink=0;
    if(p.projection==='triplanar'){
      triplanar((u,v,ratio)=>{ink=I.add(ink,I.product(ratio,sample(p,u,v,tone,footprint)));});
    }else ink=sample(p,uv[0],uv[1],tone,footprint);
    return rgb.map((v,i)=>I.mix(v,I.mix(p.paper[i],p.ink[i],ink),p.strength));
  }
  return {prepare,maps,light,coordinates,sample,shade};
}
