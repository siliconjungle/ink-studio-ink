import {point,xyz,box,bounds,vector} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';
import {retained} from './geometry-retained.mjs';

export function meshContacts(module,freeze){
  const I=module.functions,indexes=new WeakMap();
  const check=(ok,message)=>{if(!ok)throw Error(message);};
  const valid=p=>vector(p);
  const coords=p=>xyz(p).map(numberValue);
  // Keep JS's stable sort and the exact comparator from p27. Thread the
  // resulting nodes in preorder for stack-free traversal in Ink.
  function build(faces){
    const nodes=[];
    function visit(items){
      const branch=I.branch(items.map(i=>faces[i].bounds));
      const node={bounds:branch.bounds,items:[],skip:0};
      nodes.push(node);
      if(branch.split){
        const axis=['x','y','z'][branch.axis];
        items.sort((i,j)=>{
          const a=faces[i].bounds,b=faces[j].bounds;
          return numberValue(I.compare(a.min[axis],a.max[axis],b.min[axis],b.max[axis]));
        });
        visit(items.slice(0,branch.split));visit(items.slice(branch.split));
      }else node.items=items;
      node.skip=nodes.length;
    }
    if(faces.length)visit(faces.map((_,i)=>i));
    return {faces,nodes};
  }

  function index(mesh,{surfaces:filter,maxTriangles=100000}={}){
    check((filter===undefined||Array.isArray(filter)&&filter.every(name=>typeof name==='string'))&&
      Number.isSafeInteger(maxTriangles)&&maxTriangles>=1&&maxTriangles<=500000,
      'Invalid contact index filter or triangle budget');
    check(mesh?.positions&&mesh.positions.length%9===0&&mesh.positions.every(Number.isFinite)&&Array.isArray(mesh.groups),
      'Contact mesh needs finite triangle positions and groups');
    const {positions}=mesh,faces=[],groups=[],batch=[];
    let considered=0;
    const vertex=i=>({x:positions[i],y:positions[i+1],z:positions[i+2]});
    function flush(){
      if(batch.length){faces.push(...I.triangles(batch));batch.length=0;}
    }
    for(const g of mesh.groups){
      check(Number.isSafeInteger(g.start)&&Number.isSafeInteger(g.count)&&g.start>=0&&g.count>=0&&
        g.start%3===0&&g.count%3===0&&g.start+g.count<=positions.length/3,
        'Contact mesh has an invalid triangle group');
      if(filter&&!filter.includes(g.surface))continue;
      considered+=g.count/3;
      check(considered<=maxTriangles,'Contact index exceeds its triangle budget');
      const group=groups.length;
      groups.push({owner:g.owner,surface:g.surface});
      for(let i=3*g.start;i<3*(g.start+g.count);i+=9){
        batch.push({a:vertex(i),b:vertex(i+3),c:vertex(i+6),group});
        if(batch.length===1024)flush();
      }
    }
    flush();
    const triangles=freeze(faces.map(t=>({p:[xyz(t.a),xyz(t.b),xyz(t.c)],n:coords(t.n),
      bounds:bounds(t.bounds),surface:groups[t.group].surface,owner:groups[t.group].owner})));
    const data=build(faces),call=retained(module,data,faces.length>=8);
    function query(region){
      check(valid(region?.min)&&valid(region?.max)&&region.min.every((x,i)=>x<=region.max[i]),
        'Expected finite ordered spatial bounds');
      return call('query')(box(region)).map(i=>triangles[i]);
    }
    function crossings(a,b){
      check(valid(a)&&valid(b),'Crossings need finite endpoints');
      return call('crossings')(point(a),point(b)).map(numberValue);
    }
    function raycast(origin,direction,max){
      check(valid(origin)&&valid(direction)&&Number.isFinite(max)&&max>=0,'Contact rays need finite points and nonnegative reach');
      const hit=call('raycast')(point(origin),point(direction),max);
      if(!hit.valid)return null;
      const {n,owner,surface}=triangles[hit.id];
      return {p:coords(hit.p),n:n.slice(),distance:numberValue(hit.distance),owner,surface};
    }
    function onSurface(p){
      check(valid(p),'Contact queries need a finite point');
      return call('onSurface')(point(p));
    }
    function contains(p,boundaryInside=true){
      check(valid(p),'Contact queries need a finite point');
      const status=call('contains')(point(p));
      return status===2?boundaryInside:status===1;
    }
    const result=Object.freeze({triangles,bounds:data.nodes.length?freeze(bounds(data.nodes[0].bounds)):null,
      query,crossings,raycast,contains,onSurface});
    indexes.set(result,{data,groups});
    return result;
  }

  function intersections(a,b,{maxPairs=1000000}={}){
    check(indexes.has(a)&&indexes.has(b)&&Number.isSafeInteger(maxPairs)&&maxPairs>=1&&maxPairs<=10000000,
      'Contact intersections need mesh indices and a valid pair budget');
    const left=indexes.get(a),right=indexes.get(b),groups=new Map();
    const {segments,exceeded}=I.intersections(left.data,right.data,maxPairs);
    check(!exceeded,'Contact intersections exceed their pair budget');
    for(const s of segments){
      const key=JSON.stringify([left.groups[s.left].surface,right.groups[s.right].surface]);
      if(!groups.has(key))groups.set(key,{points:new Map(),links:[]});
      const {points,links}=groups.get(key);
      const start=coords(s.keyA).join(','),end=coords(s.keyB).join(',');
      if(!points.has(start))points.set(start,coords(s.a));
      if(!points.has(end))points.set(end,coords(s.end));
      links.push([start,end]);
    }
    const out=[];
    for(const [key,{points,links}] of groups){
      const [surfaceA,surfaceB]=JSON.parse(key);
      const keys=[...points.keys()].sort(),ids=new Map(keys.map((key,i)=>[key,i]));
      const paths=I.stitch(keys.length,links.map(([a,b])=>({a:ids.get(a),b:ids.get(b)})));
      for(const path of paths)out.push({surfaceA,surfaceB,points:path.map(i=>points.get(keys[i]))});
    }
    return out;
  }
  function clipCurve(points,solids){
    check(Array.isArray(points)&&points.length>=2&&points.length<=4097&&points.every(valid),
      'Contact curve needs finite 3D points');
    check(Array.isArray(solids)&&solids.length<=4096&&solids.every(s=>indexes.has(s?.index)&&typeof s.id==='string'&&s.id),
      'Curve clipping needs a bounded list of indexed solids with ids');
    const rows=solids.map(s=>({index:indexes.get(s.index).data,boundary:s.boundaryInside===undefined||!!s.boundaryInside}));
    const names=solids.map(({id})=>Array.from({length:id.length},(_,i)=>id.charCodeAt(i)));
    return I.clipCurve(points.map(point),rows,names).map(row=>({points:row.points.map(coords),
      start:[row.first,row.lo],end:[row.last,row.hi],after:row.after.map(i=>solids[i].id)}));
  }
  return {index,intersections,clipCurve};
}
