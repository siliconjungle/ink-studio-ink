// Profile validation and buffer ownership follow ink-studio/src/camera-staging.js.
import * as selectors from './portlens-selectors.mjs';
const color=(rgb,k)=>({x:rgb[k],y:rgb[k+1],z:rgb[k+2]});
export function staging(I,S,lens,targets){
  const turn = 2 * Math.PI, halfTurn = Math.PI / 2;
  const finite = Number.isFinite;
  const between = (n, low, high) => finite(n) && low <= n && n <= high;
  const check = (ok, message) => { if (!ok) throw new RangeError('Camera staging: ' + message); };
  const keys = (value, allowed) => value && Object.getPrototypeOf(value) === Object.prototype &&
    Object.keys(value).every(key => allowed.includes(key));
  const pair = value => Array.isArray(value) && value.length === 2 && finite(value[0]) && finite(value[1]);
  const interval = (value, min, max) => pair(value) && I.interval(value[0],value[1],min,max);
  const flag = value => value === undefined || typeof value === 'boolean';
  const integer = (value, min, max) => Number.isSafeInteger(value) && between(value, min, max);

  const fieldOfView = lens.fieldOfView;

  function orbit(value, minimumDistance = 0) {
    if (value === undefined) return null;
    check(keys(value, ['yaw', 'pitch', 'distance']), 'invalid orbit constraints');
    const { yaw, pitch, distance } = value;
    check(yaw === undefined || interval(yaw, -1e6, 1e6) && yaw[1] - yaw[0] <= turn, 'yaw needs an increasing interval of at most one revolution');
    check(pitch === undefined || interval(pitch, -halfTurn, halfTurn), 'pitch must be within ±π/2');
    check(distance === undefined || interval(distance, minimumDistance, Infinity) && distance[0] > 0,
      'distance needs an increasing positive interval');
    return {
      ...(yaw && { yaw: yaw.slice() }), ...(pitch && { pitch: pitch.slice() }), ...(distance && { distance: distance.slice() })
    };
  }

  function constrain(camera, limits) {
    return lens.constrain(camera, limits);
  }

  function prepare(value) {
    if (value === undefined || value === false) return null;
    if (value === true) value = {};
    check(keys(value, ['orbit', 'guides', 'subjects', 'depthOfField']), 'invalid staging profile');
    const { guides = {}, subjects = [], depthOfField = [] } = value;
    check(keys(guides, ['safe', 'thirds', 'center']) && flag(guides.thirds) && flag(guides.center), 'invalid framing guides');
    const safe = Array.isArray(guides.safe) ? guides.safe : [guides.safe ?? .1, guides.safe ?? .1];
    check(pair(safe) && safe.every(n => n >= 0 && n < .5), 'safe margin must be in [0, .5) per axis');
    check(Array.isArray(subjects) && subjects.length <= 32, 'expected up to 32 framing subjects');
    const names = new Set();
    const rows = Array.from(subjects, subject => {
      check(keys(subject, ['id', 'select', 'minPixels', 'minWidth', 'minHeight']), 'invalid framing subject');
      const { id, select, minPixels = 1, minWidth = 1, minHeight = 1 } = subject;
      check(selectors.name(id) && !names.has(id) && [minPixels, minWidth, minHeight].every(n => integer(n, 1, 1e8)),
        'subject IDs must be unique and minimum pixel counts positive');
      names.add(id);
      return { id, select: selectors.prepare(select), minPixels, minWidth, minHeight };
    });
    check(depthOfField === false || Array.isArray(depthOfField) && depthOfField.length <= 16, 'expected up to 16 focus bands');
    const bands = Array.from(depthOfField || [], band => {
      check(keys(band, ['depth', 'radius', 'feather']), 'invalid focus band');
      const { depth, radius, feather = 0 } = band;
      check(interval(depth, 0, Infinity) && depth[0] < depth[1] && between(radius, 0, 8) &&
        between(feather, 0, (depth[1] - depth[0]) / 2), 'focus band needs a depth interval, radius in [0, 8] and a fitting feather');
      return {near:depth[0],far:depth[1],radius,feather};
    });
    const {ordered,overlap}=I.orderBands(bands);
    check(!overlap,'focus bands cannot overlap');
    return { orbit: orbit(value.orbit), guides: { safe: safe.slice(), thirds: guides.thirds ?? true, center: guides.center ?? false },
      subjects: rows, depthOfField: ordered.map(({near,far,radius,feather})=>({depth:[near,far],radius,feather})) };
  }

  function inspect(settings, world, { w, h, splatId }) {
    // Bounds use exclusive right and bottom edges on the actual owner buffer.
    const [sx, sy] = settings.guides.safe;
    const horizontal=I.safe(w,sx),vertical=I.safe(h,sy);
    const safe=[horizontal.x,vertical.x,horizontal.y,vertical.y];
    let boxes=settings.subjects.map(()=>({pixels:0,left:w,top:h,right:0,bottom:0}));
    if(boxes.length){
      const match=selectors.matchRows(targets,world,settings.subjects);
      const cache=new Map();
      for(let start=0;start<w*h;start+=1024){
        const batch=[];
        for(let i=start;i<Math.min(start+1024,w*h);i++){
          const owner=splatId[i];
          if(!owner||owner>world.count){batch.push(0);continue;}
          if(!cache.has(owner))cache.set(owner,match(owner-1));
          batch.push(cache.get(owner));
        }
        boxes=targets.inspect(batch,start,w,boxes);
      }
    }
    const subjects=settings.subjects.map(({id,minPixels,minWidth,minHeight},index)=>{
      const b=boxes[index];
      const issues=targets.issues(b,w,h,safe[0],safe[1],minPixels,minWidth,minHeight);
      return {id,pixels:b.pixels,bounds:b.pixels?[b.left,b.top,b.right,b.bottom]:null,
        minimum:{pixels:minPixels,width:minWidth,height:minHeight},issues};
    });
    return {width:w,height:h,safe,guides:settings.guides,subjects,ok:subjects.every(row=>!row.issues.length)};
  }

  function guideCommands(report, w = report.width, h = report.height) {
    const path = (points, color, closed = false) => ({ type: 'path', points, color, closed });
    const bounds = ([x0,y0,x1,y1], color) => {
      ({x:x0,y:x1}=I.guide(w,report.width,x0,x1));
      ({x:y0,y:y1}=I.guide(h,report.height,y0,y1));
      return path([[x0,y0],[x1,y0],[x1,y1],[x0,y1]], color, true);
    };
    const draw = [];
    if (report.guides.thirds) for (const i of [1,2]) {
      const x=I.third(w,i),y=I.third(h,i);
      draw.push(path([[x,0],[x,h]], '#ecf3fc55'), path([[0,y],[w,y]], '#ecf3fc55'));
    }
    if (report.guides.center) {
      const x=I.center(w),y=I.center(h);
      draw.push(path([[x.x,y.y],[x.z,y.y]], '#ecf3fcaa'),path([[x.y,y.x],[x.y,y.z]], '#ecf3fcaa'));
    }
    draw.push(bounds(report.safe, '#f7e6adbb'));
    for (const row of report.subjects) if (row.bounds) draw.push(bounds(row.bounds, row.issues.length ? '#ff906f' : '#9de8c0'));
    return draw;
  }

  function focus(frame, depth, bands, setback = 0, paletteResolved = false) {
    if (!bands.some(band => band.radius)) return frame;
    const { w, h, rgb, alpha } = frame, output = rgb.slice(), bandAt = new Uint8Array(w*h);
    for (let p = 0; p < depth.length; p++) {
      const z = depth[p] - setback;
      const band = bands.findIndex(({ depth: [near, far] }) => near <= z && z < far);
      if (band >= 0) bandAt[p] = band + 1;
    }
    let blurredPixels = 0;
    for (let p = 0; p < w*h; p++) {
      const band = bands[bandAt[p] - 1];
      if (!band?.radius || alpha?.[p] === 0) continue;
      const z = depth[p] - setback, [near, far] = band.depth;
      const radius=I.radius(z,near,far,band.radius,band.feather||0),limit=Math.ceil(radius);
      const tolerance=S.tolerance(z);
      const x = p % w, y = Math.floor(p / w), samples = [];
      let sum={x:0,y:0,z:0},total=0;
      for (let dy = Math.max(-limit,-y); dy <= Math.min(limit,h-1-y); dy++) {
        for (let dx = Math.max(-limit,-x); dx <= Math.min(limit,w-1-x); dx++) {
          const q = p + dy*w + dx;
          if (bandAt[p] !== bandAt[q] || Math.abs(depth[p] - depth[q]) > tolerance) continue;
          const weight = S.weight(radius,dx,dy,alpha?.[q] ?? 255);
          if (!weight) continue;
          const k = q*3;
          sum=I.accumulate(sum,color(rgb,k),weight); total+=weight;
          if (paletteResolved) samples.push(k);
        }
      }
      if (!total) continue;
      const average=I.mean(sum,total);
      const k = p*3;
      if (paletteResolved) {
        let best = k, error = Infinity;
        for (const q of samples) {
          const d = I.error(color(rgb,q),average);
          if (d < error) { best = q; error = d; }
        }
        output.set(rgb.subarray(best,best+3), k);
      } else {
        const c=I.rounded(average); output[k]=c.x; output[k+1]=c.y; output[k+2]=c.z;
      }
      if (output[k] !== rgb[k] || output[k+1] !== rgb[k+1] || output[k+2] !== rgb[k+2]) blurredPixels++;
    }
    return { ...frame, rgb: output, focusPixels: blurredPixels };
  }

  return {fieldOfView,focalLength:lens.focalLength,lens:lens.resolve,view:lens.view,
    composition:lens.composition,frameTarget:lens.target,orbit,constrain,prepare,inspect,guideCommands,focus};
}
