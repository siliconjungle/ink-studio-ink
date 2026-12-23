import {numberValue} from './numeric-values.mjs';

export function temporal(I,load){
  function schedule(plan, time, prior) {
    if (!Number.isFinite(time)) throw new TypeError('Frame bank time must be finite');
    if (!prior || time < prior.time) {
      const clock = { origin: time, time, tick: 0 };
      return { first: true, capture: true, clock, regions: [] };
    }
    const { origin } = prior, tick = I.tick(time,origin,plan.fps);
    if (!Number.isSafeInteger(tick)) throw new RangeError('Frame bank exceeds its capture tick range');
    const crossed = tick - prior.tick;
    const regions = crossed > 0 ? plan.rules.filter(rule => I.due(tick,prior.tick,rule.phase,rule.every)) : [];
    const pulse = time > prior.time ? plan.refresh : undefined;
    let grid;
    if(crossed>0 && plan.grid){
      const [head,span]=I.grid(tick,prior.tick,plan.grid.every);
      grid={...plan.grid,head,span};
    }
    return { first: false, capture: Boolean(grid || regions.length || pulse), clock: { origin, time, tick }, grid, regions, pulse };
  }

  function blockFrame(settings, w, h, time, prior) {
    if (!settings) return undefined;
    const [x, y, width, height] = settings.rect ?? [0, 0, w, h];
    const rect=I.rect(x,y,width,height,w,h);
    const step = settings.cadence && schedule(settings.cadence, time, prior);
    return { rect, grid: step?.grid, clock: step?.clock };
  }

  function slotPixels(node, sources, raster) {
    const { name, channel, range, match } = node.slot;
    if (!sources || !Object.hasOwn(sources, name)) throw new RangeError('Missing render graph raster slot: ' + name);
    const source = sources[name];
    if (!range) {
      const { width, height, data } = raster.rgba(source);
      return { w: width, h: height, rgba: data, depth:source?.depth };
    }
    const channels = source?.channels ?? source?.data?.length / (source?.width * source?.height);
    const { width, height, data } = raster.channel(source, { channel: channel ?? (channels % 2 === 0 ? 'alpha' : 'luma') });
    const rgba = new Uint8Array(width * height * 4);
    for(let i=0;i<data.length;i+=4096){
      const values=data.subarray?.(i,i+4096)??data.slice(i,i+4096);
      rgba.set(I.alpha(values,range[0],range[1],match!==undefined,match??0).map(numberValue),i*4);
    }
    return { w: width, h: height, rgba, depth:source?.depth };
  }

  function layer(node,w,h,world,time,camera,gl,sceneTime,sources,drawLighting) {
    const compositor=load('KIT.frameComposite'),raster=load('KIT.procedural.raster');
    if (node.slot && node.layer.opacity === 0) return;
    const input = node.slot ? { ...node.layer, source: slotPixels(node, sources, raster) } : node.layer;
    const plan = compositor.prepare({ layers: [input] }, w, h);
    return compositor.layers(plan,world,time,camera,gl,sceneTime,drawLighting)[0];
  }

  function frameAgeClock(state, node, time, release) {
    const tick = numberValue(I.tick(time,state.origin,node.fps));
    if (!Number.isSafeInteger(tick)) throw new RangeError('Frame age exceeds its capture tick range');
    return {
      capture: tick > state.tick,
      spare: state.spare,
      save(value) {
        const before = state.frames;
        const next = new Map();
        const previous = before.get(state.tick);
        // Missing capture ticks hold the latest observed image. Store only
        // ticks reachable by the delay ring or an authored hold/replay.
        function retain(at) {
          if (at <= tick) next.set(at, at === tick ? value : before.get(at) ?? previous);
        }
        for(const at of I.retained(tick,node.lag))retain(at);
        for (const at of node.pins) retain(at);
        const live = new Set(next.values());
        const retired = new Set(before.values());
        if (state.spare !== undefined) retired.add(state.spare);
        state.spare = undefined;
        for (const image of retired) if (!live.has(image)) {
          if (state.spare === undefined) state.spare = image;
          else release(image);
        }
        state.frames = next;
        state.tick = tick;
      },
      sample({ mode, start, frames }) {
        const key=I.at(tick,mode,start??0,frames??0);
        return state.frames.get(key);
      }
    };
  }

  function history({ release = () => {}, releaseAge = release } = {}) {
    const entries = new Map();
    let previousFrame;
    function drop(id) {
      const entry = entries.get(id);
      entries.delete(id);
      if (entry?.age) {
        for (const image of new Set(entry.age.frames.values())) releaseAge(image);
        if (entry.age.spare !== undefined) releaseAge(entry.age.spare);
      } else if (entry) release(entry.value);
    }
    function clear() {
      for (const id of entries.keys()) drop(id);
      previousFrame = undefined;
    }
    function begin(plan, { source, w, h, time, camera, reset } = {}) {
      if (!plan?.historyPasses.length) {
        clear();
        return;
      }
      if (!Number.isFinite(time)) throw new RangeError('Screen history needs a finite frame time');
      const layout = load('KIT.renderGraph.resources')(plan,w,h);
      const signature = camera && [...camera.view, camera.tangent, camera.aspect, +camera.ortho, ...camera.depthRange];
      const before = previousFrame;
      if (reset || !before || before.source !== source || before.w !== w || before.h !== h || before.time > time)
        clear();
      const still =
        signature && before?.signature && I.still(signature,before.signature);
      const active = new Map(plan.historyPasses.map(node => [node.id, node]));
      const keys = new Map(
        layout.passes.map(row => [row.id, active.get(row.id)?.historyKey + '/' + row.width + '/' + row.height])
      );
      for (const [id, entry] of entries) {
        const node = active.get(id);
        if (!node || keys.get(id) !== entry.key || (node.cameraMotion === 'reset' && !still)) drop(id);
      }
      previousFrame = { source, w, h, time, signature };
      return node => {
        const prior = entries.get(node.id);
        if (node.bank) {
          const step = schedule(node.bank, time, prior?.clock);
          return { ...step, value: prior?.value, save(value) {
            if (prior && prior.value !== value) drop(node.id);
            entries.set(node.id, { key: keys.get(node.id), clock: step.clock, value });
          } };
        }
        if (node.type === 'frameAge') {
          const age = prior?.age ?? { origin: time, tick: -1, frames: new Map(), spare: undefined };
          if (!prior) entries.set(node.id, { key: keys.get(node.id), age });
          return frameAgeClock(age, node, time, releaseAge);
        }
        const {elapsed,capture,sample,decay}=I.clock(time,!!prior,prior?.time??0,prior?.elapsed??0,Number(node.halfLife));
        const blocks = capture ? blockFrame(node.blockMemory, w, h, time, prior?.blocks?.clock) : prior?.blocks;
        return {
          value: prior?.value,
          capture, blocks,
          elapsed,
          sampleElapsed: numberValue(sample),
          decay: numberValue(decay),
          save(value) {
            drop(node.id);
            entries.set(node.id, {
              key: keys.get(node.id),
              time,
              elapsed,
              blocks,
              value
            });
          }
        };
      };
    }
    return Object.freeze({ begin, clear });
  }

  const tuple = (value, len) =>
    Array.isArray(value) && value.length === len && Array.from(value).every(Number.isFinite);
  function effectProbe(world, at, w, h, time, backend) {
    if (!tuple(at, 2) || !at.every(Number.isSafeInteger) || at[0] < 0 || at[1] < 0 || at[0] >= w || at[1] >= h)
      throw new RangeError('Effect pixel must be inside the render graph grid');
    const passes = [];
    let receiver = null, winner = null;
    const swatch = rgb => '#' + rgb.slice(0, 3).map(n => n.toString(16).padStart(2, '0')).join('');
    const straight = rgba => rgba[3] ? (ArrayBuffer.isView(rgba)?new rgba.constructor(I.straight(rgba)):I.straight(rgba)) : null;
    const swatchAt = rgba => rgba[3] ? swatch(straight(rgba)) : null;
    function setReceiver(ownerWorld, owner) {
      if (owner > 0 && owner <= ownerWorld.count)
        receiver = { ...load('TargetSelectors.index')(ownerWorld).row(owner - 1), splatId: owner };
    }
    function effect(node) { return world.materialResponse?.effectPass?.(node.id); }
    function note(node, entry, { selected, status, cell, alpha, gate, raster, camera } = {}) {
      const pass = { id: node.id, kind: entry.kind, material: entry.material ?? null, reason: 'pass-disabled' };
      const visible = node.enabled && raster;
      let source;
      if (entry.kind === 'projected-field') {
        const samples = entry.inspect(time, status === 3 ? cell : null);
        pass.select = node.select;
        pass.cell = status === 3 ? cell.slice() : null;
        pass.channels = samples.map(({ rgb, ...sample }) => ({ ...sample, swatch: swatch(rgb) }));
        const choice=I.chooseSample(pass.channels.map(({sample,threshold})=>({
          present:!!sample,value:Number(sample?.value),threshold:Number(threshold)
        })));
        const selectedSample=pass.channels[choice.index-1];
        if(visible)pass.reason=I.reason(!!receiver,!!selected,typeof status==='number'?status:-1,!!selectedSample,choice.active,!!alpha);
        if (selectedSample) source = { kind: selectedSample.kind, swatch: selectedSample.swatch,
          sample: selectedSample.sample, event: selectedSample.sample.event };
      } else if (visible && camera) {
        const x=I.coord(at[0],raster.w,w),y=I.coord(at[1],raster.h,h);
        const particle=entry.inspect(time,camera,raster.w,raster.h,x,y);
        pass.reason=I.particle(!!particle,!!alpha,Number(particle?.alpha),Number(gate));
        if (particle) source = { kind: 'particle', swatch: swatch(particle.rgb), sample: null,
          depth: particle.depth, event: particle.event };
      }
      if (source) pass.source = source;
      if (pass.reason === 'applied' && source) {
        pass.alpha = alpha;
        winner = { pass: node.id, ...source, alpha };
      }
      passes.push(pass);
    }
    function finish(scene, output) {
      const outputSwatch = swatchAt(output);
      return { format: 'ink-studio/effect-pixel', version: 1, backend, scene: world.spec?.id ?? world.id ?? null,
        pixel: at.slice(), width: w, height: h, time, receiver,
        baseSwatch: swatchAt(scene), outputSwatch,
        winner: winner && { ...winner, matchesOutput: winner.swatch === outputSwatch }, passes };
    }
    return { effect, setReceiver, note, finish };
  }

  return {history,effectProbe,layer};
}
