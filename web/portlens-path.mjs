import {point} from './geometry-values.mjs';
import {host} from './portlens-headless.mjs';

export function renderer(I,H,load,raster){
  // Dynamic clocks and posed buffers must be prepared exactly once by the host.
  function render(world,o,preparedPalettes){
    if(o?.assetArtRules){
      world={...world,look:load('KIT.pixelArtRules.applyLook')(world.look,o.assetArtRules)};
      o={...o,assetArtRules:undefined};
    }
    if(world.gltfParts && o?.raw===undefined) o={...o,raw:true};
    if(world.anim?.bones && (!world.rest || world.rest===world.data) ||
        (o?.timeDomains??world.timeDomains) || o?.take!==undefined || o===null)
      return raster(world,o,preparedPalettes);
    const contract=load('KIT.renderContract');
    const options=contract.options(world,o);
    if(options.curveMode!==undefined && options.curveMode!=='splats' && options.curveMode!=='curves')
      throw new RangeError('curveMode expects splats or curves');
    // Preserve strict validation and any host-private render scopes.
    if(options.strictContract) return raster(world,options,preparedPalettes);
    const capture=options.captureCompatibility===true;
    if(capture) delete options.captureCompatibility;
    const compatibility=capture && contract.review(world,options);
    const guides=I.guides(!!options.cameraGuides,!!options.samples,!!options.captureCoverage,
      options.objectMattes!==undefined,(options.shutter??world.look?.shutter)!==undefined,
      (options.deepComposite??world.look?.deepComposite)!==undefined);
    let frame;
    if(guides){
      const cameraStaging=(options.cameraStaging??world.look?.cameraStaging)||true;
      frame=load('KIT.cameraStaging.overlay')(raster(world,{...options,cameraGuides:false,cameraStaging},preparedPalettes));
    }else frame=raster(world,options,preparedPalettes);
    return capture?{...frame,compatibility}:frame;
  }

  const integer = (n,a,b)=>Number.isSafeInteger(n) && n>=a && n<=b;
  const number = (n,a,b)=>Number.isFinite(n) && n>=a && n<=b;

  function settings(value, frames=1) {
    const {width=176,height=128,samples=32,bounces=1,epsilon=.001,steps=144,seed=1,exposure=1,posed=true}=value;
    if (![width,height,samples,frames].every(Number.isSafeInteger) || !H.traceBudget(width,height,samples,frames))
      throw new RangeError('Path ink needs an 8–512 pixel native grid, 4–256 even samples, and at most 12 million primary samples');
    if (!integer(bounces,0,6) || !number(epsilon,.0001,.02) || !integer(steps,32,512) ||
        !integer(seed,0,0xffffffff) || !number(exposure,.05,8) || typeof posed!=='boolean')
      throw new RangeError('Invalid path ink trace settings');
    return {width,height,samples,bounces,epsilon,steps,seed,exposure,posed};
  }

  function renderPathInk(world,options={},traceSettings={}) {
    const KIT=load('KIT'),CameraLens=load('CameraLens'),CameraStaging=KIT.cameraStaging,
      CameraImpulses=load('CameraImpulses'),ArtStability=load('ArtStability'),RenderContract=KIT.renderContract;
    const plan=settings(traceSettings);
    const {width,height,posed}=plan;
    const look=world.look ?? {};
    options=RenderContract.options(world,options,KIT.timeDomains.frame);
    const staging=CameraStaging.prepare(options.cameraStaging ?? look.cameraStaging);
    const lens=CameraLens.frame(world,options,width,height,{orbit:staging?.orbit,impulse:CameraImpulses.frame});
    const view=CameraLens.artView(lens,height,ArtStability.prepare(look.stable,options.stable,options.ditherSpaceOverride));
    const camera={width,height,view,eye:CameraLens.fromView(view).eye,
      ortho:lens.ortho,tangent:H.tangent(lens.tangent,!!lens.ortho,lens.dist),clipNear:lens.clipNear,clipFar:lens.clipFar};
    if (posed && world.anim?.bones) {
      const rest=world.rest ?? world.data;
      const source=KIT.viewPoses.forWorld(world);
      if (source?.active) world=KIT.viewPoses.frame(world,{...lens.pose,ortho:lens.ortho},
        {enabled:options.viewPoses!==false,headless:true});
      if (!world.rest) world={...world,rest};
    }
    return {...trace(world,options,camera,{...plan,pathInk:options.pathInk ?? look.pathInk}),px:1};
  }

  function trace(world, options, camera, settings) {
    const {transportFor}=host('sdf-path-trace'),CameraLens=load('CameraLens');
    const { samples, seed, exposure } = settings;
    const { intersect, rows, stats, support, environment, sky, background, path } = transportFor(world,options,camera,settings);
    const { width:w, height:h, view, eye, ortho, tangent, clipNear, clipFar } = camera;
    const rayAt = CameraLens.rays(view,eye,w,h,I.focal(h,tangent),ortho);
    const skyRay = ortho && sky && CameraLens.rays(view,eye,w,h,I.skyFocal(h,sky.orthoFov),false);
    const stylized=Boolean(settings.pathInk);
    const probeRayAt=stylized && CameraLens.rays(view,eye,w,h,I.focal(h,tangent),ortho);
    const reflection=stylized && new Uint8Array(w*h*3);
    const inkCoverage=stylized && {camera:new Uint8Array(w*h),reflection:new Uint8Array(w*h),
      transmission:new Uint8Array(w*h),lines:new Uint8Array(w*h)};
    const sumReflection=stylized ? new Float64Array(3) : undefined, ruleSamples=new Map();
    const rgb = new Uint8Array(w*h*3), indirect = new Uint8Array(rgb.length), transmission = new Uint8Array(rgb.length);
    const depth = new Float32Array(w*h).fill(Infinity), normals = new Float32Array(rgb.length);
    const coverage = new Float32Array(w*h), sampling = new Float32Array(w*h), spacing = new Float32Array(w*h);
    const even = new Float64Array(3), odd = new Float64Array(3), sumIndirect = new Float64Array(3), sumThrough = new Float64Array(3);
    const transport={indirectPixels:0,transmissionPixels:0};
    if (stylized) Object.assign(transport,{reflectionPixels:0,inkReflectionPixels:0,inkTransmissionPixels:0,inkLinePixels:0});
    function random(seed){
      let state=seed>>>0;
      return ()=>I.random(state=I.next(state));
    }
    const half = samples/2, shuffle = random(seed ^ 0x62c8f57d);
    // Each half independently jitters across the same 2D Latin hypercube.
    const strata = Array.from({length:half},(_,i)=>i);
    for (let i=half-1;i>0;i--) {
      const j = Math.floor(shuffle()*(i+1));
      [strata[i],strata[j]] = [strata[j],strata[i]];
    }

    for (let y=0,p=0;y<h;y++) for (let x=0;x<w;x++,p++) {
      const ry = h-y-1, j = p*3;
      const center = rayAt(x+.5,ry+.5);
      const hit = intersect(center.origin,center.direction,clipNear/center.axial,clipFar/center.axial);
      if (hit) {
        depth[p] = hit.t*center.axial;
        normals.set(hit.normal,j);
        spacing[p] = support(hit);
      }
      even.fill(0); odd.fill(0); sumIndirect.fill(0); sumThrough.fill(0);
      sumReflection?.fill(0);
      const counts=stylized && {camera:0,reflection:0,transmission:0,lines:0};
      const onInk=stylized ? (rule,line)=>{
        counts[rule.via]++;
        if (line) counts.lines++;
        ruleSamples.set(rule.id,(ruleSamples.get(rule.id) ?? 0)+1);
      } : undefined;
      let hits = 0;
      for (let s=0;s<samples;s++) {
        const rng = random(I.sampleSeed(p,s,seed));
        const cell = s>>1, sx = I.jitter(x,cell,rng(),half), sy = I.jitter(ry,strata[cell],rng(),half);
        const ray=rayAt(sx,sy);
        const primary=sky ? environment(skyRay?.(sx,sy).direction ?? ray.direction) : background;
        if (path(ray,rng,s&1 ? odd : even,{clipNear,clipFar,primary,indirect:sumIndirect,transmission:sumThrough,
          reflection:sumReflection,onInk,footprint:probeRayAt && ((dx,dy)=>probeRayAt(sx+dx,sy+dy))})) hits++;
      }
      const pixel=I.pixel(point(even),point(odd),hits,samples,exposure);
      coverage[p]=pixel.coverage;
      sampling[p]=pixel.sampling;
      rgb.set(pixel.rgb,j);
      const bounce=I.light(point(sumIndirect),samples,exposure);
      const through=I.light(point(sumThrough),samples,exposure);
      indirect.set(bounce.rgb,j);
      transmission.set(through.rgb,j);
      if (bounce.lit) transport.indirectPixels++;
      if (through.lit) transport.transmissionPixels++;
      if (stylized) {
        for (const [kind,count] of Object.entries(counts)) inkCoverage[kind][p]=I.coverage(count,samples);
        const reflected=I.light(point(sumReflection),samples,exposure);
        reflection.set(reflected.rgb,j);
        if (reflected.lit) transport.reflectionPixels++;
        if (I.enough(counts.reflection,samples)) transport.inkReflectionPixels++;
        if (I.enough(counts.transmission,samples)) transport.inkTransmissionPixels++;
        if (I.enough(counts.lines,samples)) transport.inkLinePixels++;
      }
    }
    return {w,h,rgb,indirect,transmission,coverage,depth,normals,sampling,spacing,rows,
      ...(stylized && {reflection,inkCoverage}),stats:{...stats,...transport,
        ...(stylized && {ruleSamples:Object.fromEntries(ruleSamples)})}};
  }

  return {render,renderPathInk};
}
