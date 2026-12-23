import {box,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

export function brickMeshes(I,load,original){
  const native=original('KIT.procedural.brickMeshes');
  const controllers=new WeakSet(),revisions=new WeakSet(),visible=new WeakMap();
  const vector=p=>Array.isArray(p)&&p.length===3&&Array.from(p).every(Number.isFinite);
  const integer=(n,max)=>Number.isSafeInteger(n)&&n>=1&&n<=max;
  const name=id=>typeof id==='string'&&id.trim().length>0;
  function create(options={}){
    if(options===null)return native.create(options);
    const {bricks,bounds,materials,objectId,maxBricks=512,maxCells=1600000,maxTriangles=400000,
      normal,materialAt,refine=3,derived,protection,sculptMasks}=options;
    // Preflight ordinary domains without producing the native chunks. Route
    // custom mask/protection validation to its owner in authored error order.
    if(derived===undefined&&protection===undefined&&sculptMasks==null&&
        load('KIT.procedural.sparseBricks.isSnapshot')(bricks)&&name(objectId)&&
        vector(bounds?.min)&&vector(bounds?.max)&&bounds.min.every((n,i)=>n<bounds.max[i])&&
        (normal===undefined||typeof normal==='function')&&(materialAt===undefined||typeof materialAt==='function')&&
        Number.isSafeInteger(refine)&&refine>=0&&refine<=8&&integer(maxBricks,1024)&&integer(maxCells,4000000)&&
        integer(maxTriangles,500000)&&Array.isArray(materials)&&integer(materials.length,64)&&
        Array.from(materials).every(m=>name(m?.id)&&Number.isSafeInteger(m.color)&&m.color>=0&&m.color<=0xffffff)&&
        new Set(materials.map(m=>m.id)).size===materials.length){
      const plan=I.partition(box(bounds),bricks.cell,bricks.brickSize,maxBricks);
      if(!plan.valid)throw new RangeError('Brick mesh bounds exceed the lattice coordinate limit');
      if(plan.bricks>maxBricks)throw new RangeError('Brick mesh domain exceeds its brick budget');
      if(plan.cells>maxCells)throw new RangeError('Brick mesh domain exceeds its padded lattice cell budget');
    }
    // The renderer authenticates the controller and every revision via
    // private weak sets, including revisions produced later by sculpt edits.
    const controller=native.create(options);
    controllers.add(controller);
    revisions.add(controller.current());
    return controller;
  }
  function frame(world,enabled){
    if(enabled===false||world.brickMeshes===undefined)return [];
    const list=world.brickMeshes;
    if(!Array.isArray(list)||list.length>8)throw new TypeError('A scene supports up to eight live brick mesh fields');
    const ids=new Set();
    let work={bricks:0,triangles:0};
    return Array.from(list,row=>{
      const revision=controllers.has(row)?row.current():revisions.has(row)?row:native.frame({brickMeshes:[row]})[0];
      if(ids.has(revision.objectId))throw new TypeError('Scene brick meshes need valid fields or revisions with unique object IDs');
      ids.add(revision.objectId);
      revisions.add(revision);
      work=I.charge(work.bricks,work.triangles,revision.chunks.length,revision.work.triangles);
      if(!work.ok)throw new RangeError('Scene brick meshes exceed the brick or triangle budget');
      return revision;
    });
  }
  function layers(snapshots){
    const tables=[];
    snapshots.forEach(row=>{
      const bakes=row.assets.paintBakes;
      tables.push(Array.isArray(bakes)?bakes.filter(()=>true):[bakes]);
    });
    return I.layers(tables.map(t=>t.length)).map(({row,index})=>tables[row][index]);
  }
  function splatWorld(snapshot,options={}){
    if(!snapshot?.assets?.splats)throw new TypeError('Enable derived splats before building their presentation world');
    const parts=snapshot.assets.splats;
    const {pal,bg,fog,outline,seed}=parts[0]??load('makeBuilder')(1,undefined,{initialCapacity:1}).finish({},{consumePendingPaint:false});
    return load('SplatProvenance.join')(parts,{id:snapshot.objectId,pal,bg,fog,outline,seed,dither:0,
      radius:numberValue(I.radius(box(snapshot.bounds))),...options,brickSnapshot:snapshot});
  }
  function fullView(revision){
    if(!revisions.has(revision))return native.fullView(revision);
    if(!I.select(!!revision.sculpt,!!revision.sculpt?.visibilityActive,false))return revision;
    const result=native.fullView(revision);
    revisions.add(result);
    return result;
  }
  function describeHit(revision,hit){
    if(!revisions.has(revision))return native.describeHit(revision,hit);
    if(!hit||!I.select(!!revision.sculpt,false,true))return hit;
    // Mesh IDs, including visibility-filtered meshes, are assigned by the
    // sculpt owner. Resolve its displayed triangle to the full chunk index.
    if(!Number.isInteger(hit.triangle))return native.describeHit(revision,hit);
    const mesh=revision.assets.meshes.find(row=>row.id===hit.mesh);
    if(!mesh)return hit;
    const chunk=revision.chunks.find(row=>row.mesh?.id===mesh.id);
    if(!chunk)return native.describeHit(revision,hit);
    let triangle=hit.triangle;
    if(revision.sculpt.visibilityActive){
      if(!visible.has(chunk))visible.set(chunk,new WeakMap());
      const cache=visible.get(chunk);
      if(!cache.has(revision))cache.set(revision,I.visible(Array.from({length:chunk.triangles},
        (_,i)=>revision.sculpt.face(chunk.key,i).visible)));
      triangle=cache.get(revision)[triangle];
    }
    const face=revision.sculpt.face(chunk.key,triangle);
    return face?{...hit,faceId:face.id,faceSets:face.faceSets,brick:face.chunk,sourceTriangle:face.triangle}:hit;
  }
  function clearance(snapshots,solids=[]){
    return clearanceField(I,load('KIT.procedural'),[...solids,...snapshots.map(row=>row.assets.collision)]);
  }
  return {create,frame,layers,splatWorld,clearance,fullView,describeHit};
}


function clearanceField(I,P,solids){
  const {bounds,overlap,contains,expand}=P.spatial,boxValue=box;
  if (!Array.isArray(solids) || solids.length > 8192) throw new Error('Clearance fields need at most 8192 solids');
  const ids = new Set();
  const records = solids.map(solid => {
    if (typeof solid?.id !== 'string' || !solid.id || ids.has(solid.id) || typeof solid.distance !== 'function') {
      throw new Error('Clearance solids need unique ids, bounds and distance functions');
    }
    ids.add(solid.id);
    return Object.freeze({
      id: solid.id,
      bounds: P.data.freeze(bounds(solid.bounds)),
      distance: solid.distance.bind(solid)
    });
  });
  function query(box, exclude = []) {
    const area = bounds(box);
    if (!Array.isArray(exclude) || !exclude.every(id => typeof id === 'string')) {
      throw new Error('Clearance exclusions must be ids');
    }
    const ignore = new Set(exclude);
    return records.filter(solid => !ignore.has(solid.id) && overlap(solid.bounds, area));
  }
  function probe(box, { spacing = 0.08, padding = 0.015, exclude, budget = 250000 } = {}) {
    const area = bounds(box);
    if (
      !Number.isFinite(spacing) ||
      spacing < 0.02 ||
      spacing > 64 ||
      !Number.isFinite(padding) ||
      padding < 0 ||
      padding > 1 ||
      !Number.isSafeInteger(budget) ||
      budget < 1 ||
      budget > 1000000
    ) {
      throw new Error('Clearance probes need bounded spacing, padding and budget');
    }
    const plan=I.probe(boxValue(area),spacing),{tested}=plan;
    const candidates = query(expand(area, padding), exclude).map(solid => ({
      solid,
      expanded: expand(solid.bounds, padding)
    }));
    if (tested > 32768 || tested * candidates.length > budget) throw new Error('Clearance probe exceeds its budget');
    const contacts=new Map();
    for(let first=0;first<tested;first+=512){
      for(const p of I.sites(plan,first,Math.min(512,tested-first))){
        const point=xyz(p);
        for(const {solid,expanded} of candidates){
          if(!contains(expanded,point))continue;
          const distance=solid.distance(point);
          if(!Number.isFinite(distance)&&distance!==Infinity)throw Error('Invalid clearance field value');
          if(I.contact(distance,padding,contacts.get(solid.id)?.distance??Infinity))
            contacts.set(solid.id,{id:solid.id,point,distance});
        }
      }
    }
    const sorted = [...contacts.values()].sort((a, b) => (a.id < b.id ? -1 : a.id > b.id ? 1 : 0));
    return P.data.freeze({ clear: !contacts.size, tested, contacts: sorted });
  }

  return Object.freeze({ records: Object.freeze(records), query, probe });
}
