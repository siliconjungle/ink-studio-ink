// CameraLens host contracts adapted from ink-studio/src/camera-lens.js.
import {point,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';
const unpack=p=>xyz(p).map(numberValue);

export function camera(I,S){
  const defaultFov = (38 * Math.PI) / 180,
    defaultSensorHeight = 24;
  const finite = Number.isFinite;
  const check = (ok, message) => {
    if (!ok) throw new RangeError('Camera lens: ' + message);
  };
  const fovOK = fov => finite(fov) && fov > 0 && fov < Math.PI;
  function fieldOfView(focalLength, sensorHeight = defaultSensorHeight) {
    check(
      finite(focalLength) && focalLength > 0 && finite(sensorHeight) && sensorHeight > 0,
      'focal length and sensor height must be positive millimeters'
    );
    const fov = numberValue(S.angle(focalLength, sensorHeight));
    check(fovOK(fov), 'lens must have a representable vertical field of view');
    return fov;
  }
  function focalLength(fov, sensorHeight = defaultSensorHeight) {
    check(fovOK(fov) && finite(sensorHeight) && sensorHeight > 0, 'invalid field of view or sensor height');
    const mm = numberValue(S.millimeters(fov, sensorHeight));
    check(finite(mm) && mm > 0, 'lens must have a representable focal length');
    return mm;
  }
  function resolve(base = {}, override = {}) {
    const sensorHeight = override.sensorHeight ?? base.sensorHeight ?? defaultSensorHeight;
    check(finite(sensorHeight) && sensorHeight > 0, 'sensor height must be positive millimeters');
    if (override.fov !== undefined && override.focalLength !== undefined)
      check(
        Math.abs(override.fov - fieldOfView(override.focalLength, sensorHeight)) < 1e-10,
        'choose field of view or focal length'
      );
    const sourceFov =
      base.fov ?? (base.focalLength !== undefined ? fieldOfView(base.focalLength, base.sensorHeight) : defaultFov);
    let fov = override.fov ?? sourceFov;
    if (override.focalLength !== undefined) fov = fieldOfView(override.focalLength, sensorHeight);
    else if (override.sensorHeight !== undefined && override.fov === undefined)
      fov = fieldOfView(focalLength(sourceFov, base.sensorHeight), sensorHeight);
    check(fovOK(fov), 'vertical field of view must be in (0, pi)');
    const focusDistance = override.focusDistance ?? base.focusDistance;
    check(
      focusDistance === undefined || (finite(focusDistance) && focusDistance > 0),
      'focus distance must be positive'
    );
    return {
      fov,
      sensorHeight,
      focalLength: focalLength(fov, sensorHeight),
      ...(focusDistance !== undefined && { focusDistance })
    };
  }
  function view(base = {}, ...layers) {
    let out = { target: [0, 0, 0], dist: 12, yaw: 0, pitch: 0, ...base, ...resolve(base) };
    for (const layer of layers)
      if (layer) {
        const lens = resolve(out, layer);
        out = { ...out, ...layer, ...lens };
        if (layer.projection !== undefined && layer.ortho === undefined)
          out.ortho = layer.projection === 'orthographic';
      }
    if (out.ortho === undefined) out.ortho = out.projection === 'orthographic';
    check(
      Array.isArray(out.target) &&
        out.target.length === 3 &&
        out.target.every(finite) &&
        [out.yaw, out.pitch, out.dist].every(finite) &&
        out.dist > 0,
      'finite target, orbit and positive distance required'
    );
    out.target = out.target.slice();
    if (out.composition !== undefined) out.composition = composition(out.composition).slice();
    return out;
  }
  function composition(at) {
    check(
      Array.isArray(at) && at.length === 2 && at.every(x => finite(x) && I.normalized(x)),
      'composition is a normalized screen point [u,v]'
    );
    return at;
  }
  function target(camera, aspect) {
    check(finite(aspect) && aspect > 0, 'aspect must be positive');
    if (!camera.composition) return camera.target;
    const [u,v] = composition(camera.composition);
    const p = unpack(I.target(point(camera.target),camera.yaw,camera.pitch,camera.dist,camera.fov,u,v,aspect));
    return camera.target.map((_,i)=>p[i]);
  }
  const row = (v,i) => ({x:v[i],y:v[i+4],z:v[i+8]});
  const axes = v => ({x:row(v,0),y:row(v,1),z:row(v,2)});
  const neg = (a,b) => numberValue(I.negativeDot(point(a),point(b)));
  function pose(value) {
    const valid = v => Array.isArray(v) && v.length === 3 && v.every(finite);
    check(
      value && [value.eye, value.right, value.up, value.back].every(valid),
      'pose requires a finite eye and camera axes'
    );
    check(I.valid(point(value.right),point(value.up),point(value.back)),
      'pose axes must be right-handed and orthonormal'
    );
    return Object.fromEntries(['eye', 'right', 'up', 'back'].map(key => [key, value[key].slice()]));
  }
  function fromView(v) {
    check(v && v.length === 16 && Array.from(v).every(finite), 'view matrix must be finite');
    return pose({
      eye: [0,4,8].map(i=>neg([v[i],v[i+1],v[i+2]],[v[12],v[13],v[14]])),
      right: [v[0], v[4], v[8]],
      up: [v[1], v[5], v[9]],
      back: [v[2], v[6], v[10]]
    });
  }
  function matrix(value) {
    const { eye, right, up, back } = pose(value);
    return [
      right[0],
      up[0],
      back[0],
      0,
      right[1],
      up[1],
      back[1],
      0,
      right[2],
      up[2],
      back[2],
      0,
      neg(right, eye),
      neg(up, eye),
      neg(back, eye),
      1
    ];
  }
  function listenerPose(value, setback = 0) {
    check(finite(setback), 'camera setback must be finite');
    const out = pose(value);
    out.eye = unpack(I.move(point(out.eye),point(out.back),-setback));
    return out;
  }
  function applyMotion(value, motion, { setback = 0 } = {}) {
    const original = listenerPose(value, setback),
      translation = motion.translation ?? [0, 0, 0],
      rotation = motion.rotation ?? [0, 0, 0];
    check(
      [translation, rotation].every(v => Array.isArray(v) && v.length === 3 && v.every(finite)),
      'camera motion requires finite world translation and rotation vectors'
    );
    const radians = Math.hypot(...rotation);
    check(finite(radians), 'rotation magnitude must be finite');
    const turn = v=>unpack(I.turn(point(v),point(rotation),radians));
    const back = turn(original.back);
    const shifted = I.move(point(original.eye),point(translation),1);
    return {
      eye: unpack(I.move(shifted,point(back),setback)),
      right: turn(original.right),
      up: turn(original.up),
      back
    };
  }
  const clamp = (n, low, high) => numberValue(I.bound(n, low, high));
  function constrain(camera, limits) {
    if (!limits) return camera;
    let { yaw, pitch, dist } = camera;
    if (limits.yaw && limits.yaw[1] - limits.yaw[0] < 2 * Math.PI) {
      const middle = (limits.yaw[0] + limits.yaw[1]) / 2, offset = yaw - middle;
      const wrapped = S.wrapped(middle,offset);
      yaw = I.wrap(yaw,wrapped,...limits.yaw);
    }
    if (limits.pitch) pitch = clamp(pitch, ...limits.pitch);
    if (limits.distance) dist = clamp(dist, ...limits.distance);
    return { ...camera, yaw, pitch, dist };
  }

  function orbitPose(yaw, pitch, distance, at) {
    const {offset,axes} = I.orbit(yaw,pitch,distance,point(at));
    const eye = unpack(offset);
    return {eye:at.map((_,i)=>eye[i]),right:unpack(axes.x),up:unpack(axes.y),back:unpack(axes.z)};
  }

  function snapView(view, pixelsPerUnit, anchor) {
    const result = view.slice();
    for (let i=0;i<2;i++) result[i+12]=numberValue(I.snap(row(view,i),point(anchor),view[i+12],pixelsPerUnit));
    return result;
  }
  function artView(sample, height, authored, override, grid = 1) {
    const read = value => value === true ? { snap: true } : value || {};
    const { snap, anchor = [0, 0, 0] } = { ...read(authored), ...read(override) };
    if (!sample.ortho || !snap || override === false) return sample.view;
    check(Array.isArray(anchor) && anchor.length === 3 && Array.from(anchor).every(finite),
      'snap anchor must be finite XYZ');
    return snapView(sample.view, I.pixels(height,sample.tangent,sample.dist,grid), anchor);
  }

  function frame(world, options, width, height, { orbit, impulse, probe = false } = {}) {
    check([width, height].every(value => finite(value) && value > 0), 'viewport must be positive');
    const cameraTime = options.cameraTime ?? (options.timeDomains ?? world.timeDomains)?.read('camera').sampleTime ??
      options.time ?? options.t ?? world.lookSnapshot?.time;
    const time = cameraTime ?? 0;
    const authored = world.cameraRig?.sample(time, { shot: options.cameraShot }).camera;
    const base = view(world.cam, authored, probe ? undefined : options.camera);
    const keys = probe ? ['fov'] : ['fov', 'focalLength', 'sensorHeight', 'focusDistance'];
    const lens = resolve(base, Object.fromEntries(keys.filter(key => options[key] !== undefined).map(key => [key, options[key]])));
    const lensScale = options.lensScale ?? 1, zoom = options.zoom ?? 1;
    check(finite(lensScale) && lensScale > 0 && finite(zoom) && zoom > 0, 'lens scale and zoom must be positive');
    const tangent = S.tangent(lens.fov,lensScale), aspect = width / height;
    const ortho = options.ortho ?? (options.projection === undefined ? base.ortho : options.projection === 'orthographic');
    const animation = options.lockCamera ? undefined : world.anim;
    const dist0 = options.dist ?? base.dist / zoom;
    const offset = probe ? undefined : options.cameraOrbitOffset;
    if (offset !== undefined) {
      check(Array.isArray(offset) && offset.length === 2 && Array.from(offset).every(finite), 'orbit offset needs two finite angles');
      check(!base.pose || !offset.some(Boolean), 'orbit offset requires an orbit-authored camera');
    }
    const yawOffset = offset?.[0] ?? 0, pitchOffset = offset?.[1] ?? 0;
    const { yaw, pitch, dist } = constrain({ yaw: (options.yaw ?? base.yaw) + yawOffset,
      pitch: (options.pitch ?? base.pitch) + pitchOffset, dist: dist0 / (animation?.zoom || 1) }, orbit);
    check([yaw, pitch, dist].every(finite) && dist > 0, 'finite orbit and positive distance required');
    const output = options.target && Object.hasOwn(options.target, 'framebuffer');
    const at = !output && options.target != null ? options.target : base.target;
    check((Array.isArray(at) || ArrayBuffer.isView(at)) && at.length === 3 && Array.from(at).every(finite),
      'target must be finite XYZ');
    const composed = target({ target: Array.from(at), yaw, pitch, dist, fov: I.frameAngle(tangent),
      composition: options.composition ?? base.composition }, aspect);
    const framed = composed.map((n, i) => n + (animation?.kick?.[i] ?? 0));
    const radius = world.radius ?? 14, setback = ortho && !authored && !base.pose ? I.setback(radius) : 0;
    const distance = dist + setback;
    let pose = base.pose ?? orbitPose(yaw, pitch, distance, framed);
    const motion = !probe && impulse?.(world, { ...options, cameraTime }, listenerPose(pose, setback));
    if (motion && (motion.translation.some(Boolean) || motion.rotation.some(Boolean))) pose = applyMotion(pose, motion, { setback });
    return { base, lens, time, motion: motion || null, pose, view: matrix(pose), framed, yaw, pitch, dist, dist0, distance, radius,
      setback, aspect, tangent, ortho, clipNear: I.nearClip(dist), clipFar: 400 };
  }

  // Native raster coordinates measured from pixel edges, with positive axial depth.
  function rasterProjector({ view, focal, ortho, width, height }) {
    const viewPoint = ([x,y,z])=>unpack(I.viewPoint(axes(view),{x,y,z},point([view[12],view[13],view[14]])));
    function project([x,y,depth]) {
      const p=I.project(x,y,ortho?1:depth,width,height,focal);
      return [numberValue(p.x),numberValue(p.y)];
    }
    return { viewPoint, project };
  }

  function rays(view, eye, W, H, focal, ortho) {
    const origin = eye.slice(),
      direction = [0, 0, 0];
    const ray = { origin, direction, axial: 1 };
    return (x, y) => {
      const result=I.ray(axes(view),point(eye),x,y,W,H,focal,!!ortho);
      ray.axial=numberValue(result.axial);
      const a=unpack(result.origin),b=unpack(result.direction);
      for(let i=0;i<3;i++){origin[i]=a[i];direction[i]=b[i];}
      return ray;
    };
  }
  return {rays,rasterProjector,fieldOfView,focalLength,resolve,view,composition,target,
    pose,fromView,matrix,listenerPose,applyMotion,constrain,orbitPose,frame,snapView,artView};
}
