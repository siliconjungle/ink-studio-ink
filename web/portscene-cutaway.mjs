import {numberValue} from './numeric-values.mjs';

export function cutaway(I,load,original){
  const prepared=new WeakMap();
  const plan=section=>({planes:section.planes,range:section.range??[],include:section.include,exclude:section.exclude});
  const pack=section=>I.pack(plan(section),section.edge?.color??[0,0,0],section.edge?.width??0);
  function prepare(definition){
    if(prepared.has(definition))return definition;
    // The renderer recognizes only its own private prepared-section handles.
    // Associate the immutable handle with its Ink-packed shader arrays.
    const section=original('KIT.cutaway.prepare')(definition);
    if(section)prepared.set(section,pack(section));
    return section;
  }
  function uniforms(section,setback=0){
    const {counts,planes,a,b,depth,edge}=prepared.get(section)??pack(section);
    return {u_sectionCounts:counts.slice(),...(counts[0]&&{u_sectionPlanes:planes.slice()}),
      ...(counts[2]&&{u_sectionRegionA:a.slice(),u_sectionRegionB:b.slice()}),
      u_sectionDepth:section.range??depth.slice(),u_sectionSetback:setback,
      u_sectionEdge:edge.slice(),u_sectionStrength:section.edge?.strength??0};
  }
  function margin(section,x,y,z,depth){
    return numberValue(I.margin(plan(section),{x:+x,y:+y,z:+z},+depth));
  }
  function edgeWeight(edge,distance){
    return edge?numberValue(I.edgeWeight(+edge.width,+edge.strength,+distance)):0;
  }
  return {prepare,uniforms,margin,edgeWeight};
}
