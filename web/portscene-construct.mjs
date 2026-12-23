// Public contracts from p65-support-graph, p66-construction-constraints and
// p66-polygon-forms. Native freeze tracks immutable records in a private WeakSet.
import {numberValue} from './numeric-values.mjs';
import {loadPaths,damage,weightedRoof} from './portscene-rules.mjs';

export function construct(I,load){
  const K=load('KIT');
  const P = K.procedural, EPS = 1e-8,
    point = p => Array.isArray(p) && p.length === 2 && p.every(v => Number.isFinite(v) && Math.abs(v) <= 1e6),
    close=(a,b)=>I.distance(a,b)<=EPS;
  function profile(rings) {
    if (!Array.isArray(rings) || !rings.length || rings.length > 128) throw new Error('A profile needs an exterior ring');
    const edges = [], points = [], parts = [];
    for (const [i, raw] of rings.entries()) {
      if (!Array.isArray(raw) || raw.length < 3 || raw.length > 1201 || !raw.every(point))
        throw new Error('Profile rings need finite planar coordinates');
      const vertices = raw.map(p => p.slice());
      if (close(vertices[0], vertices.at(-1))) vertices.pop();
      if (vertices.length < 3 || points.length + vertices.length > 1200) throw new Error('Profile exceeds its vertex budget');
      const area=I.area(vertices);
      if(Math.abs(area)<=EPS*EPS)throw Error('Profile rings need nonzero area');
      const {indices,sources,valid}=I.oriented(vertices,(i===0)!==(area>0));
      const oriented=indices.map(j=>vertices[j]),field=P.geometry.profileDistance(oriented),count=oriented.length;
      if(!valid)throw Error('Profile edges must be distinct and cannot turn back on themselves');
      for(const [ordinal,a] of oriented.entries())edges.push({a,b:oriented[(ordinal+1)%count],ring:i,ordinal,count,source:sources[ordinal]});
      if (i && parts[0].field(...oriented[0]) >= 0) throw new Error('Profile holes must lie inside the exterior ring');
      if (i && parts.slice(1).some(p => p.field(...oriented[0]) <= 0 || field(...p.ring[0]) <= 0))
        throw new Error('Profile holes must have disjoint interiors');
      parts.push({ ring: oriented, field });
      points.push(...oriented);
    }
    if(I.intersects(edges))throw Error('Profile boundaries cannot cross or touch');
    const bounds=I.bounds(points);
    const sd=(x,z)=>numberValue(I.signed(parts.map(p=>p.field(x,z))));
    return P.data.freeze({ rings: parts.map(p => p.ring), edges, bounds, sd, cost: edges.length });
  }
  function domain(raw) {
    if (Array.isArray(raw)) return profile(raw);
    if (typeof raw?.sd !== 'function' || !point(raw.bounds?.min) || !point(raw.bounds?.max) ||
      raw.bounds.min.some((v, i) => v >= raw.bounds.max[i])) throw new Error('Expected a compiled planar profile');
    const { sd, bounds, cost = 1 } = raw;
    if (!Number.isSafeInteger(cost) || cost < 1 || cost > 80000) throw new Error('Invalid planar profile cost');
    return { sd, bounds: { min: bounds.min.slice(), max: bounds.max.slice() }, cost };
  }
  function offset(raw, distance) {
    const base = domain(raw);
    if (!Number.isFinite(distance) || Math.abs(distance) > 1e5) throw new Error('Invalid profile offset');
    const bounds=I.pad(base.bounds,Math.max(0,distance)),sd=(x,z)=>numberValue(I.offset(base.sd(x,z),distance));
    return P.data.freeze({ bounds, sd, cost: base.cost,
      contours({ cell = 0.06, maxCells } = {}) {
        return P.contours.march(sd,{cell,maxCells,bounds:I.pad(bounds,cell*1.63)});
      }
    });
  }
  function extrude(raw, { low = 0, high = 1 } = {}) {
    if (![low, high].every(v => Number.isFinite(v) && Math.abs(v) <= 1e6) || high - low <= EPS)
      throw new Error('Extrusion needs finite increasing elevations');
    const base = domain(raw), { min, max } = base.bounds;
    return P.data.freeze({ bounds: { min: [min[0],low,min[1]], max: [max[0],high,max[1]] }, cost: base.cost,
      sd(x, y, z) {
        return numberValue(I.extrusion(base.sd(x,z),y,low,high));
      }
    });
  }
  const name = value => typeof value === 'string' && value.length > 0 && value.length <= 500;

  function supportGraph(parts) {
    if (!Array.isArray(parts) || parts.length > 100000) throw Error('Support graph needs a bounded part list');
    const byId = new Map(), records = [];
    let edges = 0;
    for (const raw of parts) {
      const { id, links = [], grounded = false } = raw ?? {};
      if (!name(id) || byId.has(id) || !Array.isArray(links) || typeof grounded !== 'boolean')
        throw Error('Support graph parts need unique IDs, support links and an optional bearing flag');
      edges += links.length;
      if (edges > 500000) throw Error('Support graph exceeds its contact budget');
      if (links.includes(undefined) || !links.every(name)) throw Error('Support links must be part IDs');
      const index = records.length;
      byId.set(id, index);
      records.push({ id, links:links.slice(), grounded });
    }
    // Intern authored string IDs. One out-of-range ID represents all unknown bearings.
    const links=records.map(row=>row.links.map(id=>byId.get(id)??records.length));
    const reached=I.supported(links,records.map(row=>row.grounded));
    return Object.freeze(records.map(({id,links},i)=>Object.freeze({
      id,links:Object.freeze(links),grounded:reached[i],state:reached[i]?'supported':'floating'
    })));
  }

  return {profile,offset,extrude,supportGraph,
    'constraints.compile':constraints(I,K),
    loadPaths:loadPaths(I,K),damage:damage(I,K),weightedRoof:weightedRoof(I,K,profile)};
}

function constraints(I,K){
  const P=K.procedural, {V}=K, {clone,freeze}=P.data;
  const axisOf=['x','y','z'], datum='$datum';
  const own=(row,key)=>Object.hasOwn(row,key);
  const record=value=>value!==null&&typeof value==='object'&&!Array.isArray(value);
  const name=value=>typeof value==='string'&&/^[A-Za-z0-9_][A-Za-z0-9_.-]{0,63}$/.test(value)&&
    !['constructor','prototype','__proto__'].includes(value);
  const finite=value=>Number.isFinite(value)&&Math.abs(value)<=1e6;
  const xyz=value=>Array.isArray(value)&&value.length===3&&value.every(finite);
  const keys=(value,allowed)=>record(value)&&Object.keys(value).every(key=>allowed.includes(key));
  function check(condition,message) {if(!condition)throw Error(message);}

  function witness(edges,labels,axis){
    const result=I.conflict(edges,labels.length);
    if(!result.cycle.length)return null;
    const cycle=result.cycle.map(i=>{
      const {from,to,bound,constraint}=edges[i];
      return {constraint,from:labels[from],to:labels[to],maxDifference:bound===0?0:bound};
    });
    return {axis:axisOf[axis],constraints:[...new Set(cycle.map(row=>row.constraint))].sort(),cycle,totalBound:result.total};
  }

  function compile(points,source) {
    points=freeze(clone(points));
    const constraints=freeze(clone(source));
    check(record(points)&&Object.keys(points).length>=1&&Object.keys(points).length<=64&&
      Array.isArray(constraints)&&constraints.length<=192,'Construction needs 1–64 points and up to 192 constraints');
    const pointIds=Object.keys(points).sort(), labels=[datum,...pointIds], refs=new Map(), origin={index:0,offset:[0,0,0]};
    for(const [i,id] of pointIds.entries()){
      const p=points[id], sockets=p?.sockets??{};
      check(name(id)&&keys(p,['position','sockets'])&&xyz(p.position)&&record(sockets)&&
        Object.keys(sockets).length<=32&&Object.entries(sockets).every(([socket,offset])=>name(socket)&&xyz(offset)),
      'Invalid construction point or socket '+id);
      refs.set(id,{index:i+1,offset:origin.offset});
      for(const [socket,offset] of Object.entries(sockets))refs.set(id+'/'+socket,{index:i+1,offset});
    }
    function ref(key) {
      check(refs.has(key),'Unknown construction point or socket '+key);
      return refs.get(key);
    }
    const ids=new Set(), pins=new Map(), edges=[[],[],[]], passages=[];
    function range(id,a,b,axis,min,max) {
      if(max!==undefined)edges[axis].push({from:a.index,to:b.index,bound:I.difference(a.offset[axis],b.offset[axis],max,false),constraint:id});
      if(min!==undefined)edges[axis].push({from:b.index,to:a.index,bound:I.difference(a.offset[axis],b.offset[axis],min,true),constraint:id});
    }
    for(const row of constraints){
      check(record(row)&&name(row.id)&&!ids.has(row.id),'Construction constraints need unique IDs');
      const {id,type,a,b}=row;
      ids.add(id);
      if(type==='pin'){
        check(keys(row,['id','type','point','position'])&&xyz(row.position),'Invalid pin '+id);
        pins.set(id,{ref:ref(row.point),position:row.position});
      }else if(type==='align'){
        const offset=row.offset??origin.offset;
        check(keys(row,['id','type','a','b','offset'])&&xyz(offset),'Invalid socket alignment '+id);
        for(let axis=0;axis<3;axis++)range(id,ref(a),ref(b),axis,offset[axis],offset[axis]);
      }else if(type==='level'){
        check(keys(row,['id','type','points'])&&Array.isArray(row.points)&&row.points.length>=2&&row.points.length<=64&&
          row.points.length===new Set(row.points).size,'A level constraint needs distinct points '+id);
        const first=ref(row.points[0]);
        for(const next of row.points.slice(1))range(id,first,ref(next),1,0,0);
      }else if(type==='range'){
        const {min,max}=row, axis=axisOf.indexOf(row.axis);
        check(keys(row,['id','type','a','b','axis','min','max'])&&axis>=0&&(min!==undefined||max!==undefined)&&
          (min===undefined||finite(min))&&(max===undefined||finite(max))&&(min===undefined||max===undefined||min<=max),
        'Invalid construction range '+id);
        range(id,ref(a),ref(b),axis,min,max);
      }else if(type==='opening'){
        const {width,height,passage}=row, axis=axisOf.indexOf(width?.axis);
        check(keys(row,['id','type','width','height','passage'])&&keys(width,['a','b','axis','min'])&&[0,2].includes(axis)&&
          keys(height,['a','b','min'])&&[width.min,height.min].every(n=>finite(n)&&n>1e-5),'Invalid opening dimensions '+id);
        range(id,ref(width.a),ref(width.b),axis,width.min,undefined);
        range(id,ref(height.a),ref(height.b),1,height.min,undefined);
        if(passage!==undefined){
          check(keys(passage,['a','b']),'Invalid opening passage '+id);
          ref(passage.a);ref(passage.b);
          passages.push({constraint:id,a:passage.a,b:passage.b,width:width.min,height:height.min});
        }
      }else throw Error('Unknown construction constraint type '+type);
    }
    function checkPins(overrides) {
      check(record(overrides)&&Object.entries(overrides).every(([key,value])=>pins.has(key)&&xyz(value)),
      'Construction overrides need pin constraint IDs and XYZ positions');
    }
    function solve(overrides={}) {
      checkPins(overrides);
      const planes=edges.map(rows=>rows.slice());
      for(const [id,pin] of pins){
        const position=overrides[id]??pin.position;
        for(let axis=0;axis<3;axis++){
          const bound=position[axis]-pin.ref.offset[axis];
          planes[axis].push({from:0,to:pin.ref.index,bound,constraint:id},
            {from:pin.ref.index,to:0,bound:-bound,constraint:id});
        }
      }
      const conflicts=planes.map((plane,axis)=>witness(plane,labels,axis)).filter(Boolean);
      if(conflicts.length)return freeze({status:'conflict',conflicts});
      const axes=planes.map((plane,axis)=>I.place(plane,pointIds.map(key=>points[key].position[axis])));
      const positions=Object.fromEntries(pointIds.map((key,i)=>[key,axes.map(row=>row[i])]));
      const sockets=Object.fromEntries([...refs].map(([key,{index,offset}])=>[key,V.add(positions[labels[index]],offset)]));
      return freeze({status:'ok',points:positions,sockets});
    }
    return Object.freeze({solve,checkPins,has:key=>refs.has(key),passages:freeze(passages)});
  }
  return compile;
}
