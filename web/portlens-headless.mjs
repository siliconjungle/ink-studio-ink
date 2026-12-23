import {axes,point} from './geometry-values.mjs';

// Only load the pinned Node renderer's private capture symbols and host services on demand.
let requireHost;
export function host(name) {
  requireHost ??= globalThis.process.getBuiltinModule('module').createRequire(import.meta.url);
  return requireHost('ink-studio/cli/'+name+'.js');
}

export function headless(I,C,load) {
  const noSelection = () => false;
  const outline = [103, 219, 238];
  function projector({view:m,width,height,focal,ortho,clipNear,clipFar}) {
    const matrix=axes([m[0],m[4],m[8],m[1],m[5],m[9],m[2],m[6],m[10]]);
    const offset=point([m[12],m[13],m[14]]);
    return at=>I.project(point(at),matrix,offset,width,height,focal,!!ortho,clipNear,clipFar);
  }

  function markers(frame, projection, world, rows) {
    if (!projection) return [];
    const notes = [];
    for (const row of rows) {
      const part = row.part, rig = world.lab?.rig;
      const at = part && rig?.has(part) ? rig.at(part, row.point) : row.point;
      const center = projection(at);
      if (!center.length) continue;
      const pixels=I.cross(...center,frame.w,frame.h);
      if (!pixels.length) continue;
      for(let i=0;i<pixels.length;i+=2)
        frame.rgb.set(pixels[i+1] ? [246,249,232] : outline,pixels[i]);
      notes.push({ key: row.key, at, pixel: center });
    }
    return notes;
  }

  function renderAssemblyReview(editor, preset, view = {}) {
    const {pose}=host('diarama-pose'),{cameraCapture}=host('render'),render=load('studio.render');
    const { world, review, time } = editor.buildAssemblyReview(preset, { time: view.t });
    const { report, scoped, visible, reveal, hasReveal, studio } = review;
    const w = view.w ?? 320, h = view.h ?? 240;
    if (![w, h].every(n => Number.isSafeInteger(n) && n >= 16 && n <= 1024))
      throw new RangeError('An assembly review needs image dimensions from 16 to 1024');
    pose(world, time, { kit: load('studio.load')(), maxSteps: 7200 });

    const selectedLights = report.items.filter(row => row.kind === 'light' && row.revealThrough && Array.isArray(row.point));
    let projection;
    const options = { ...view, w, h, t: time, px: 1, transparent: false,
      renderGrid: false, renderGraph: false, composite: false, inspection: false, shutter: false,
      cameraGuides: false, depthOfField: false,
      ...(scoped || studio ? { reflections: false, reflectionProbes: false, water: false } : {}),
      ...(studio ? { atmosphere: false, liveSun: false, raw: true, bounceProbes: false,
        relighting: false, colorGrade: false, clouds: false } : {})
    };
    const base = render(world, { ...options, ...(selectedLights.length && cameraCapture(null, (camera, sample) => {
      if (camera.width === w && camera.height === h)
        projection = projector({ ...camera, focal: sample.focal });
    })), ...(scoped || hasReveal ? { pixelSelection: { review: {
      matches: hasReveal ? reveal : noSelection, ...(scoped && { allow: visible })
    } } } : {}) });

    let revealedPixels = 0;
    if (hasReveal && report.preset.revealOpacity > 0) {
      const ghost = render(world, { ...options, transparent: true, raw: true,
        atmosphere: false, reflections: false, water: false, reviewEmitters: false,
        pixelSelection: { review: { matches: reveal, allow: reveal } } });
      const a = base.pixelSelection?.coverage, b = ghost.pixelSelection?.coverage;
      if (base.w !== ghost.w || base.h !== ghost.h || !a || !b || a.length !== b.length || a.length !== base.w * base.h)
        throw new Error('Assembly reveal needs matching native coverage grids');
      for(let i=0;i<b.length;i+=4096) {
        const end=i+4096;
        const pixels=C.reveal(base.rgb.subarray(i*3,end*3),ghost.rgb.subarray(i*3,end*3),
          a.subarray(i,end),b.subarray(i,end),outline,report.preset.revealOpacity);
        for(let j=0;j<pixels.length;j+=4) {
          base.rgb.set(pixels.slice(j+1,j+4),(i+pixels[j])*3);
          revealedPixels++;
        }
      }
    }
    const locators = markers(base, projection, world, selectedLights);
    return { frame: base, report: { ...report, frame: { w: base.w, h: base.h, time, revealedPixels, locators } } };
  }

  const defaults = ['coverage', 'depth', 'normal', 'objectId', 'materialId', 'emission'];
  const available=(requested,frame)=>I.selected(requested.map(name=>!!frame.passes?.[name])).map(i=>requested[i]);

  function renderGraphScene(source, { camera, lights, channels = defaults, options = {}, renderGraphInputs, renderGraphCapture,
    take, time = take?.start ?? 0, kit, node } = {}) {
    const Draw=host('performance-draw'),{cameraCapture}=host('render'),render=load('studio.render');
    const api = (kit ?? {KIT:load('KIT')}).KIT.procedural.sceneGraph;
    const { width = 128, height = 128, time: at = time, ...settings } = options;
    if (![width, height].every(Number.isSafeInteger) || !I.graphBudget(width,height) || !Number.isFinite(at)) throw new RangeError('Graph render dimensions or time exceed the render budget');
    const requested = load('ArtPasses.select')(channels);
    if (I.addDepth(requested.map(name=>name==='depth'?1:name==='position'||name==='objectPosition'?2:0))) requested.push('depth');
    const view = camera && Object.keys(camera).length ? api.camera(camera) : undefined;
    const lighting = lights?.length ? api.lightOptions(lights) : {};
    let sampledCamera;
    const renderOptions = { ...settings, ...lighting, ...(view && { camera: view }),
      w: width, h: height, px: 1, t: at, passes: requested, ...(take !== undefined && { take }),
      ...(renderGraphInputs !== undefined && { renderGraphInputs }), ...(renderGraphCapture !== undefined && { renderGraphCapture }) };
    const profile = Draw.active();
    const frame = render(source, {
      ...renderOptions, ...(profile && { renderStats: true }),
      ...cameraCapture(renderOptions, camera => { sampledCamera = camera; })
    });
    if (profile) {
      const stats = frame.renderStats ?? {};
      Draw.pass({ kind: 'scene.render', node, width: frame.w, height: frame.h,
        rasterPasses: stats.rasterPasses ?? null, planarCaptures: stats.planarCaptures ?? null,
        reflectionProbeFaces: stats.reflectionProbeFaces ?? null, splatRows: stats.splatRows ?? null,
        fragments: stats.fragments ?? null, frameMs: stats.frameMs ?? null,
        channels: available(requested,frame), graphPasses: Object.keys(frame.renderGraphPasses ?? {}) });
    }
    const value = api.rasterFrame(frame);
    return { value, frame, motionReference: frame.motionReference ?? null,
      report: { width: frame.w, height: frame.h, time: at, splats: source.count,
        ...(sampledCamera && { camera: sampledCamera }),
        ...(frame.shutter && { shutter: frame.shutter }),
        passes: available(requested,frame),
        ...(frame.renderGraphPasses && { graphPasses: Object.keys(frame.renderGraphPasses) }),
        ...(frame.deep && { deepLayers: frame.deep.layers, deepReflections: Object.keys(frame.deep.reflections) }) } };
  }

  function evidence(input) {
    const {world,w,h,color,passes,glass,overlay,locks,sun,live,lighting}=input;
    const size=w*h, key=new Float32Array(size), value=new Float32Array(size), excluded=new Uint8Array(size);
    const labels=load('TargetSelectors').index(world), entries=Array.from({length:world.count},(_,i)=>labels.row(i));
    for (let p=0;p<size;p++) {
      const q=I.flip(p,w,h), n=p*3, b=q*3, i=passes.splatId[p]-1;
      value[p]=I.luminance(point(color.subarray(b,b+3)));
      excluded[p]=I.exclude(locks?.[p]||0,glass[q],!!overlay?.slots[q],passes.protected[p]||0,
        Number.isFinite(passes.depth[p]),passes.surfaceCoverage[p],point(passes.emission.subarray(n,n+3)));
      if (!sun?.intensity || !Number.isFinite(passes.depth[p])) continue;
      const normal=passes.normal.subarray(n,n+3), aim=lighting?.normal?.(i,normal) ?? normal;
      const facing=I.facing(point(aim),point(sun.direction));
      const level=lighting?.band?.(i,facing) ?? facing;
      if (level>0) key[p]=I.key(level,(live?.normal(i) ?
        live.visibility(i,...passes.position.subarray(n,n+3),normal,level) : 1));
    }
    const {depth,alpha,localAt,outline}=input;
    return {w,h,color,passes,depth,alpha,localAt,outline,entries,key,value,excluded};
  }

  function renderBoundaryShot({width:w,height:h,count,settings,draw,output,progress}) {
    const Boundaries=host('pixel-boundaries'),{capture,replay}=host('pixel-boundary-shot');
    if (![w,h,count].every(Number.isSafeInteger) || !I.shotBudget(w,h,count))
      throw new RangeError('Pixel boundaries need 2–96 frames on a fixed art grid within 1.2 million native samples');
    if (typeof draw!=='function' || typeof output!=='function') throw new TypeError('Pixel boundary shots need draw and output callbacks');
    const plan=Boundaries.prepare(settings,w,h), inputs=[];
    const passes=[...new Set([...Boundaries.channels,'geometricNormal','shadingNormal','emissionDepth','surfaceUV','surfaceUVValid'])];
    let previous;
    for (let frame=0;frame<count;frame++) {
      let native, detail;
      const options={w,h,px:1,captureMotion:true,
        [capture]:input=>{native=evidence(input);}};
      draw(frame,options,'native',passes);
      const sampled=draw(frame,{...options,w:w*2,h:h*2,artGridScale:2,motionFrom:previous,
        highlightCels:false,shoreFoam:false,protectedPixels:false,
        [capture]:input=>{detail=evidence(input);}},'samples',passes);
      previous=sampled.motionReference;
      if (!native || native.w!==w || native.h!==h || !detail || detail.w!==2*w || detail.h!==2*h)
        throw new RangeError('Pixel boundaries need a headless primary view on a fixed rectangular art grid');
      inputs.push({native,detail});
      progress?.('sample',frame);
    }
    const solved=Boundaries.solve(inputs,plan);
    for (const [i,frame] of solved.frames.entries()) {
      const overrides=frame.edits.length ? {[replay]:{detail:inputs[i].detail,edits:frame.edits}} : {};
      output(i,overrides);
      progress?.('finish',i);
    }
    return {
      format:'ink-studio/pixel-boundaries',version:1,width:w,height:h,frames:solved.frames.map(({edits,...frame})=>({
        ...frame,changedPixels:edits.length
      })),transitions:solved.transitions
    };
  }

  const reportFormat='ink-studio/audiovisual-export';
  const integer=(value,min,max)=>Number.isSafeInteger(value)&&value>=min&&value<=max;
  const hash=buffer=>globalThis.process.getBuiltinModule('crypto').createHash('sha256').update(buffer).digest('hex');

  function renderAudiovisualTake(settings,{kit=load('studio.load')(),graph,world,simulation,checkpoint,audio,signals}={}){
    const K=kit.KIT,W=K.world,{id,check,own,record}=W.data,{fields}=W.boundarySignals;
    check(fields(settings,['id','clock','from','to','warmup','picture','audioBus','bindings','controlsInput'])&&
      typeof graph?.clip==='function'&&typeof graph?.plan==='function'&&record(audio),
    'Audiovisual rendering needs a recipe, picture graph and named audio buses');
    const {id:name='take',clock={},from=0,to,warmup=0,picture,audioBus='mix',bindings={},controlsInput='controls'}=settings;
    check(id(name)&&id(audioBus)&&own(audio,audioBus)&&id(controlsInput)&&integer(from,0,1000000000)&&
      integer(to,from+1,1000000000)&&integer(warmup,0,3600)&&record(bindings)&&
      I.frameBudget(from,to,warmup,Object.keys(bindings).length),
    'Audiovisual take needs a bounded frame interval and an existing audio bus');
    check(fields(picture,['output','format','renderOptions','inputs','seed'])&&id(picture.output)&&
      ['frames','apng','both'].includes(picture.format??'both')&&(picture.inputs===undefined||record(picture.inputs)),
    'Audiovisual picture needs a named graph output and PNG format');
    const plan=graph.plan();
    const controlCount=Object.keys(bindings).length;
    check(!controlCount||plan.inputs[controlsInput]?.type==='record'&&!own(picture.inputs,controlsInput),
      'Declare an exclusive record-type picture graph input named '+controlsInput);
    const playback=load('studio.createTake')({clock,world,graph,simulation},{kit,checkpoint,evaluateGraph:false});
    const first=playback.clock.at(from), last=playback.clock.at(to-1), {sampleRate,firstSample}=first;
    const endSample=last.endSample, selected=W.pictureSignals.pcm(audio[audioBus]);
    const {audio:pcm,startSample}=selected, {channels}=pcm;
    const span=I.window(firstSample,endSample,startSample,pcm.samples.length,channels);
    check(sampleRate===pcm.sampleRate&&span.frames>0&&span.size<=16000000,
      'WAV bus must match the take sample rate and fit its audio export budget');
    // Use the same validated source object for the WAV and picture windows.
    const controls=W.pictureSignals.prepare(bindings,{audio,signals});
    const pictureRows=new Map();
    const clip=graph.clip({...picture,from,to,warmup,clock},{frameInputs(frame){
      const sample=world===undefined?undefined:playback.seek(frame.frame);
      const {values,report}=controls.sample(frame,sample);
      if(frame.frame>=from)pictureRows.set(frame.frame,{endSample:frame.endSample,controls:values,measurements:report,
        ...(sample&&{worldTick:sample.world.tick})});
      return controlCount?{[controlsInput]:values}:{};
    }});
    const samples=new Float64Array(span.size), WAV=host('wav');
    if(span.present) samples.set(pcm.samples.slice(span.lo,span.hi),span.offset);
    const file='sound.wav', bytes=WAV.encode({sampleRate,channels,samples},{encoding:'pcm24',bwf:{
      description:name+' / '+audioBus,timeReference:firstSample
    }});
    const {frames,...rest}=clip.report;
    const report={format:reportFormat,version:1,id:name,picture:{...rest,
      frames:frames.map(row=>({...row,...pictureRows.get(row.frame)}))},
      audio:{file,bus:audioBus,startSample:firstSample,endSample,rate:sampleRate,channels,frames:span.frames,
        sourceStartSample:startSample,sourceEndSample:span.sourceEnd,
        presentSamples:span.present,sha256:hash(bytes),bytes:bytes.length}};
    return {report,artifacts:[...clip.artifacts,{file,bytes}]};
  }

  return {renderGraphScene,renderAssemblyReview,renderBoundaryShot,renderAudiovisualTake};
}
