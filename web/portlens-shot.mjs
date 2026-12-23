import {point as vec,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

function checked(row){
  if(!row.every(Number.isFinite))throw new RangeError('Color conversion needs finite RGB components');
  return row;
}
function channels(I,L,load){
  const names=['key','sky','bounce','emission','shadow'];
  const empty={};
  const record=value=>value&&Object.getPrototypeOf(value)===Object.prototype;
  const fields=(value,keys)=>record(value)&&Object.keys(value).every(key=>keys.includes(key));
  const range=(n,a,b)=>Number.isFinite(n)&&n>=a&&n<=b;
  const vector=value=>Array.isArray(value)&&value.length===3&&Array.from(value).every(Number.isFinite);
  function ramp(raw, name) {
    const shadow=name==='shadow', limit=shadow?1:64;
    if(raw===false)return shadow ? ()=>1 : ()=>[0,0,0];
    if(!fields(raw,shadow?['stops','interpolation']:['stops','interpolation','gain','tint']))
      throw new TypeError('Invalid '+name+' lighting ramp');
    const { stops, interpolation, gain=1, tint }=raw;
    if(!range(gain,0,8)||tint!==undefined&&(typeof tint!=='string'||!/^#[0-9a-f]{6}$/i.test(tint))||
        interpolation!==undefined&&!load('ColorCurves').modes.includes(interpolation))
      throw new RangeError('Invalid '+name+' lighting gain, tint or interpolation');
    let sample;
    if(stops!==undefined) {
      if(!Array.isArray(stops)||stops.length<2||stops.length>16||
          !Array.from(stops).every(row=>Array.isArray(row)&&row.length===2&&row.every(n=>range(n,0,limit))) ||
          stops[0][0]!==0||(!shadow&&stops[0][1]!==0)||shadow&&stops.at(-1)[0]!==1)
        throw new RangeError('Invalid '+name+' lighting ramp stops');
      sample=load('ColorCurves.scalar')({stops,interpolation},shadow);
    }
    if(shadow) {
      if(!sample)throw new TypeError('A shadow ramp needs visibility stops from 0 to 1');
      return sample;
    }
    const color=tint===undefined ? [1,1,1] : [1,3,5].map(i=>I.tint(parseInt(tint.slice(i,i+2),16)));
    return rgb=>{
      const input=L.luma(rgb),adjust=!!sample && input>0;
      const scale=I.scale(input,adjust?sample(input):0,adjust,gain);
      return rgb.map((value,i)=>numberValue(L.grade(value,scale,color[i])));
    };
  }

  function list(value, name, read) {
    if(value===undefined||value===false)return [];
    if(!Array.isArray(value)||value.length>32)throw new RangeError(name+' needs up to 32 rules');
    return Array.from(value,read);
  }

  function prepare({channels,shadeNormals,shadowBands,spill}) {
    const Targets=load('TargetSelectors'),Shadow=load('KIT.shadowArt');
    if(channels!==undefined && channels!==false && !fields(channels,names))
      throw new TypeError('Use key, sky, bounce, emission or shadow lighting channels');
    const curves=Object.fromEntries(Object.entries(channels||{}).map(([name,value])=>[name,ramp(value,name)]));
    const normals=list(shadeNormals,'Shot shading normals',row=>{
      if(!fields(row,['select','normal','strength'])||!vector(row.normal)||!Number.isFinite(numberValue(I.norm(vec(row.normal))))||
          numberValue(I.norm(vec(row.normal)))<1e-8||!range(row.strength??1,0,1))
        throw new RangeError('Shot shading normals need a target, a nonzero XYZ normal and optional strength 0–1');
      const length=numberValue(I.norm(vec(row.normal)));
      return {select:Targets.prepare(row.select),normal:row.normal.map(n=>L.normalize(n,length)),strength:row.strength??1};
    });
    const bands=list(shadowBands,'Shot shadow bands',row=>{
      if(!fields(row,['select','bias','steps'])||!range(row.bias??0,-1,1)||
          row.steps!==undefined&&(!Number.isInteger(row.steps)||!range(row.steps,2,16)))
        throw new RangeError('Shot shadow bands need a target, bias −1–1 and optional 2–16 steps');
      return {select:Targets.prepare(row.select),bias:row.bias??0,steps:row.steps};
    });
    const ids=new Set();
    const spillRows=list(spill,'Shot spill',row=>{
      if(!fields(row,['id','receive','bounds','gain'])||!Targets.name(row.id)||ids.has(row.id)||!range(row.gain??1,0,4))
        throw new RangeError('Shot spill needs a unique emitter ID and optional gain 0–4');
      ids.add(row.id);
      const {bounds}=row;
      if(bounds!==undefined&&(!fields(bounds,['min','max','feather'])||!vector(bounds.min)||!vector(bounds.max)||
          bounds.min.some((n,i)=>n>=bounds.max[i])||!range(bounds.feather??0,0,400)))
        throw new RangeError('Shot spill bounds need ordered XYZ coordinates and optional feather');
      return [row.id,{receive:Shadow.prepare({receive:row.receive})?.receive,gain:row.gain??1,
        ...(bounds&&{bounds:{min:bounds.min.slice(),max:bounds.max.slice(),feather:bounds.feather??0}})}];
    });
    return Object.keys(curves).length||normals.length||bands.length||spillRows.length ?
      {curves,normals,bands,spill:new Map(spillRows)} : null;
  }

  function bind(art,world) {
    if(!art)return;
    const Targets=load('TargetSelectors'),Shadow=load('KIT.shadowArt');
    const {curves,normals,bands,spill}=art, targets=Targets.index(world), cache=new WeakMap();
    function target(row) {
      return row && typeof row==='object' ? row : row>=0 ? targets.row(row) : empty;
    }
    function matches(row) {
      const subject=target(row);
      if(!cache.has(subject))cache.set(subject,{
        normals:normals.filter(rule=>Targets.matches(rule.select,subject)),
        band:bands.findLast(rule=>Targets.matches(rule.select,subject))
      });
      return cache.get(subject);
    }
    return {curves,
      ...(normals.length&&{normal(row,base){
        let n=base;
        for(const {normal,strength} of matches(row).normals) {
          if(!strength)continue;
          n=n.constructor.from(xyz(I.blend(vec(n),vec(normal),strength)));
          const length=I.norm(vec(n));
          n=length>1e-8 ? n.map(value=>L.normalize(value,length)) : base;
        }
        return n;
      }}),
      ...(bands.length&&{band(row,value){
        const band=matches(row).band;
        if(!band)return value;
        return I.band(value,band.bias,band.steps??0);
      }}),
      ...(spill.size&&{spill(light,row,point){
        const rule=spill.get(light.id);
        if(!rule)return 1;
        if(!Shadow.allows(rule.receive,target(row)))return 0;
        if(!rule.bounds)return rule.gain;
        const {min,max,feather}=rule.bounds;
        return I.spill(vec(point),vec(min),vec(max),feather,rule.gain);
      }})
    };
  }

  return {prepare,bind};
}

export function shotLighting(I,L,load){
  const Channels=channels(I,L,load);
  const format = 'ink-studio/shot-lighting', roles = ['key', 'fill', 'rim'];
  const record = value => value && Object.getPrototypeOf(value) === Object.prototype;
  const fields = (value, names) => Object.keys(value).every(name => names.includes(name));
  const vector = value => Array.isArray(value) && value.length === 3 && Array.from(value).every(Number.isFinite);
  const unnamed = Object.freeze({});

  function prepare(definition, { time = 0 } = {}) {
    if (definition === false || definition === undefined) return null;
    if (!Number.isFinite(time) || !record(definition) ||
        !fields(definition, ['format', 'version', ...roles, 'negativeFill', 'exposureEV', 'bounceEV', 'channels', 'shadeNormals', 'shadowBands', 'spill']) ||
        (definition.format !== undefined || definition.version !== undefined) &&
        (definition.format !== format || definition.version !== 1))
      throw new TypeError('Expected version 1 shot lighting settings with key, fill, rim or negativeFill');
    const { exposureEV = 0, bounceEV = 0 } = definition;
    if (!Number.isFinite(exposureEV) || Math.abs(exposureEV) > 4)
      throw new RangeError('Shot surface exposure needs a value from -4 to 4 EV');
    if (!Number.isFinite(bounceEV) || Math.abs(bounceEV) > 4)
      throw new RangeError('Shot probe bounce needs a value from -4 to 4 EV');
    const Area=load('AreaLights'),Shadow=load('KIT.shadowArt');
    const positive = [];
    for (const role of roles) {
      const value = definition[role];
      if (value === undefined || value === false) continue;
      if (!record(value) || ['id', 'visible', 'reflection', 'volumeIntensity'].some(key => Object.hasOwn(value, key)))
        throw new TypeError('Shot ' + role + ' needs shaped light settings and optional receiver and caster masks');
      const { receive, cast, ...emitter } = value;
      const masks = Shadow.prepare({ receive, cast });
      const [light] = Area.prepare([{
        shadows: role === 'key', ...emitter, id: role, visible: false, reflection: false, volumeIntensity: 0
      }], { time });
      if (light.intensity) positive.push({ light, receive: masks?.receive, cast: masks?.cast });
    }
    let negative;
    if (definition.negativeFill !== undefined && definition.negativeFill !== false) {
      const value = definition.negativeFill;
      if (!record(value) || !fields(value, ['at', 'radius', 'strength', 'receive']))
        throw new TypeError('Negative fill needs a position, radius, strength and optional receiver mask');
      const { at, radius = 3, strength: rawStrength = .5, receive } = value;
      const point = typeof at === 'function' ? at(time) : at;
      const strength = typeof rawStrength === 'function' ? rawStrength(time) : rawStrength;
      if (!vector(point) || !Number.isFinite(radius) || radius <= 0 ||
          !Number.isFinite(strength) || strength < 0 || strength > 1)
        throw new RangeError('Negative fill needs finite XYZ, a positive radius and strength from 0 to 1');
      const masks = Shadow.prepare({ receive });
      if (strength) negative = { at: point.slice(), radius, strength, receive: masks?.receive };
    }
    const art=Channels.prepare(definition);
    return positive.length || negative || exposureEV || bounceEV || art
      ? { positive, negative, exposure:I.exposure(exposureEV), ...(bounceEV&&{bounceScale:I.exposure(bounceEV)}), ...(art&&{art}) } : null;
  }

  function frame(authored, override, time) {
    return prepare(override === undefined || override === true ? authored : override, { time });
  }

  function needsCasters(definition) {
    if (!definition) return false;
    return roles.some(role=>{
      const light=definition[role];
      return I.needsCasters(role==='key',!!light,light?.shadows===true,light?.shadows===false,light?.intensity===0);
    });
  }

  function bind(rig, world, data, alpha, art=Channels.bind(rig?.art,world)) {
    if (!rig) return null;
    const Area=load('AreaLights'),Target=load('TargetSelectors'),Shadow=load('KIT.shadowArt');
    const { positive, negative, exposure } = rig;
    const targets = positive.some(entry => entry.receive || entry.cast) || negative?.receive ? Target.index(world) : null;
    const casters = positive.some(entry => entry.light.shadows) ? Area.staticSources(world, data, alpha) : [];
    const byLight = new Map();
    for (const { light, cast } of positive) {
      if (!light.shadows) continue;
      byLight.set(light, !cast ? casters : casters.filter(source =>
        [...source.rows.values()].every(ranges => ranges.every(([start, end]) => {
          for (let i = start; i < end; i++) if (!Shadow.allows(cast, targets.row(i))) return false;
          return true;
        }))));
    }
    const shadow = casters.length ? (origin, direction, stop, light) =>
      Area.occludes(byLight.get(light) ?? [], origin, direction, stop) : undefined;
    const masks = new WeakMap();
    const shapedKey=art?.curves.key || art?.curves.shadow || art?.band;
    function receiver(row) {
      const target = row && typeof row==='object' ? row : row >= 0 ? targets?.row(row) ?? unnamed : unnamed;
      if (!masks.has(target)) {
        const lights=positive.filter(entry=>Shadow.allows(entry.receive,target)).map(entry=>entry.light);
        masks.set(target,{
          lights,
          ...(shapedKey&&{keys:lights.filter(light=>light.id==='key'),other:lights.filter(light=>light.id!=='key')}),
          negative:negative&&Shadow.allows(negative.receive,target)?negative:null
        });
      }
      return masks.get(target);
    }
    return {
      exposure,
      receives(row) {
        const layer = receiver(row);
        return I.receives(exposure,layer.lights.length,!!layer.negative);
      },
      sample(row, point, normal, out, biasNormal=normal) {
        const layer = receiver(row), shadeNormal=art?.normal?.(row,normal) ?? normal;
        if(layer.keys?.length){
          Area.evaluate(layer.other,point,shadeNormal,out,{shadow,biasNormal});
          const key=[0,0,0];
          Area.evaluate(layer.keys,point,shadeNormal,key,{shadow,biasNormal,
            incidence:art.band && ((light,value)=>art.band(row,value)), visibility:art.curves.shadow});
          const graded=art.curves.key?.(key) ?? key;
          const values=xyz(I.add(vec(out),vec(graded)));
          for(let c=0;c<3;c++)out[c]=values[c];
        } else if(layer.lights.length)Area.evaluate(layer.lights,point,shadeNormal,out,{shadow,biasNormal});
        else out.fill(0);
        if (!layer.negative) return 1;
        const {at,strength,radius}=layer.negative;
        return I.retention(vec(at),vec(point),vec(shadeNormal),strength,radius);
      }
    };
  }

  function shade(rgb, gains) {
    if(![rgb[0],rgb[1],rgb[2]].every(Number.isFinite))
      throw new RangeError('Color conversion needs finite RGB components');
    return checked(xyz(I.shade(vec(rgb),vec([+gains[0],+gains[1],+gains[2]]))));
  }

  // WebGL applies the same contribution at each posed splat centre through its relight table.
  function rows(world, rig, sampleFrame, base, reuse) {
    if (!rig || !world.count) return base;
    const light = bind(rig, world), { data, count } = world;
    const result = reuse?.length === count * 4 ? reuse : new Float32Array(count * 4);
    if (base) result.set(base);
    else result.fill(0);
    const gain = [0, 0, 0];
    let active = false;
    for (let i = 0; i < count; i++) {
      const q = 16 * i, at = 4 * i;
      if(!I.eligible(data[q+3],data[q+11],!!world.opticalSplats?.[i*12+3])||!light.receives(i))continue;
      const surface = sampleFrame(i);
      if (!surface.normal) continue;
      const retention = light.sample(i, surface.position(), surface.normal, gain);
      if(!I.active(retention,light.exposure,vec(gain)))continue;
      const prior=base?.[at+3]?vec([base[at],base[at+1],base[at+2]]):{x:1,y:1,z:1};
      const row=checked(I.row(data[q+7],prior,vec(gain),retention,light.exposure));
      for(let c=0;c<4;c++)result[at+c]=row[c];
      active = true;
    }
    return active ? result : base;
  }

  return {prepare,frame,needsCasters,bind,rows,shade};
}
