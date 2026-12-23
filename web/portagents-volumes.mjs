import {axes,bounds,point,vector,xyz} from './geometry-values.mjs';

// Retain the generated collision data separately from immutable public
// objects. Structural copies must not acquire a volume or set identity.
export function volumes(I,{freeze}){
  const solids=new WeakMap(),sets=new WeakMap(),boxes=new WeakSet();
  const check=(ok,message)=>{if(!ok)throw Error(message);};
  const pad=n=>Number.isFinite(n)&&n>=0;
  function orientedBox(center,half,frame=[1,0,0,0,1,0,0,0,1]){
    check(vector(center)&&vector(half)&&half.every(x=>x>0)&&vector(frame,9),
      'An oriented box needs a center, positive half extents and an orthonormal frame');
    const solid=I.orientedBox(point(center),point(half),axes(frame));
    check(!solid.error,solid.error);
    const box=freeze({center:center.slice(),half:half.slice(),axes:solid.axes.map(xyz),bounds:bounds(solid.bounds)});
    solids.set(box,solid);boxes.add(box);
    return box;
  }
  function boxContact(a,b,tolerance=0){
    check(boxes.has(a)&&boxes.has(b)&&pad(tolerance),'Box contact needs two oriented boxes and a nonnegative tolerance');
    return I.contact(solids.get(a),solids.get(b),tolerance);
  }
  const plan=p=>Array.isArray(p)&&p.length===2&&Array.from(p).every(Number.isFinite);
  const xz=([x,z])=>({x,y:0,z});
  function verticalPrism(outline,bottom,top,{origin=[0,0],gradient=[0,0]}={}){
    check(Number.isFinite(bottom)&&Number.isFinite(top)&&bottom<top,'A vertical prism needs ordered finite heights');
    check(plan(origin)&&plan(gradient),'A prism datum and gradient need finite coordinates');
    check(outline,'Surface cells need a convex footprint or ordered inset bounds');
    check(Array.isArray(outline)&&outline.length>=3&&outline.length<=128&&
      Array.from(outline).every(p=>plan(p)&&p.every(n=>Math.abs(n)<=1e6)),
      'Surface cells need 3 to 128 finite chart points per polygon');
    const solid=I.verticalPrism(outline.map(xz),bottom,top,xz(origin),xz(gradient));
    check(!solid.error,solid.error);
    const footprint=solid.vertices.map(({x,z})=>[x,z]);
    function containsPlan(x,z){return I.containsPlan(solid,Number(x),Number(z));}
    const prism=freeze({footprint,bounds:bounds(solid.bounds),containsPlan});
    solids.set(prism,solid);
    return prism;
  }
  function volumeContact(a,b,tolerance=0){
    const prism=v=>solids.has(v)&&!boxes.has(v);
    if(!prism(a)&&!prism(b))return boxContact(a,b,tolerance);
    check(solids.has(a)&&solids.has(b)&&pad(tolerance),'Volume contact needs two boxes or prisms and a nonnegative tolerance');
    return I.contact(solids.get(a),solids.get(b),tolerance);
  }
  function volumeSet(volumes){
    check(Array.isArray(volumes)&&volumes.length<=16384&&Array.from(volumes).every(v=>solids.has(v)),
      'A contact set needs at most 16384 boxes or prisms');
    const rows=volumes.map(v=>solids.get(v)),nodes=I.tree(rows.map(row=>row.bounds));
    const set=freeze({size:rows.length,bounds:nodes.length?bounds(nodes[0].bounds):null});
    sets.set(set,{nodes,solids:rows});
    return set;
  }
  function volumeSetsContact(a,b,tolerance=0){
    check(sets.has(a)&&sets.has(b)&&pad(tolerance),'Contact between sets needs two volume sets and a nonnegative tolerance');
    return I.meet(sets.get(a),sets.get(b),tolerance);
  }
  return {orientedBox,boxContact,verticalPrism,volumeContact,volumeSet,volumeSetsContact};
}
