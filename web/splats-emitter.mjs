import {point,xyz} from './geometry-values.mjs';

export function installEmitter({ink,provide,load},I,vector) {
  const number = (value, lo, hi) => Number.isFinite(value) && value >= lo && value <= hi;
  const scalar = (lo, hi, label, value) => {
    if (!number(value, lo, hi)) throw new RangeError(label + ' is out of range');
    return value;
  };

  function surfaceSource(world, { material, indices, eye, grazing = 1, minLuma = 0,
    lit = false, weight, attempts = 12 } = {}) {
    if (!world?.surfaceData || !world.surfaces ||
        (indices !== undefined && !Array.isArray(indices) && !ArrayBuffer.isView(indices)) ||
        (eye !== undefined && !vector(eye, 3) && typeof eye !== 'function') ||
        (weight !== undefined && typeof weight !== 'function') || !Number.isSafeInteger(attempts) || attempts < 1 || attempts > 128)
      throw new TypeError('A surface emitter needs baked surface normals and a bounded selector');
    scalar(0, 1, 'Grazing threshold', grazing);
    scalar(0, 1, 'Luminance threshold', minLuma);
    const SurfaceLook=load('SurfaceLook'),{STRIDE}=SurfaceLook;
    const candidates = [];
    const requested = indices ?? Array.from({ length: world.count }, (_, i) => i);
    for (const i of requested) {
      if (!Number.isSafeInteger(i) || i < 0 || i >= world.count)
        throw new RangeError('Surface source indices must belong to the world');
      const binding = world.surfaceData[i * STRIDE];
      if (binding && (material === undefined || material === binding || material === world.surfaces[binding - 1].settings.name))
        candidates.push(i);
    }
    if (!candidates.length) throw new RangeError('Surface emitter selected no splats');
    let prepared, lastTime;
    return (time, index, random) => {
      const camera = typeof eye === 'function' ? eye(time) : eye;
      if (lit && lastTime !== time) {
        const direction = world.surfaceLight && SurfaceLook.prepareLightTrack(world.surfaceLight)(time);
        prepared = world.surfaces.map(({ settings, light, facingRamp }) =>
          SurfaceLook.prepare(settings, world.pal, direction || light, world.surfaceEffects, { paletteRoles: world.paletteRoles, facingRamp }));
        lastTime = time;
      }
      for (let tryIndex = 0; tryIndex < attempts; tryIndex++) {
        const i = candidates[I.pick(random(),candidates.length)], q = i * 16, s = i * STRIDE;
        const data = world.data;
        if (data[q + 3] <= 0) continue;
        const pose=I.surface(point(data.subarray(q,q+3)),point(world.surfaceData.subarray(s+1,s+4)),
          data[q+11],data[q+13],time,!!camera,point(camera||[0,0,0]),grazing,data[q+7]);
        if(!pose.visible)continue;
        const position=xyz(pose.position),normal=xyz(pose.normal),view=camera?xyz(pose.view):normal;
        let rgb=xyz(pose.rgb);
        if (lit) {
          const surface = prepared[world.surfaceData[s] - 1], albedo = surface.paintsBase && world.materialAlbedo?.[i];
          const shade = SurfaceLook.shade(surface, {
            albedo: albedo ? load('RenderStages.unpack')(albedo-1) : undefined,
            position: Array.from(data.subarray(q, q + 3)), worldPosition: position,
            normal: Array.from(world.surfaceData.subarray(s + 1, s + 4)), view, time,
            visibility: world.surfaceData[s + 4]
          }, rgb);
          if (shade[3] <= 0) continue;
          rgb = shade.slice(0, 3);
        }
        const luma = I.luma(point(rgb));
        const hit = { position, normal, rgb, index: i, time, luma };
        if (luma < minLuma) continue;
        if (!weight) return hit;
        const probability = weight(hit);
        if (!Number.isFinite(probability)) throw new TypeError('Surface source weights must be finite');
        if (I.accepts(random(),probability)) return hit;
      }
      return null;
    };
  }


  function emitter(builder, { source, rate = 36, start = 0, end = Infinity, lifetime = [0.25, 0.55], size = 0.006,
    speed = 0.18, spread = 0.12, drift = [0, 0, 0], gravity = [0, 0, 0], density = 0.9,
    color, seed = 1 } = {}) {
    if (typeof source !== 'function' || !vector(drift, 3) || !vector(gravity, 3) ||
        !Number.isSafeInteger(seed) || !number(start, -1e6, 1e6) ||
        (!(number(end, -1e6, 1e6) || end === Infinity) || !(end > start)) ||
        !vector(lifetime, 2) || lifetime[0] <= 0 || lifetime[1] < lifetime[0])
      throw new TypeError('An emitter needs a source, lifetime, time range and finite motion');
    scalar(0.1, 4096, 'Emission rate', rate);
    scalar(1e-6, 100, 'Particle size', size);
    scalar(0, 1e3, 'Particle speed', speed);
    scalar(0, 1e3, 'Particle spread', spread);
    scalar(0, 8, 'Particle density', density);
    const capacity=ink('splats_fields').capacity(rate,lifetime[1]);
    if(capacity>4096)throw new RangeError('Emitter exceeds its live particle budget');
    const births=load('KIT.splatEffects.births');
    const first=builder.count();
    for(let i=0;i<capacity;i++)builder.iso(0,-99,0,.05,builder.P[0],0,{nd:true});
    const palette=builder.P.map(c=>I.packed(point(c)));
    let stage,drawing=false,previous=0;
    function render(time,write){
      for (const { serial, birth, age, phase, random } of births({ rate, start, end, lifetime, seed }, time)) {
        const hit = source(birth, serial, random);
        if (hit == null) continue;
        if (!vector(hit.position, 3) || (hit.normal !== undefined && !vector(hit.normal, 3)))
          throw new TypeError('Emitter sources return a finite position and optional normal');
        const normal = hit.normal || [0, 1, 0];
        const p=point(hit.position),axis=point(normal),jitter={x:random(),y:random(),z:random()};
        const motion={speed,spread,density,size,drift:point(drift),gravity:point(gravity)};
        const chosen=typeof color==='function'?color(hit,random):color;
        const particle=I.emit(motion,p,axis,jitter,age,phase,random());
        const rgb=chosen===undefined&&hit.rgb?hit.rgb:undefined;
        const slot=chosen??1;
        if(!xyz(particle.position).every(Number.isFinite))throw new Error('A streak needs two finite endpoints');
        if(rgb===undefined?!Number.isInteger(slot)||slot<0||slot>=palette.length:
            !(Array.isArray(rgb)||ArrayBuffer.isView(rgb))||rgb.length!==3||!Array.from(rgb).every(x=>number(x,0,1)))
          throw new Error('A stroke needs a positive width, a palette index and a nonnegative density');
        if(particle.density)write(I.row(particle,rgb===undefined?palette[slot]:I.rgb(point(rgb))));
      }
    }
    return {first,count:capacity,
      bind(st){
        if(stage)throw new Error('A frame splat system can only be attached once');
        if(first+capacity>st.N)throw new Error('Allocate frame splats before finishing the world');
        stage=st;
        (st.W.effectParticles||=[]).push({first,count:capacity});
      },
      update(dt,time,st){
        if(!stage||st!==stage)throw new Error('Attach the frame splat system to a stage before drawing');
        if(drawing)throw new Error('A frame splat system cannot draw recursively');
        drawing=true;
        let used=0;
        function upload(i,row){
          if(st.physicsOwned?.[i])return;
          const q=i*16;
          if(row)st.D.set(row,q);
          else {st.D[q+1]=-99;st.D[q+3]=0;}
          if(st.base){
            st.base[q+3]=row?.[3]??0;
            if(row)st.base[q+7]=row[7];
          }
          st.rows[i>>9]=1;
        }
        try {
          render(time,row=>{if(used<capacity)upload(first+used++,row);});
        } finally {
          for(let i=used;i<previous;i++)upload(first+i);
          previous=used;
          drawing=false;
        }
      }
    };
  }
  provide('KIT.splatEffects.emitter',emitter);
  // Lit sampling still calls SurfaceLook for the scene's authored shader.
  provide('KIT.splatEffects.surfaceSource',surfaceSource,{partial:true});
}
