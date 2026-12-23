const record = value => value && Object.getPrototypeOf(value) === Object.prototype;
const id = value => typeof value === 'string' && /^[a-z][a-z0-9-]{0,63}$/.test(value);
const native = n => typeof n === 'number' && Number.isSafeInteger(n * 2) && Math.abs(n) <= 8192;
const pair = (value, check) => Array.isArray(value) && value.length === 2 && Array.from(value).every(check);
const signatures = { grid:['step'], axis:['axis'], pivot:[], registration:[] };

export function guides(guides = [], frames, coordinate=native) {
  if (!Array.isArray(guides) || guides.length > 256)
    throw new TypeError('Pixel guides need a list of at most 256 entries');
  const names = new Set();
  for (const guide of guides) {
    if (!record(guide) || !Object.hasOwn(signatures,guide.kind) || !id(guide.id) || names.has(guide.id) ||
        guide.frame !== undefined && !frames?.has(guide.frame) ||
        guide.label !== undefined && (typeof guide.label !== 'string' || !guide.label.trim()) ||
        !Object.keys(guide).every(key => ['id','kind','frame','label','at',...signatures[guide.kind]].includes(key)))
      throw new TypeError('Pixel guides need unique IDs, known kinds, and an optional known frame');
    if (guide.kind === 'axis') {
      if (!['x','y'].includes(guide.axis) || !coordinate(guide.at))
        throw new TypeError('An axis guide needs x or y and a native coordinate');
    } else if (guide.kind === 'grid') {
      if (!pair(guide.at,n => coordinate(n) && Number.isInteger(n)) ||
          !pair(guide.step,n => Number.isSafeInteger(n) && n >= 1 && n <= 8192))
        throw new TypeError('A grid guide needs an integer origin and positive integer steps');
    } else if (!pair(guide.at,coordinate)) {
      throw new TypeError('Pivots and registration guides need a pair of native coordinates');
    }
    names.add(guide.id);
  }
  return guides;
}

export function installGuides({ink,provide}){
  const I=ink('portpixel_guides');
  const position=([x,y])=>({x,y});
  const tuple=({x,y})=>[x,y];
  function active(list=[],frame){
    const scope=list.map(g=>g.frame===undefined?0:g.frame===frame?1:2);
    return I.active(scope).map(i=>{const {frame,...guide}=list[i];return guide;});
  }
  function snap(list,point,{width,height,radius=1}={}){
    if(![width,height].every(n=>Number.isSafeInteger(n)&&n>0)||!pair(point,Number.isFinite)||
       !Number.isFinite(radius)||radius<0||radius>32)
      throw new TypeError('Snap needs native dimensions, a finite point and a radius from 0 to 32 pixels');
    const entries=Array.from(list,({id,kind,axis='',at,step=[0,0]})=>
      ({id,kind,axis,at:kind==='axis'?{x:at,y:0}:position(at),step:position(step)}));
    const result=I.snap(entries,position(point),width,height,radius),hits={};
    for(const key of ['point','x','y'])if(result[key])hits[key]=result[key];
    return {at:tuple(result.at),position:tuple(result.pos),hits};
  }
  provide('KIT.pixelGuides.prepare',(list,frames)=>guides(list,frames,n=>typeof n==='number'&&I.coordinate(n,false)));
  provide('KIT.pixelGuides.active',active);
  provide('KIT.pixelGuides.snap',snap);
}
