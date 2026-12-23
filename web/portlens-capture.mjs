// Atlas ownership, surface bindings and shared frame identity stay on the host.
import {numberValue} from './numeric-values.mjs';
const frameOptions=value=>value&&[Object.prototype,null].includes(Object.getPrototypeOf(value));
const byte=data=>data instanceof Uint8Array||data instanceof Uint8ClampedArray;
const positive=n=>Number.isSafeInteger(n)&&n>0;
function validateImage(source) {
  const { w, h, rgba, rgb, alpha } = source ?? {};
  if (!positive(w) || !positive(h)) throw new RangeError('A composite source needs positive integer dimensions');
  const length = w * h;
  if (rgba !== undefined ? !byte(rgba) || rgba.length !== length * 4 :
    !byte(rgb) || rgb.length !== length * 3 || alpha !== undefined && (!byte(alpha) || alpha.length !== length))
    throw new TypeError('A composite source needs top-down RGBA bytes, or RGB and optional alpha bytes');
  return source;
}

function atlas(I,load){
  function render(world,frame){
    const {width:w,height:h,time:t,camera,cameraSnapshot,...settings}=frame;
    if(cameraSnapshot!==undefined||camera?.pose!==undefined)
      throw new TypeError('Headless camera atlas views use orbit camera settings');
    const mode=I.ortho(camera?.ortho!=null,camera?.projection!==undefined,
      typeof camera?.projection==='string'?camera.projection:'');
    const ortho=[camera?.ortho,settings.ortho,true,false][mode];
    return load('studio.render')(world,{...settings,...camera,ortho,w,h,t,px:1});
  }
  function create(plan, backend) {
    const { width, height, definitions, tiles, maxViewsPerFrame, maxPixelsPerFrame } = plan;
    const byId = new Map(definitions.map(({ tile, index }) => [tile.id, index]));
    const times = new Array(tiles.length), versions = tiles.map(() => 0), cache = new Map();
    const captured = new Map();
    let currentTime, next = 0, disposed = false, busy = false;

    function alive() {
      if (disposed) throw new Error('The camera atlas has been disposed');
    }

    function indexOf(id) {
      const index = byId.get(id);
      if (index === undefined) throw new RangeError('Unknown camera atlas view: ' + id);
      return index;
    }

    function reset() {
      alive();
      if (busy) throw new Error('Cannot reset a camera atlas during capture');
      backend.clear();
      currentTime = undefined;
      next = 0;
      times.fill(undefined);
      cache.clear();
      captured.clear();
      for (let i = 0; i < versions.length; i++) versions[i]++;
    }

    function capture(world, { time = world?.lookSnapshot?.time ?? 0, frame = {} } = {}) {
      alive();
      if (busy) throw new Error('Cannot capture a camera atlas recursively');
      if (!world || !Number.isFinite(time) || !frameOptions(frame))
        throw new TypeError('Camera capture needs a world, finite time and frame options');
      const rewound=I.rewind(currentTime!==undefined,currentTime??0,time);
      if (rewound) reset();
      currentTime = time;
      const start = next, updated = [], deferred = [];
      let pixels = 0;
      busy = true;
      try {
        const order=I.schedule(tiles.map(({width,height,fps},i)=>({
          width,height,fps,captured:times[i]!==undefined,time:times[i]??0
        })),start,time,maxViewsPerFrame,maxPixelsPerFrame);
        for(const step of order){
          const {index}=step;
          const {tile,frame:settings,source,signal}=definitions[index];
          if(step.defer){
            next=step.next;
            deferred.push(tile.id);
            continue;
          }
          next = index;
          const view = typeof settings === 'function' ? settings({ world, time, tile }) : settings;
          if (view !== undefined && !frameOptions(view)) throw new TypeError('Camera view options must be an object');
          const options = {
            composite: false, renderGraph: false, inspection: false, afterimages: false, ...frame, ...view,
            damp: false, resetTransparency: true, resetRenderHistory: true, changedRows: undefined,
            ...((frame.camera || view?.camera) && { camera: { ...frame.camera, ...view?.camera } }),
            width: tile.width, height: tile.height, time
          };
          let packet;
          if (source) {
            const output = source({world,time,tile,frame:options});
            if (!load('KIT.renderOutputs.is')(output) || output.width!==tile.width || output.height!==tile.height)
              throw new TypeError('Camera atlas source must return shared render outputs sized to its tile: ' + tile.id);
            packet = load('KIT.renderOutputs.snapshot')(output);
          }
          backend.capture(world, options, tile, signal, packet);
          if (packet) captured.set(index,packet);
          times[index] = time;
          versions[index]++;
          cache.delete(tile);
          cache.delete(null);
          pixels=step.pixels;
          updated.push(tile.id);
          next=step.next;
        }
      } finally {
        busy = false;
      }
      return { updated, deferred, pixels, rewound };
    }

    function readCached(tile) {
      alive();
      if (!cache.has(tile)) cache.set(tile, backend.read(tile ?? { x: 0, y: 0, width, height }));
      return cache.get(tile);
    }

    function read(id) {
      const image = readCached(id === undefined ? null : tiles[indexOf(id)]);
      return { ...image, rgba: image.rgba.slice() };
    }

    function layer(id, settings = {}) {
      alive();
      const tile = id === undefined ? null : tiles[indexOf(id)];
      const source = () => readCached(tile);
      return { ...settings, resolution: tile ? [tile.width, tile.height] : [width, height], source };
    }

    function bindSurface(atlas, id, region) {
      alive();
      const index = indexOf(id), tile = tiles[index];
      if (region?.width !== tile.width || region?.height !== tile.height)
        throw new RangeError('Camera feed and sprite surface region must have matching dimensions');
      let version;
      return () => {
        alive();
        if (version === versions[index]) return false;
        load('SpriteSurface.update')(atlas, region, readCached(tile));
        version = versions[index];
        return true;
      };
    }

    return Object.freeze({ width, height, tiles, capture, read, layer, bindSurface, reset,
      outputs(id) {
        alive();
        const packet = captured.get(indexOf(id));
        return packet ? load('KIT.renderOutputs.snapshot')(packet) : null;
      },
      pick(id,u,v,settings) {
        alive();
        const packet = captured.get(indexOf(id));
        return packet ? load('KIT.renderOutputs.pickUV')(packet,u,v,settings) : null;
      },
      lastCapture(id) { alive(); return times[indexOf(id)]; },
      dispose() {
        if (disposed) return;
        if (busy) throw new Error('Cannot dispose a camera atlas during capture');
        disposed = true;
        cache.clear();
        captured.clear();
        backend.dispose?.();
      }
    });
  }

  function raster(options, render) {
    const plan = load('KIT.cameraAtlas.prepare')(options), { width, height } = plan;
    const pixels = new Uint8Array(width * height * 4);
    return create(plan, {
      clear() { pixels.fill(0); },
      capture(world, frame, tile, signal, packet) {
        const image = packet ? load('KIT.renderOutputs.image')(packet) : validateImage(render(world,frame));
        const { w, h } = image;
        if (w !== tile.width || h !== tile.height) throw new RangeError('Camera capture dimensions must match the tile');
        const { rgb, rgba, alpha } = signal ? load('KIT.cameraAtlas.video.filter')(image, signal, frame.time) : image;
        for(const {start,local} of I.rows(tile.x,tile.y,w,h,width)){
          if(rgba)pixels.set(rgba.subarray(local*4,(local+w)*4),start);
          else pixels.set(I.rgba(Array.from(rgb.subarray(local*3,(local+w)*3)),
            alpha?Array.from(alpha.subarray(local,local+w)):[]),start);
        }
      },
      read({x,y,width:w,height:h}){
        const rgba=new Uint8Array(w*h*4);
        for(const {start,end,local} of I.rows(x,y,w,h,width))rgba.set(pixels.subarray(start,end),local*4);
        return { w, h, rgba };
      }
    });
  }

  return options=>raster(options,render);
}

function groupsAPI(I,load){
  const groupId = id => typeof id === 'string' && /^[a-z][a-z0-9-]{0,47}$/.test(id) && !['base','reference'].includes(id);
  const memberId = id => typeof id === 'string' && /^(area|spot|point|shot|spill):\S(?:.*\S)?$/.test(id) && id.length <= 262;
  const shotRoles = ['key','fill','rim','negativeFill'];

  function settings(groups) {
    if (groups === undefined || groups === false) return [];
    if (!Array.isArray(groups) || !groups.length || groups.length > 8) throw new TypeError('Use 1–8 named light groups');
    const names = new Set(), members = new Set();
    return Array.from(groups, row => {
      if (!row || Object.getPrototypeOf(row) !== Object.prototype ||
          Object.keys(row).some(key=>!['id','lights'].includes(key)) || !groupId(row.id) || names.has(row.id) ||
          !Array.isArray(row.lights) || !row.lights.length || row.lights.length > 64)
        throw new TypeError('Light groups need unique IDs and 1–64 named light members');
      names.add(row.id);
      for (const light of row.lights) {
        if (!memberId(light) || members.has(light)) throw new TypeError('Light group members must be unique qualified light names');
        members.add(light);
      }
      return {id:row.id, lights:row.lights.slice()};
    });
  }

  function lightOptions(world, view, groups) {
    const area = view.areaLights === true ? world.areaLights : view.areaLights ?? world.areaLights;
    const volume = view.volumeLighting ?? world.volumeLighting;
    const shot = view.shotLighting === true ? world.shotLighting : view.shotLighting ?? world.shotLighting;
    const spill = view.emissiveFinishes ?? world.emissiveFinishes;
    const available = new Map();
    function register(type, id) {
      if (typeof id !== 'string' || !id.trim()) return;
      const key = type+':'+id;
      available.set(key,(available.get(key) ?? 0)+1);
    }
    for (const row of area || []) register('area',row.id);
    for (const row of volume?.spots || []) register('spot',row.id);
    for (const row of volume?.points || []) register('point',row.id);
    register('point',volume?.point?.id);
    for (const role of shotRoles) if (shot?.[role]) register('shot',role);
    if (area !== false) for (const row of spill || []) if (row.spill) register('spill',row.id);
    const selected = new Set(groups.flatMap(group=>group.lights));
    for (const light of selected)
      if (available.get(light) !== 1) throw new RangeError('Light group member must name one configured light: '+light);
    const order=new Map();
    groups.forEach((g,i)=>g.lights.forEach(key=>order.set(key,i+1)));
    const lights=Array.from(order.keys());
    return stage=>{
      const enabled=I.enabled(Array.from(order.values()),stage);
      const keep=(type,id)=>enabled[lights.indexOf(type+':'+id)]??true;
      return {
        areaLights: Array.isArray(area) ? area.map(row=>keep('area',row.id) ? row : {...row,intensity:0,volumeIntensity:0}) : area,
        volumeLighting: volume && { ...volume,
          ...(volume.point && !keep('point',volume.point.id) && {point:null}),
          ...(volume.points && {points:volume.points.filter(row=>keep('point',row.id))}),
          ...(volume.spots && {spots:volume.spots.filter(row=>keep('spot',row.id))})
        },
        shotLighting: shot && { ...shot, ...Object.fromEntries(shotRoles.filter(role=>!keep('shot',role)).map(role=>[role,false])) },
        emissiveFinishes: Array.isArray(spill) ? spill.map(row=>keep('spill',row.id) ? row : {...row,spill:false}) : spill
      };
    };
  }

  function captureLightGroups(world, { groups, view = {} } = {}) {
    const plan = settings(groups);
    if (!plan.length) throw new TypeError('Light capture needs named groups');
    const select = lightOptions(world,view,plan);
    // These are matched raw lighting plates. Each evaluation uses the same pose
    // and camera, with temporal feedback and final screen treatments disabled.
    const options = { ...view, raw:true, transparent:view.transparent ?? true, passes:false, captureLightPlate:true,
      renderGraph:false, composite:false, renderGrid:false, inspection:false, shutter:false, afterimages:false,
      cameraGuides:false, objectMattes:false, captureMotion:false, capturePartMotion:false,
      artHistory:undefined, renderHistory:undefined, volumeHistory:undefined, afterimageHistory:undefined,
      transparencyHistory:undefined, motionalCoverageHistory:undefined, partMotionHistory:undefined,
      lookInputSession:undefined, shotFrame:undefined, cameraFrame:undefined, fragmentProbe:undefined,
      pick:undefined, lookAudit:false, captureColorStages:false, captureQuantization:false };
    let stage=0;
    function sample() {
      const frame = load('studio.render')(world,{...options,...select(stage)});
      const data = frame.lightPlate;
      if (!data) throw new Error('The renderer did not supply the raw lighting plate');
      if (data.length > 4_000_000) throw new RangeError('Light group plates support up to one million pixels');
      for(let i=0;i<data.length;i+=16384){
        const values=I.plate(Array.from(data.slice(i,i+16384)));
        for(let j=0;j<values.length;j++)data[i+j]=numberValue(values[j]);
      }
      return {width:frame.w,height:frame.h,channels:4,data};
    }
    const base = sample(), layers = [];
    let previous = base;
    for (const group of plan) {
      stage++;
      const current = sample();
      if (current.width !== base.width || current.height !== base.height) throw new Error('Light group art grids differ');
      const data=new Float32Array(current.data.length);
      for(let i=0;i<data.length;i+=16384)
        data.set(I.difference(Array.from(current.data.slice(i,i+16384)),Array.from(previous.data.slice(i,i+16384))).map(numberValue),i);
      layers.push({...group,value:{...current,data}});
      previous = current;
    }
    return {base,reference:previous,groups:layers};
  }

  return captureLightGroups;
}
export function captures(I,load){
  return {createCameraAtlas:atlas(I,load),captureLightGroups:groupsAPI(I,load)};
}
