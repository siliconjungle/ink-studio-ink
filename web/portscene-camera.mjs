import {numberValue} from './numeric-values.mjs';

// Only the scene node's single authored lens layer is exposed here.
export function cameras(I,{KIT:K},A){
  const defaultFov = I.defaultFov(),
    defaultSensorHeight = 24;
  const finite = Number.isFinite;
  const check = (ok, message) => {
    if (!ok) throw new RangeError('Camera lens: ' + message);
  };
  const fovOK = fov => finite(fov) && I.validFov(fov);
  function fieldOfView(focalLength, sensorHeight = defaultSensorHeight) {
    check(
      finite(focalLength) && focalLength > 0 && finite(sensorHeight) && sensorHeight > 0,
      'focal length and sensor height must be positive millimeters'
    );
    const fov = 2 * Math.atan(numberValue(I.lensRatio(sensorHeight,focalLength)));
    check(fovOK(fov), 'lens must have a representable vertical field of view');
    return fov;
  }
  function focalLength(fov, sensorHeight = defaultSensorHeight) {
    check(fovOK(fov) && finite(sensorHeight) && sensorHeight > 0, 'invalid field of view or sensor height');
    const mm = numberValue(I.lensRatio(sensorHeight,Math.tan(fov / 2)));
    check(finite(mm) && mm > 0, 'lens must have a representable focal length');
    return mm;
  }
  function resolve(base = {}, override = {}) {
    const sensorHeight = override.sensorHeight ?? base.sensorHeight ?? defaultSensorHeight;
    check(finite(sensorHeight) && sensorHeight > 0, 'sensor height must be positive millimeters');
    if (override.fov !== undefined && override.focalLength !== undefined)
      check(
        I.consistent(+override.fov,fieldOfView(override.focalLength,sensorHeight)),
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
      Array.isArray(at) && at.length === 2 && at.every(x => finite(x) && I.within(x,0,1)),
      'composition is a normalized screen point [u,v]'
    );
    return at;
  }

  function camera(options = {}) {
    if (options.projection !== undefined && !['perspective', 'orthographic'].includes(options.projection) ||
        options.ortho !== undefined && typeof options.ortho !== 'boolean')
      throw new RangeError('Camera projection must be perspective or orthographic');
    return view({}, options);
  }

  function cameraTrack(definition, options = {}) {
    return K.cameraRig.compile(definition).sample(options.time ?? 0, {
      base: camera(options.base), shot: options.shot, channels: options.channels
    });
  }


  Object.assign(A,{camera,cameraTrack});
}
