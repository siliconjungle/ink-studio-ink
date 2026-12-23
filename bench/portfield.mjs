export function workloads(add){
  add('attributes/nearest of 256 points',({KIT:{procedural:{attributes}}})=>{
    const rows=Array.from({length:256},(_,id)=>({
      id,point:[id%13,(id*13)%17,(id*29)%31]
    }));
    const index=attributes.nearest(attributes.table('point',rows,{}));
    const queries=rows.map(({point:[x,y,z]})=>[x+.7,y-.2,z+.8]);
    return i=>index.sample(queries[i&255]).distance;
  });
  add('vector/adaptive cubic and arc contours',({KIT:{procedural:{vectorResources}}})=>{
    const source=vectorResources.importSVG('<svg viewBox="0 0 100 100"><path id="loop" d="M0 20 C30 -15 77 50 90 20 A45 37 15 1 1 0 20 Z"/></svg>');
    return i=>vectorResources.path(source,'loop',{tolerance:.1+(i&7)/100}).value.points.length;
  });
}
