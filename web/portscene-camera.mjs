import {numberValue} from './numeric-values.mjs';

// Only the scene node's single authored lens layer is exposed here.
export function cameras(I,{KIT:K},A){
  // Accessing a compiled function can load the entire scene module.
  // Keep the lens default local to this installation and resolve it on demand.
  let cachedFov;
  const defaultFov=()=>cachedFov??=I.defaultFov();
  const defaultSensorHeight=24;
  const finite = Number.isFinite;
  const check = (ok, message) => {
    if (!ok) throw new RangeError('Camera lens: ' + message);
  };
  const fovOK = fov => finite(fov) && I.validFov(fov);
  function resolve(options) {
    const sensor=options.sensorHeight??defaultSensorHeight;
    check(finite(sensor)&&sensor>0,'sensor height must be positive millimeters');
    const focal=options.focalLength,hasFocal=focal!==undefined;
    const changeSensor=options.sensorHeight!==undefined,hasFov=options.fov!==undefined;
    const fov=options.fov??defaultFov();
    if(hasFocal)check(finite(focal)&&focal>0,'focal length and sensor height must be positive millimeters');
    else check(fovOK(fov),'vertical field of view must be in (0, pi)');
    const lens=I.sceneLens(sensor,changeSensor,hasFocal?defaultFov():fov,hasFov,focal??0,hasFocal);
    check(fovOK(numberValue(lens.fov)),'lens must have a representable vertical field of view');
    if(hasFov&&hasFocal)check(I.consistent(+options.fov,lens.fov),'choose field of view or focal length');
    const focusDistance=options.focusDistance??undefined;
    check(focusDistance===undefined||finite(focusDistance)&&focusDistance>0,'focus distance must be positive');
    const mm=numberValue(lens.focalLength);
    check(finite(mm)&&mm>0,'lens must have a representable focal length');
    return {...lens,...(focusDistance!==undefined&&{focusDistance})};
  }
  function view(options) {
    const lens=resolve(options);
    // Preserve the base camera's key order through the authored override.
    const out={target:[0,0,0],dist:12,yaw:0,pitch:0,fov:lens.fov,sensorHeight:lens.sensorHeight,
      focalLength:lens.focalLength,...options,...lens};
    if(options.projection!==undefined&&options.ortho===undefined)out.ortho=options.projection==='orthographic';
    if(out.ortho===undefined)out.ortho=out.projection==='orthographic';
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
    return view(options);
  }

  function cameraTrack(definition, options = {}) {
    return K.cameraRig.compile(definition).sample(options.time ?? 0, {
      base: camera(options.base), shot: options.shot, channels: options.channels
    });
  }


  Object.assign(A,{camera,cameraTrack});
}
