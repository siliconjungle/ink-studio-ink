import {numberValue} from './numeric-values.mjs';

// Preserve the sparse lattice IDs, seam Map and host-owned row identities
// at the boundary. Ink works with contiguous slots for its distance buffers.
export function bonds(I){
  const record=x=>x!==null&&typeof x==='object'&&!Array.isArray(x);
  const own=Object.hasOwn;
  const check=(ok,message)=>{if(!ok)throw Error(message);};
  const keys=(value,allowed)=>record(value)&&Object.keys(value).every(key=>allowed.includes(key));
  const intact=bond=>I.intact(Number(bond.damage),Number(bond.strength));

  function settings(raw){
    const {strength=1,impact=1,thermal=0,minCoolingRate=0}=raw??{};
    const spec={strength,impact,thermal,minCoolingRate};
    check(Object.values(spec).every(Number.isFinite)&&I.settings(spec),'Invalid bond strength or response');
    return spec;
  }
  function prepare(raw,selected,index,adjacent){
    check(keys(raw,['strength','impact','thermal','minCoolingRate','seams'])&&selected.length>=2,
      'Bonded pieces need at least two cells and valid fracture settings');
    const spec=settings(raw), {seams=[]}=raw, pairs=[], overrides=new Map();
    check(Array.isArray(seams)&&seams.length<=36,'A compound accepts up to 36 seam overrides');
    for(const seam of seams){
      const {cells,strength}=seam??{};
      check(keys(seam,['cells','strength'])&&Array.isArray(cells)&&cells.length===2&&Number.isFinite(strength)&&I.strengthOK(strength),
        'A seam needs two face-neighbor cells and a strength');
      const [a,b]=cells.map(index);
      const pair=I.seam(selected,Array.from(adjacent[a]??[],v=>v>>>0),pairs,a>>>0,b>>>0);
      check(pair.valid,'Seams must be unique shared faces inside the lifted patch');
      pairs.push({a:pair.a,b:pair.b});
      overrides.set(pair.a+'/'+pair.b,strength);
    }
    return {spec,overrides};
  }

  const neighbors=(ids,adjacent)=>ids.map(key=>Array.from(adjacent[key],v=>v>>>0));
  const sample=(cells,temperature)=>Object.fromEntries(Object.entries(cells).map(([key,row])=>[key,temperature(row)]));
  function create({spec,overrides},cells,adjacent,temperature){
    const ids=Object.keys(cells).map(Number);
    const seams=Array.from(overrides,([key,strength])=>{
      const [a,b]=key.split('/').map(Number);
      return {a,b,strength,damage:0};
    });
    const bonds=I.create(ids,neighbors(ids,adjacent),spec.strength,seams);
    return {spec,bonds,faces:{},samples:sample(cells,temperature)};
  }
  function graph(cells,bonds){
    const keys=Object.keys(cells).map(Number),count=keys.length;
    const slots=new Map(keys.map((key,i)=>[key,i]));
    function slot(key){
      if(!slots.has(key)){slots.set(key,keys.length);keys.push(key);}
      return slots.get(key);
    }
    const links=bonds.map(({a,b,strength,damage})=>({a:slot(a),b:slot(b),strength,damage}));
    return {keys,count,links,slots};
  }
  function components(cells,bonds){
    const {keys,count,links}=graph(cells,bonds);
    return I.components(keys,count,links);
  }
  const side=(adjacent,a,b)=>adjacent[a].indexOf(b)>>>0;
  function update(previous,cells,loads,dt,adjacent,temperature){
    const {spec}=previous,samples=sample(cells,temperature);
    const {keys,links,slots}=graph(cells,previous.bonds);
    const inputs=spec.impact?Array.from(loads,({cell,energy})=>({cell:slots.get(cell)??keys.length,energy})):[];
    const changes=I.update(spec,links,inputs,dt,keys.map(k=>Number(previous.samples[k])),keys.map(k=>Number(samples[k])));
    const faces={...previous.faces},failed=[];
    const bonds=previous.bonds.map((bond,i)=>{
      const {a,b,strength}=bond,{failed:broken,impactDamage,coolingDamage,cause}=changes[i];
      const damage=numberValue(changes[i].damage);
      if(broken){
        faces[a]=I.mark(faces[a]>>>0,side(adjacent,a,b))|0;
        faces[b]=I.mark(faces[b]>>>0,side(adjacent,b,a))|0;
        failed.push({a,b,strength,impactDamage:numberValue(impactDamage),coolingDamage:numberValue(coolingDamage),cause});
      }
      return damage===bond.damage?bond:{...bond,damage};
    });
    return {fracture:{spec,bonds,faces,samples},failed};
  }
  function subset({spec,bonds,faces,samples},group){
    const selected=I.subset(group,bonds.map(({a,b})=>({a,b})));
    return {spec,bonds:selected.map(i=>bonds[i]),
      faces:Object.fromEntries(group.filter(key=>own(faces,key)).map(key=>[key,faces[key]])),
      samples:Object.fromEntries(group.map(key=>[key,samples[key]]))};
  }

  function validate(state,cells,adjacent){
    const cellKeys=Object.keys(cells).map(Number), expected=I.edges(cellKeys,neighbors(cellKeys,adjacent));
    check(keys(state,['spec','bonds','faces','samples'])&&
      keys(state.spec,['strength','impact','thermal','minCoolingRate'])&&Object.keys(state.spec).length===4&&
      Array.isArray(state.bonds)&&state.bonds.length===expected.length&&record(state.samples)&&record(state.faces)&&
      Object.keys(state.samples).length===cellKeys.length&&cellKeys.every(key=>Number.isFinite(state.samples[key])&&I.sample(state.samples[key]))&&
      Object.entries(state.faces).every(([key,bits])=>own(cells,key)&&Number.isSafeInteger(bits)&&bits>=0&&bits<=0xffffffff&&
        I.validFaces(bits,Array.from(adjacent[key],v=>v>=0))),
      'Invalid saved material bond state');
    settings(state.spec);
    for(const [i,{a,b}] of expected.entries()){
      const bond=state.bonds[i];
      check(keys(bond,['a','b','strength','damage'])&&bond.a===a&&bond.b===b&&Number.isFinite(bond.strength)&&
        Number.isFinite(bond.damage)&&I.validBond(bond.strength,bond.damage),'Invalid saved material bond');
      check(I.validCrack(state.faces[a]??0,state.faces[b]??0,side(adjacent,a,b),side(adjacent,b,a),
        bond.damage,bond.strength),'Invalid saved material crack faces');
    }
    check(components(cells,state.bonds).length===1,'A saved compound must be bonded together');
  }

  return {prepare,create,update,components,subset,validate,intact};
}
