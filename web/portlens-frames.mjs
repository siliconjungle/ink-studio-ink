import {point,xyz} from './geometry-values.mjs';
import {numberValue as num} from './numeric-values.mjs';
const finite=Number.isFinite;
export function rig(I,K,lens){
  function pose(v){
    const [cx,cy]=v.composition??[.5,.5];
    return {...v,target:point(v.target),incoming:false,cx,cy,focusDistance:v.focusDistance??v.dist};
  }
  function blend(a,b,u){
    if(!finite(u)||u<0||u>1)throw new RangeError('Camera rig: blend weight must be in [0,1]');
    a=lens.view(a);b=lens.view(b);
    if(u===0||u===1)return u===0?a:b;
    const p=I.blend(pose(a),pose(b),u);
    return {target:xyz(p.target).map(num),dist:num(p.dist),yaw:num(p.yaw),pitch:num(p.pitch),fov:num(p.fov),
      sensorHeight:num(p.sensorHeight),composition:[num(p.cx),num(p.cy)],
      ...(a.focusDistance!==undefined||b.focusDistance!==undefined?{focusDistance:num(p.focusDistance)}:{}),
      ortho:p.incoming?b.ortho:a.ortho};
  }
  return {blend,lens:lens.resolve,fovOK:value=>typeof value==='number'&&K.validAngle(value)};
}
export function graph(I,K){
  function feedbackMotion({warp},time,elapsed,w,h){
    const {rotation,zoom,phase,rate,period,blockSize,center,velocity,wave}=warp;
    const t=K.transform({rotation:+rotation,zoom:+zoom,phase:+phase,rate:+rate,period:+period},+time,+elapsed);
    const scale=row=>row.constructor.from(I.scale(Array.from(row,Number),+elapsed),num);
    return {pivot:[num(I.product(+center[0],+w)),num(I.product(+center[1],+h))],blockSize,
      transform:[num(t.x),num(t.y)],offset:scale(velocity),wave:scale(wave),frequency:num(t.frequency),theta:num(t.theta)};
  }

  // Render every tick from the same origin, including unexported ticks before a trim.
  function replay({ fps = 24, start = 0, maxSteps = 36000, cuts = [] } = {}) {
    if (
      !(Number.isFinite(fps) && fps > 0 && fps <= 240) ||
      !Number.isFinite(start) ||
      !Number.isSafeInteger(maxSteps) ||
      maxSteps < 1 ||
      maxSteps > 1000000
    )
      throw new RangeError('Feedback replay needs a finite start, a rate up to 240 and a positive step budget');
    if (
      !Array.isArray(cuts) ||
      cuts.length > 4096 ||
      !Array.from(cuts).every(cut => Number.isFinite(cut) && cut >= start && (cut - start) * fps <= maxSteps - 1)
    )
      throw new RangeError('Feedback replay cuts need finite times within the replay range');
    const cutTicks = new Set(cuts.map(cut => num(K.cutTick(cut,start,fps))));
    let next = 0,
      priorTime,
      value;
    function reset() {
      next = 0;
      priorTime = value = undefined;
    }
    function sample(time, render) {
      if (!Number.isFinite(time) || time < start || typeof render !== 'function')
        throw new RangeError('Feedback replay needs a time at or after start and a render callback');
      const end = num(K.lastTick(time,start,fps));
      if (!Number.isSafeInteger(end) || end >= maxSteps)
        throw new RangeError('Feedback replay exceeds its step budget');
      if (priorTime !== undefined && time < priorTime) reset();
      priorTime = time;
      while (next <= end) {
        const frame = render(num(I.tick(start,next,fps)), next === 0 || cutTicks.has(next));
        if (frame?.then) throw new TypeError('Feedback replay requires synchronous rendering');
        value = frame;
        next++;
      }
      return value;
    }
    return Object.freeze({ sample, reset });
  }

  return {feedbackMotion,replay};
}

export function outputs(I,is){
  function check(condition,message){
    if(!condition)throw new RangeError('Render outputs: '+message);
  }
  function calibration(c){
    if(!c)return {origin:point([0,0,0]),forward:point([0,0,0]),up:point([0,0,0]),right:point([0,0,0]),
      cx:0,cy:0,sx:1,sy:1,perspective:false};
    return {origin:point(c.origin),forward:point(c.forward),up:point(c.up),right:point(c.right),
      cx:c.center[0],cy:c.center[1],sx:c.scale[0],sy:c.scale[1],perspective:c.projection==='perspective'};
  }
  function checked(row){
    check(row.every(finite),'surface position exceeds the finite world range');
    return row;
  }
  function ready(frame) {
    if (!is(frame)) throw new TypeError('Use renderOutputs.create to register a shared render frame');
    return frame;
  }

  function pick(frame,x,y) {
    const {width,height,data,depth,ids,uv,owners,camera} = ready(frame);
    if (!(finite(x) && finite(y) && x>=0 && y>=0 && x<width && y<height)) return null;
    const {px,py,index}=I.pixel(x,y,width),id=ids[index];
    if (!id) return null;
    const point = camera && checked(xyz(I.position(calibration(camera),px,py,depth[index])).map(num));
    return { x:px,y:py,id,owner:owners[id],depth:depth[index],uv:[uv[index*2],uv[index*2+1]],
      rgba:Array.from(data.subarray(index*4,index*4+4)), ...(point && {position:point}) };
  }

  function pickUV(frame,u,v,{surface = false} = {}) {
    const {width,height} = ready(frame);
    if (!(finite(u) && finite(v) && u>=0 && u<=1 && v>=0 && v<=1)) return null;
    // Sprite atlas face UVs run from the first texel center to the last.
    const coordinate = (t,n) => I.coordinate(t,n,!!surface);
    return pick(frame,coordinate(u,width),coordinate(v,height));
  }

  function image(frame){
    const {width,height,data}=ready(frame);
    const {w,h}=I.layout(width,height,'color');
    return {w,h,rgba:data};
  }
  function layer(frame,settings={}){
    return {...settings,source:image(frame)};
  }
  function raster(frame, channel = 'color', {miss = 0} = {}) {
    const {width,height,data,depth,ids,uv,camera} = ready(frame);
    const {mode,channels,size}=I.layout(width,height,typeof channel==='string'?channel:'');
    const plane=data=>({width,height,channels,data});
    if(mode===3)return plane(data);
    if(mode===4)return plane(ids);
    if(mode===5)throw new TypeError('Unknown render output channel: '+channel);
    if(!mode)check(finite(miss),'a depth raster needs a finite value for uncovered pixels');
    if(mode===2)check(camera && finite(miss),'a position raster needs camera calibration and a finite miss value');
    const c=calibration(camera),map=new Float64Array(size);
    for(let start=0;start<ids.length;start+=4096){
      const rows=Array.from(ids.subarray(start,start+4096),(id,i)=>({
        id,z:depth[start+i],u:uv[2*(start+i)],v:uv[2*(start+i)+1]
      }));
      const values=I.raster(rows,start,width,mode,c,mode===1?0:miss).map(num);
      map.set(mode===2?checked(values):values,start*channels);
    }
    return plane(map);
  }

  function mask(frame, owner) {
    const {width,height,ids,owners} = ready(frame);
    const id = owner===undefined?0:typeof owner==='string'&&owner.length?I.ownerId(owners.map(o=>o?.id??''),owner):-1;
    check(id>=0,'unknown surface owner: ' + String(owner));
    const data=new Uint8Array(ids.length);
    for(let start=0;start<ids.length;start+=4096)
      data.set(I.mask(Array.from(ids.subarray(start,start+4096)),id),start);
    return {width,height,channels:1,data};
  }

  return {pick,pickUV,mask,raster,image,layer};
}

export function controller(I,original,CameraLens,stage,blend){
  const check=(ok,message)=>{if(!ok)throw new RangeError('Camera control: '+message);};
  const pose=c=>({target:point(c.target),dist:c.dist,fov:c.fov,pitch:c.pitch,yaw:c.yaw});
  const unpack=p=>({target:xyz(p.target).map(num),dist:num(p.dist),fov:num(p.fov),pitch:num(p.pitch),yaw:num(p.yaw)});
  function channel(field,shots){
    const camera=original('KIT.timeline.camera');
    switch(I.channel(typeof field==='string'?field:'',!!shots)){
      case 1:return shots && {mode:'step',validate:value=>shots.includes(value)};
      case 2:return null;
      default:return Object.hasOwn(camera,field)?camera[field]:null;
    }
  }
  const control = (source, { handoff = 0.65, damping = 12, limits } = {}) => {
    check(
      (typeof source === 'function' || typeof source?.sample === 'function') &&
        finite(handoff) &&
        handoff >= 0 &&
        handoff <= 60 &&
        finite(damping) &&
        damping >= 0 &&
        damping <= 1000,
      'invalid sampler or tuning'
    );
    limits = stage.orbit(limits, 0.41);
    const clone = original('KIT.procedural.data.clone'),
      freeze = original('KIT.procedural.data.freeze'),
      sample = time => {
        const frame = typeof source === 'function' ? source(time) : source.sample(time);
        return { camera: CameraLens.view(frame.camera ?? frame), shot: frame.shot ?? null };
      };
    let current,
      prior,
      goal,
      free,
      transition,
      mode = 'rig',
      at = 0,
      velocity;
    function constrain(c) {
      const limitsApplied=I.constrain(c.pitch,c.dist);
      return stage.constrain({...c,pitch:num(limitsApplied.x),dist:num(limitsApplied.y)},limits);
    }
    function seed() {
      if (!current) {
        const frame = sample(at);
        current = { ...frame, time: at, mode, weight: 0 };
      }
      return current.camera;
    }
    function begin(to, duration) {
      check(finite(duration) && duration >= 0 && duration <= 60, 'handoff duration must be in [0,60]');
      const camera = seed();
      if (to === 'free') {
        goal = clone(camera);
        free = clone(camera);
      }
      transition = { to, duration, elapsed: 0, from: clone(camera), velocity: velocity && clone(velocity) };
      mode = I.mode(to==='free',duration);
      current = { ...current, mode };
      if (!duration) {
        transition = null;
        current = to === 'rig' ? { ...sample(at), time: at, mode, weight: 0 } : { ...current, mode, weight: 1 };
      }
      return api;
    }
    function extrapolate(t) {
      const c = transition.from,
        v = transition.velocity;
      if (!v) return c;
      return {...c,...unpack(I.extrapolate(pose(c),v,t))};
    }
    function update(dt, time = at + dt) {
      check(finite(dt) && dt >= 0 && dt <= 60 && finite(time) && time >= 0, 'update needs finite nonnegative seconds');
      const scripted = sample(time);
      if (!current) {
        current = { ...scripted, time, mode, weight: 0 };
        at = time;
      }
      if (time < at) velocity = null;
      let camera = scripted.camera,
        weight = 0;
      if (mode !== 'rig') {
        if (I.follow(mode)) {
          const amount = num(I.damping(damping,dt));
          free = constrain(blend(free, goal, amount));
          camera = free;
          weight = 1;
        }
        if (transition) {
          const step=I.advance(transition.duration,transition.elapsed,dt,transition.to==='free');
          transition.elapsed=step.elapsed;
          camera=blend(extrapolate(step.elapsed),transition.to==='free'?free:scripted.camera,step.w);
          weight=step.weight;
          if(step.done){
            mode = transition.to;
            transition = null;
          }
        }
      }
      camera = CameraLens.view(camera);
      prior = current;
      current = { camera, time, mode, weight, shot: scripted.shot };
      at = time;
      if (dt > 0) {
        const a = prior.camera,
          b = camera;
        velocity=I.velocity(pose(a),pose(b),dt);
      }
      return read();
    }
    function input(delta = {}) {
      check(
        delta &&
          Object.getPrototypeOf(delta) === Object.prototype &&
          Object.keys(delta).every(key =>
            [
              'yaw',
              'pitch',
              'pan',
              'dolly',
              'fov',
              'focalLength',
              'sensorHeight',
              'focusDistance',
              'composition'
            ].includes(key)
          ),
        'unknown input field'
      );
      const { yaw = 0, pitch = 0, dolly = 0, pan = [0, 0] } = delta;
      check(
        [yaw, pitch, dolly].every(finite) &&
          Math.abs(dolly) <= 20 &&
          Array.isArray(pan) &&
          pan.length === 2 &&
          pan.every(finite),
        'invalid orbit, pan or dolly input'
      );
      // Validate the complete edit before taking control or changing the goal.
      const base = I.follow(mode) ? goal : seed(),
        lens = CameraLens.resolve(base, delta);
      if (delta.composition !== undefined) CameraLens.composition(delta.composition);
      if (!I.follow(mode)) begin('free', handoff);
      const moved=unpack(I.edit(pose(goal),yaw,pitch,dolly,pan[0],pan[1]));
      goal = constrain({
        ...goal,
        ...moved,
        ...lens,
        ...(delta.composition && { composition: delta.composition.slice() })
      });
      return api;
    }
    function read() {
      seed();
      return freeze(clone(current));
    }
    const api = Object.freeze({
      update,
      input,
      read,
      take: ({ duration = handoff } = {}) => begin('free', duration),
      release: ({ duration = handoff } = {}) => begin('rig', duration)
    });
    return api;
  };
  return {channel,control};
}

export function bindRig(I,load){
  function bind(world, program, { query = world.lookSnapshot?.query, resolvePart } = {}) {
    const settings = program.avoidance;
    const base = { ...world.cam, target: world.cam.target?.slice() };
    function resolveTarget(row) {
      if (row.node) {
        const graph = world.sceneGraph;
        if (!graph?.has(row.node) || (row.socket && !graph.node(row.node).sockets.includes(row.socket))) return;
        const f = graph.frame({ node: row.node, ...(row.socket && { socket: row.socket }) });
        return f.visible ? { point: f.position, rotation: f.matrix } : undefined;
      }
      if (row.part) return resolvePart?.(row.part, row.point) ?? { point: row.point };
      return query?.frame({ entity: row.entity, socket: row.socket });
    }
    function sample(time, { shot, channels: overrides = {} } = {}) {
      const edits=world.timeline?.sample(time).edits??[];
      const selected=I.cameraEdits(edits.map(({path})=>path[0]==='camera'));
      const channels={...Object.fromEntries(selected.map(i=>[edits[i].path[1],edits[i].value])),...overrides};
      const args = { shot, channels, base, resolveTarget };
      let picker;
      if (settings?.field && query?.field?.(settings.field)?.type === 'number')
        args.clearance = (point, { exclude }) => {
          const result = query.probe(settings.field, point, { exclude: exclude.length > 1 ? exclude : exclude[0] });
          return result.status === 'ok' ? result.value : Infinity;
        };
      else if (settings)
        args.occlusion = ({ origin, direction, maxDistance, radius, exclude }) => {
          picker ??= load('KIT.procedural.contributions.create')(world, { time });
          const origins=[origin,...(radius?I.offsets(point(origin),point(direction),radius).map(xyz):[])];
          let closest;
          for (const point of origins) {
            const hit = picker.ray({
              origin: point,
              direction,
              maxDistance: closest ?? maxDistance,
              water: false,
              accept: row =>
                row.solid &&
                !exclude.includes(row.target.entity) &&
                !exclude.includes(row.target.object) &&
                !settings.ignore.some(selector => load('TargetSelectors.matches')(selector, row.target))
            }).solid;
            if (hit) closest = hit.distance;
          }
          return closest;
        };
      return program.sample(time, args);
    }
    world.cameraRig = Object.freeze({ duration: program.duration, shots: program.shots, sample });
    return world;
  }

  return bind;
}
