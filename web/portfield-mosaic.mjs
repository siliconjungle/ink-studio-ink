import {freeze} from './portfield-data.mjs';
const count=(n,min,max)=>Number.isSafeInteger(n)&&n>=min&&n<=max;
const position=p=>Array.isArray(p)&&p.length===2&&Array.from(p).every(n=>Number.isFinite(n)&&Math.abs(n)<=1e6);
const families={penrose:true,ammannBeenker:true};
const kinds=['halfThinRhomb','halfThickRhomb','halfSquare','rhomb','thinRhomb','thickRhomb','square'];
export function installMosaic({ink,provide}){
  const clipper=ink('portfield_boundary');
  const disk=ink('portfield_disk'),sub=ink('portfield_substitution'),M=ink('portfield_mosaic');
  function check(ok,message){
    if(!ok)throw new RangeError('Quasiperiodic tiling: '+message);
  }
  function hyperbolic({ p = 5, q = 4, depth = 6, center = [0, 0], radius = 1, rotation = 0,
    minEdge = .0015, edgeSegments = 10, maxTiles = 4096 } = {}) {
    function verify(ok,message){if(!ok)throw new RangeError('Hyperbolic tiling: '+message);}
    verify(count(p, 3, 16) && count(q, 3, 16) && (p - 2) * (q - 2) > 4, 'expected a hyperbolic {p,q} pair with 3–16 sides and valence');
    verify(count(depth, 0, 16) && count(edgeSegments, 1, 48) && count(maxTiles, 1, 16000) &&
      maxTiles * p * edgeSegments <= 2000000 && Number.isFinite(minEdge) && minEdge >= .00001 && minEdge <= .5,
    'invalid depth, edge resolution or tile budget');
    verify(Array.isArray(center) && center.length === 2 && Array.from(center).every(Number.isFinite) &&
      Number.isFinite(radius) && radius >= 1e-5 && center.every(v => Math.abs(v) + radius <= 1e6) &&
      Number.isFinite(rotation), 'invalid disk frame');
    const result=disk.disk({p,q,depth,center,radius,rotation,minEdge,edgeSegments,maxTiles});
    const tiles=result.tiles.map(row=>({id:row.depth?'disk:'+row.address.join('.'):'disk:root',...row}));
    return freeze({p,q,center:center.slice(),radius,tiles,limited:result.limited});
  }
  function quasiperiodic({ family = 'penrose', depth = 4, radius = 1, center = [0, 0], rotation = 0,
    boundary, maxPieces = 65536 } = {}) {
    check(typeof family === 'string' && Object.hasOwn(families, family) && count(depth, 0, 12) &&
      Number.isFinite(radius) && radius >= 1e-4 && radius <= 1e6 && position(center) &&
      center.every(n => Math.abs(n) + radius <= 1e6) && Number.isFinite(rotation) &&
      count(maxPieces, 1, 65536), 'invalid family, depth, frame or piece budget');
    const config={penrose:family==='penrose',depth,center:center.slice(),radius,rotation,budget:maxPieces};
    const {pieces,visited,factor,order,tiles:raw}=M.mosaic(config);
    check(pieces<=maxPieces,'piece budget exceeded');
    const key=address=>family+':'+address.join('.');
    let tiles=raw.map(({kind,addresses,partial,polygon})=>({id:addresses.map(key).join('|'),type:kinds[kind],addresses,partial,polygon}));
    if (boundary !== undefined) {
      if(!Array.isArray(boundary)||!count(boundary.length,3,128)||!Array.from(boundary).every(position))
        throw new Error('Surface cells need 3 to 128 finite chart points per polygon');
      const {pieces,error}=clipper.clip(boundary,tiles.map(tile=>tile.polygon));
      if(error)throw new Error(['','Surface cells need a nonzero polygon area','Surface cell polygons need distinct vertices',
        'Surface cell polygons need nonzero edges','Surface cell clip polygons must be convex',
        'Surface cell clipping exceeds its work budget'][error]);
      tiles=pieces.map(({index,polygon})=>({...tiles[index],polygon}));
    }
    return freeze({family,depth,factor,order,tiles,work:{pieces,visited},at(address){
      check(Array.isArray(address)&&count(address.length,1,depth+1)&&Array.from(address).every(n=>count(n,0,9)),
        'invalid substitution address');
      const row=sub.lookup(config,address);
      check(row.kind!==4,'address does not name a substitution piece');
      return freeze({id:key(address),type:kinds[row.kind],address:address.slice(),polygon:row.points});
    }});
  }
  function levels({ family = 'penrose', depth = 4, radius = 1 } = {}) {
    check(typeof family === 'string' && Object.hasOwn(families, family) && count(depth, 0, 12) &&
      Number.isFinite(radius) && radius >= 1e-4 && radius <= 1e6, 'invalid family, depth or radius');
    return freeze(sub.levels(family==='penrose',depth,radius));
  }
  provide('KIT.procedural.tiles.hyperbolic',hyperbolic);
  provide('KIT.procedural.tiles.quasiperiodic',quasiperiodic);
  provide('KIT.procedural.tiles.quasiperiodic.levels',levels);
}
