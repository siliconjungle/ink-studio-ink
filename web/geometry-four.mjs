import {numberValue} from './numeric-values.mjs';
import {retained} from './geometry-retained.mjs';
import {xyz} from './geometry-values.mjs';

const names='xyzw';
const sequence=v=>Array.isArray(v)||ArrayBuffer.isView(v);
const vector=(v,n)=>sequence(v)&&v.length===n&&Array.from(v).every(Number.isFinite);
const row=v=>Array.from(v);
const decode=v=>v.map(numberValue);
const check=(ok,message)=>{if(!ok)throw new RangeError('4D geometry: '+message);};
const input=(p,n,why)=>{check(vector(p,n),why);return row(p);};
const edge=({a,b})=>[a,b];
const id=v=>v.edge?'e:'+v.id:'v:'+v.id;

export function fourDimensions(linear,polytopes,projection,slices,data,builder){
  const L=linear.functions,P=polytopes.functions;
  const turns=new WeakMap(),frames=new WeakMap(),solids=new WeakMap();
  let identity,standard;
  function rotation(planes=[]){
    check(Array.isArray(planes)&&planes.length<=64,'rotation needs an array of planar turns');
    const settings=Array.from(planes,p=>{
      check(Array.isArray(p)&&p.length===2&&/^(xy|xz|xw|yz|yw|zw)$/.test(p[0])&&Number.isFinite(p[1]),
        'a turn needs one coordinate plane and an angle in radians');
      return {i:names.indexOf(p[0][0]),j:names.indexOf(p[0][1]),angle:p[1]};
    });
    const sequence=L.rotation(settings);
    const bind=retained(linear,sequence,planes.length>=4);
    const invoke=name=>p=>decode(bind(name)(input(p,4,'expected a finite XYZW vector')));
    const result=Object.freeze({apply:invoke('apply'),inverse:invoke('inverse')});
    turns.set(result,sequence);
    return result;
  }
  function frame({normal=[0,0,0,1],offset=0,axes:supplied}={}){
    check(vector(normal,4)&&Number.isFinite(offset),'a frame needs a nonzero normal and finite offset');
    const custom=Array.isArray(supplied)&&supplied.length===3&&Array.from(supplied).every(v=>vector(v,4));
    const {frame:plane,error}=L.frame(row(normal),offset,custom?supplied.map(row):[],supplied!==undefined);
    check(!error,error);
    const depth=p=>numberValue(L.depth(plane,input(p,4,'depth needs a finite XYZW point')));
    const to3=p=>decode(L.project(plane,input(p,4,'projection needs a finite XYZW point')));
    function to4(p,d=0){
      const why='embedding needs finite XYZ coordinates and depth';
      check(vector(p,3)&&Number.isFinite(d),why);
      const result=L.embed(plane,row(p),d);
      check(result.length===4,why);
      return decode(result);
    }
    const result=data.freeze({normal:decode(plane.normal),offset,axes:plane.axes.map(decode),depth,to3,to4});
    frames.set(result,plane);
    return result;
  }
  function view(rotate,plane){
    if(rotate===undefined)rotate=identity??=rotation();
    if(plane===undefined)plane=standard??=frame();
    check(turns.has(rotate)&&frames.has(plane),'use a rotation and frame from fourD');
    return {turns:turns.get(rotate),plane:frames.get(plane)};
  }
  function bindSolid({solid,error}){
    check(!error,error);
    const vertices=solid.vertices.map(decode),edges=solid.edges.map(edge);
    const cells=solid.cells.map((c,i)=>({id:'c:'+i,vertices:c.vertices,edges:c.edges,normal:decode(c.normal),
      origin:vertices[c.vertices[0]]}));
    const fieldAt=retained(polytopes,solid.cells)('field');
    function field(...point){
      check(vector(point,4),'a polytope field needs finite XYZW coordinates');
      return numberValue(fieldAt(point));
    }
    const result=data.freeze({vertices,edges,cells,radius:numberValue(solid.radius),field});
    solids.set(result,solid);
    return result;
  }
  function polytope({vertices,edges,cells,tolerance}={}){
    check(Array.isArray(vertices)&&vertices.length>=5&&vertices.length<=512&&Array.from(vertices).every(v=>vector(v,4))&&
      Array.isArray(edges)&&edges.length<=4096&&Array.isArray(cells)&&cells.length>=5&&cells.length<=512,
      'a bounded convex polytope needs XYZW vertices, edges, and 3D cells');
    const valid=i=>Number.isSafeInteger(i)&&i>=0&&i<vertices.length;
    const links=Array.from(edges,e=>sequence(e)&&e.length===2&&Array.from(e).every(valid)?row(e):[]);
    const sides=Array.from(cells,c=>Array.isArray(c)&&c.length>=4&&c.length<=vertices.length&&Array.from(c).every(valid)?c:[]);
    const raw={vertices:vertices.map(row),edges:links,cells:sides};
    return bindSolid(P.polytope(raw,Number.isFinite(tolerance)?tolerance:0,tolerance!=null));
  }
  const regular=diagonal=>({radius=1}={})=>{
    check(Number.isFinite(radius)&&radius>0,'radius must be positive and finite');
    return bindSolid(P.regular(radius,diagonal));
  };

  function sampler(field,rotate,plane){
    const placement=view(rotate,plane);
    check(typeof field==='function','expected a scalar field of XYZW');
    const query=retained(linear,placement)('probes');
    return (x,y,z,depths)=>{
      const why='embedding needs finite XYZ coordinates and depth';
      const p=input([x,y,z],3,why);
      return query(p,depths).map(q=>{
        check(q.length>0,why);
        check(q.length===4,'expected a finite XYZW vector');
        const value=field(...decode(q));
        check(Number.isFinite(value),'a scalar field must return a finite value');
        return value;
      });
    };
  }
  function sliceField(field,{rotation,frame}={}){
    const sample=sampler(field,rotation,frame);
    return (x,y,z)=>sample(x,y,z,[0])[0];
  }
  function projectField(field,{rotation,frame,depth=[-1,1],samples=33,reduce='min'}={}){
    const sample=sampler(field,rotation,frame);
    check(vector(depth,2)&&depth[0]<depth[1]&&Number.isFinite(depth[1]-depth[0])&&
      Number.isSafeInteger(samples)&&samples>1&&samples<=1024&&['min','max','mean'].includes(reduce),
      'field projection needs increasing depth bounds, a sample count and a reducer');
    const depths=L.distances(depth[0],depth[1],samples);
    return (x,y,z)=>numberValue(L.combine(sample(x,y,z,depths),reduce));
  }
  function project(solid,{rotation,frame,perspective,near=.05}={}){
    const placement=view(rotation,frame);
    check(solids.has(solid)&&Number.isFinite(near)&&near>0&&
      (perspective===undefined||Number.isFinite(perspective)&&perspective>near),
      'projection needs a polytope and a perspective distance beyond the near clip');
    const result=projection.project(solids.get(solid),placement,perspective??0,near);
    check(!result.error,result.error);
    const points=result.points.map(v=>decode(v.point)),depths=result.points.map(v=>numberValue(v.depth));
    const vertexIds=result.points.map(v=>id(v)+(v.edge?':clip':''));
    return data.freeze({points,vertexIds,depths,edges:result.edges.map(edge),edgeIds:result.edges.map(e=>'e:'+e.id)});
  }
  function slice(solid,{rotation,frame,epsilon}={}){
    const placement=view(rotation,frame);
    check(solids.has(solid),'slicing needs a polytope');
    const result=slices.slice(solids.get(solid),placement,Number.isFinite(epsilon)?epsilon:0,epsilon!=null);
    check(!result.error,result.error);
    const {dimension}=result;
    const points=result.points.map(v=>decode(v.point)),vertexIds=result.points.map(id),edges=result.edges.map(edge);
    const edgeIds=edges.map(pair=>pair.map(i=>vertexIds[i]).sort().join('/'));
    const faces=result.faces.map(f=>({id:dimension===2?'tangent':'c:'+f.id,
      vertices:f.vertices,normal:xyz(f.normal).map(numberValue)}));
    function mesh(){
      const out=builder();
      for(const {face,indices} of slices.triangles(result.faces)){
        const {id,normal}=faces[face];
        out.triangle(...indices.map(i=>points[i]),{surface:id},undefined,[normal,normal,normal]);
      }
      return out.finish();
    }
    return data.freeze({dimension,points,vertexIds,edges,edgeIds,faces,mesh});
  }
  return {rotation,frame,polytope,tesseract:regular(false),cell24:regular(true),project,slice,sliceField,projectField};
}
