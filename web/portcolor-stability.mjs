// Host adapters for art-stability.js. Preserve sample and selector identity,
// typed-array views and user-supplied projection/inspection callbacks.
import {numberValue} from './numeric-values.mjs';
export function stability(I){
  const numbers=values=>values.map(numberValue);
  const origin = [0, 0, 0];
  const vector = value => Array.isArray(value) && value.length === 3 && Array.from(value).every(Number.isFinite);

  function pattern({ dither = 'screen', spacing = .08, origin: point = origin }) {
    if (typeof dither!=='string'||!Number.isFinite(spacing)||!vector(point)||!I.valid_pattern(dither,spacing,point))
      throw new RangeError('Invalid dither space, spacing or origin');
    return { dither, spacing, origin: point.slice() };
  }

  function prepare(definition, override, ditherSpaceOverride) {
    if (ditherSpaceOverride === undefined && (override === false || (override === undefined && !definition))) return null;
    function read(value) {
      if (value === true) return { snap: true };
      if (value === undefined || value === false || value === null) return {};
      if (typeof value !== 'object' || Array.isArray(value)) throw new TypeError('Expected pixel stability settings');
      return value;
    }
    const settings = { ...read(override === false ? undefined : definition), ...read(override) };
    const { snap = false, anchor = origin, resolve = 'native', threshold = .4, protect = [], targets = [] } = settings;
    if (typeof snap !== 'boolean' || !vector(anchor) ||
        !['native', 'coverage', 'clusters'].includes(resolve) || !Number.isFinite(threshold) || threshold <= 0 || threshold > 1 ||
        !Array.isArray(protect) || !Array.from(protect).every(value => typeof value === 'string' || Number.isSafeInteger(value)) ||
        !Array.isArray(targets) || targets.length > 64)
      throw new RangeError('Invalid pixel stability settings');
    const space = ditherSpaceOverride === undefined ? {} : { dither:ditherSpaceOverride };
    const main = pattern({ ...settings, ...space });
    const named = value => typeof value === 'string' && value.trim() || Number.isSafeInteger(value);
    const rules = Array.from(targets, row => {
      if (!row || Object.getPrototypeOf(row) !== Object.prototype ||
          Object.keys(row).some(key => !['object', 'material', 'dither', 'spacing', 'origin'].includes(key)))
        throw new TypeError('Invalid dither target');
      const { object, material } = row;
      if (object === undefined && material === undefined ||
          object !== undefined && !named(object) || material !== undefined && !named(material))
        throw new TypeError('A dither target needs an object or material name');
      return { ...pattern({ ...main, ...row, ...space }), object, material };
    });
    const anchorSpaces=new Set(I.anchors([main.dither,...rules.map(rule=>rule.dither)]));
    return {...main,snap,anchor:anchor.slice(),resolve,threshold,protect:new Set(protect.map(String)),rules,anchorSpaces};
  }
  function snapView(view,pixelsPerUnit,anchor){
    const out=view.slice();
    for(let i=0;i<2;i++)out[12+i]=numberValue(I.snap(anchor[0],anchor[1],anchor[2],view[i],view[i+4],view[i+8],view[i+12],pixelsPerUnit));
    return out;
  }
  function viewProjection(view){
    const basis=numbers(I.camera(+view[2],+view[6],+view[10]));
    return (x,y,z)=>numbers(I.project(basis,+x,+y,+z));
  }
  const key=value=>value===undefined?'':typeof value==='number'?'n'+value:typeof value==='string'?'s'+value:'?';
  function matching(settings,object,material){
    const rules=settings.rules;
    const id=I.matching(rules.map(r=>key(r.object)),rules.map(r=>key(r.material)),key(object),key(material));
    return id?rules[id-1]:settings;
  }
  function coordinates(rule,point,x,y,scale=1,project){
    if(!point||!rule||rule.dither==='screen'||(rule.dither==='view'&&!project))
      return numbers(I.screen(x,y,scale));
    const origin=rule.origin;
    const delta=numbers(I.relative(+point[0],+point[1],+point[2],+origin[0],+origin[1],+origin[2]));
    const view=rule.dither==='view';
    const [a,b,c]=view?project(...delta):delta;
    return numbers(I.coords(x,y,scale,+rule.spacing,+a,+b,view?0:+c,view));
  }
  function samplePoint(rule,sample){
    const source=I.point(rule?.dither??'',sample?.patternPosition!=null,!!sample?.ditherView);
    if(source===1)return sample.patternPosition;
    if(source===2)return sample?.position;
    if(source===3)return sample?.worldPosition;
  }
  function sampleCoordinates(rule, sample, x, y, scale) {
    return coordinates(rule, samplePoint(rule, sample), x, y, scale, sample?.ditherView);
  }

  const hasSurface = (passes, p) => passes &&
    I.surface(!!passes.depth,Number.isFinite(passes.depth?.[p]),!passes.depth&&!!passes.splatId?.[p]);

  function pixelRule(settings, passes, p) {
    return matching(settings, passes?.objects?.[passes.objectId?.[p]], passes?.materials?.[passes.materialId?.[p]]);
  }

  function placement(settings, passes, p, x, y, time) {
    const inherited = settings?.anchorSpaces.size ? pixelRule(settings, passes, p) : undefined;
    const region=I.offsets(p);
    const sample = hasSurface(passes, p) ? {
      position: passes.objectPosition?.subarray(...region),
      worldPosition: passes.position?.subarray(...region),
      normal: passes.normal?.subarray(...region),
      patternPosition: passes.ditherRest?.get(p), time,
      ditherView: passes.ditherView,
      footprint: passes.ditherFootprint && (space => passes.ditherFootprint(p, space))
    } : undefined;
    return { pixel: [x, y], sample, inherited };
  }

  function ditherCoordinates(settings, passes, p, x, y, explicit) {
    if (!(explicit || settings?.anchorSpaces.size) || !hasSurface(passes, p)) return [x, y];
    const rule = explicit ?? pixelRule(settings, passes, p);
    const rest=rule.dither==='object'&&passes.ditherRest?.get(p);
    const source=I.buffer_source(rule.dither,!!rest);
    if(!source)return [x,y];
    const point=source===1?rest:(source===2?passes.objectPosition:passes.position)?.subarray(...I.offsets(p));
    return coordinates(rule, point, x, y, 1, passes.ditherView);
  }

  function protectedPixel(settings, passes, p) {
    if (!settings || !passes) return false;
    const object = passes.objectId?.[p], material = passes.materialId?.[p];
    const objectLocked=object>0&&settings.protect.has(String(passes.objects[object]??object));
    const materialLocked=!objectLocked&&material>0&&settings.protect.has(String(passes.materials[material]??material));
    return I.protected_pixel(object??0,material??0,objectLocked,materialLocked);
  }

  function resolve(native, samples, settings, palette, pixelLook, dither, { local, grade, tone, inspect } = {}) {
    const { w, h, color, passes } = native, sw = samples.w;
    const rgb = new Uint8Array(w * h * 3), use = new Uint32Array(local?.output.packed.length ?? palette.length);
    const coverage = new Float32Array(w * h), detail = new Uint8Array(w * h);
    const weights=samples.passes.coverage,light=passes.emission;
    for(let y=0;y<h;y++)for(let x=0;x<w;x++){
      const [p,a,b,c,d,n]=I.addresses(x,y,w,h,sw);
      coverage[p]=numberValue(I.coverage(weights[a],weights[b],weights[c],weights[d]));
      const locked=!!(native.detail?.[p]||passes.protected?.[p]||protectedPixel(settings,passes,p));
      detail[p]=I.detail(locked,light?.[n]??0,light?.[n+1]??0,light?.[n+2]??0);
    }
    for(let y=0;y<h;y++)for(let x=0;x<w;x++){
      const [p,a,b,j,k,q,reverse,c]=I.addresses(x,y,w,h,sw);
      const [dx,dy]=ditherCoordinates(settings,passes,p,x,y);
      const rank=pixelLook.bayerRank(dx,dy),bias=numberValue(I.bias(rank,+dither));
      const trace=inspect?.pixel===p?{}:undefined;
      const localId=local?.at[reverse];
      const mode=I.resolve_mode(settings.resolve==='clusters',+settings.threshold,coverage[p],!!detail[p],!!localId,
        x>0?coverage[p-1]:-Infinity,x+1<w?coverage[p+1]:-Infinity,y>0?coverage[p-w]:-Infinity,y+1<h?coverage[p+w]:-Infinity);
      const nativeShade=numbers(I.shade(color[c],color[c+1],color[c+2],0));
      if(mode===3){
        const anchor = local.constraints?.[localId - 1]?.anchor;
        const [lx, ly] = anchor ? ditherCoordinates(null, passes, p, x, y, anchor) : [dx, dy];
        const index = pixelLook.localIndex(local, localId, nativeShade, lx, ly, !detail[p], x, y, trace);
        if (trace) inspect.local(local,localId,nativeShade,trace);
        use[index]++;
        const packed = local.output.packed[index];
        rgb.set(I.unpack(packed>>>0),q);
        continue;
      }
      let chosen=0,selectedShade=nativeShade;
      if(mode){
        const keys=[],votes=[],voteChoices=trace&&new Map();
        if(mode===2)for(const pos of [a,b,j,k]){
          const weight=weights[pos];
          if(!I.eligible(weight))continue;
          const offset=I.sample_offset(pos,sw,samples.h);
          const shade=palette[0].map((bg,i)=>numberValue(I.foreground(samples.color[offset+i],bg,weight,bias,!!samples.alpha)));
          const vote=trace&&{};
          const index=tone?pixelLook.toneIndex(tone,...shade,dx,dy,vote):pixelLook.nearest(shade,palette,true);
          keys.push(index);votes.push(weight);
          voteChoices?.set(index,{shade,trace:vote});
        }
        const nativeChoice=tone?pixelLook.toneIndex(tone,...nativeShade,dx,dy,trace):
          pixelLook.nearest(numbers(I.shade(color[c],color[c+1],color[c+2],bias)),palette,!detail[p]);
        chosen=I.winner(keys,votes,nativeChoice);
        if (trace && chosen !== nativeChoice) {
          const vote = voteChoices.get(chosen);
          selectedShade = vote.shade;
          trace.dither = vote.trace.dither;
          trace.method = 'coverage-vote';
        }
        if (trace && !tone && dither) trace.dither = {mode:'ordered-bias',pattern:'bayer',
          coordinates:[dx,dy],rank,strength:dither,bias};
      } else if (trace) trace.method = 'coverage-background';
      if (trace) {
        inspect.scene(selectedShade,
          inspect.colors,chosen,trace.method,trace);
      }
      use[chosen]++;
      const offset=chosen*3;
      const values=grade?[grade[offset],grade[offset+1],grade[offset+2]]:palette[chosen];
      rgb.set(numbers(I.bytes(values[0],values[1],values[2])),q);
    }
    return { w, h, rgb, use, detail, ...((local || tone) && { palette: local?.output.packed || tone.palette }) };
  }

  return Object.freeze({ prepare, pattern, snapView, viewProjection, ditherCoordinates, sampleCoordinates, samplePoint,
    placement, coordinates, matching, protectedPixel, resolve });
}
