import {point,xyz,transform,vector,bounds} from './geometry-values.mjs';

const read=(values,i)=>({x:values[3*i],y:values[3*i+1],z:values[3*i+2]});
const list=values=>Array.from({length:values.length/3},(_,i)=>read(values,i));
const floats=values=>Float32Array.from(values);
function flatten(points){
  const out=new Float32Array(points.length*3);
  for(const [i,v] of points.entries()){
    out[3*i]=v.x;out[3*i+1]=v.y;out[3*i+2]=v.z;
  }
  return out;
}

export function kitMesh(I,F,L){
  function make(pos,tri,vcol,tmat,mats){
    const convert=xs=>floats(I.make(xs));
    return {
      pos:convert(pos),tri:Uint32Array.from(tri),vcol:vcol?convert(vcol):null,
      tmat:tmat?Uint16Array.from(tmat):new Uint16Array(tri.length/3),
      mats:mats?.length?mats:[{name:'default',rgb:xyz(I.defaultMaterial())}]
    };
  }
  function box(mesh){
    const {min,max}=I.box(list(mesh.pos));
    return {lo:xyz(min),hi:xyz(max)};
  }
  function fit(mesh,options){
    const o=options||{},sockets=Object.entries(mesh.sockets||{});
    const transformed=I.fit(list(mesh.pos),sockets.map(([,s])=>({p:point(s.p),dir:point(s.dir)})),
      point(o.at||[0,0,0]),o.turn||0,o.up==='z',o.size||0,o.ground!==false);
    const out={...mesh,pos:flatten(transformed.positions)};
    if(mesh.sockets)out.sockets=Object.fromEntries(transformed.sockets.map(({p,dir},i)=>
      [sockets[i][0],{p:xyz(p),dir:xyz(dir)}]));
    return out;
  }
  function info(mesh){
    return {tris:mesh.tri.length/3,verts:mesh.pos.length/3,...box(mesh),
      open:I.openness(mesh.tri),mats:mesh.mats.map(m=>m.name)};
  }
  function gridSampler(lo,n,h,D){
    const size=point(n);
    return (x,y,z)=>{
      const {indices,weight,outside}=I.voxel({x,y,z},point(lo),size,h);
      return I.sample(indices.map(i=>D[i]),weight,outside);
    };
  }
  function fieldFromData({lo,hi,h,n,open,thick,D,near}){
    const size=point(n),sd=gridSampler(lo,n,h,D);
    const tri=(x,y,z)=>near[I.voxel({x,y,z},point(lo),size,h).near];
    return {sd,tri,lo,hi,h,n,open,thick,D,near};
  }
  function field(mesh,o){
    const points=list(mesh.pos),grid=F.grid(points,o?.cells||56);
    const {lo,hi,h,n}=grid;
    const {open,thick,distances,near}=F.field(grid,points,mesh.tri,o?.thick!==undefined,o?.thick??0);
    return fieldFromData({lo:xyz(lo),hi:xyz(hi),h,n:xyz(n),open,thick,D:floats(distances),
      near:Int32Array.from(near,i=>i-1)});
  }
  function look(mesh,o){
    if(!mesh.tri.length)throw TypeError("Cannot read properties of undefined (reading 'slice')");
    const colors=mesh.vcol?list(mesh.vcol):Array.from(mesh.tmat,i=>point(mesh.mats[i].rgb));
    const data=L.look(list(mesh.pos),mesh.tri,colors,!!mesh.vcol,o?.hues||6,o?.shades||4,
      !!o?.pal,o?.pal||[],o?.bg??0x07080b);
    const {ramps}=data,triHue=Uint8Array.from(data.triHue);
    function mat(S,field,extra){
      return {r:ramps[0],tex(x,y,z,ny,t){
        const face=field.tri(x,y,z),r=ramps[face<0?0:triHue[face]];
        return r[L.shadeIndex(t,r.length)];
      },...extra};
    }
    return {pal:o?.pal||data.pal,ramps,triHue,hues:data.hues.map(xyz),mat};
  }
  function solid(S,mesh,mat,options){
    const o=options||{},grid=o.field||field(mesh,o),b=L.bound(list(mesh.pos),grid.thick);
    const offset=grid.open?grid.thick:0;
    const p={
      bc:xyz(b.center),br:b.radius,sd:grid.sd,field:grid,mesh,
      sample(f){for(const v of L.samples(list(mesh.pos),mesh.tri,this.res,offset))f(v.x,v.y,v.z);}
    };
    return S.add(p,mat?.triHue?mat.mat(S,grid):mat,o);
  }
  const gltfTransforms=Object.freeze({
    mul:I.mat4,
    trs:n=>n.matrix||I.trs(point(n.translation||[0,0,0]),n.rotation||[0,0,0,1],point(n.scale||[1,1,1]))
  });
  return {make,box,fit,info,gridSampler,field,fieldFromData,gltfTransforms,look,solid,
    ramp:(rgb,shades)=>I.ramp(point(rgb),Math.max(0,Math.ceil(shades||0))).map(xyz)};
}

export function proceduralMesh(I,mesh,local,data){
  function builder(){
    const positions=[],normals=[],uv=[],groups=[];
    function triangle(a,b,c,meta,coords,ns){
      const vertices=[a,b,c];
      const valid=(list,n)=>Array.isArray(list)&&list.length===3&&list.every(v=>vector(v,n));
      if(!valid(vertices,3)||ns&&!valid(ns,3)||coords&&!valid(coords,2))
        throw Error('Geometry vertices and attributes must be finite');
      const face=I.face(point(a),point(b),point(c));
      if(!face.emit)return;
      const info={owner:'',surface:'',material:'default',...meta};
      const start=positions.length;
      for(const [i,p] of vertices.entries()){
        positions.push(point(p));
        normals.push(ns?point(ns[i]):face.normal);
        uv.push(...(coords?coords[i]:[0,0]));
      }
      const last=groups.at(-1);
      if(last&&I.grouping(last.owner===info.owner&&last.surface===info.surface&&last.material===info.material,
        last.start,last.count,start))last.count+=3;
      else groups.push({...info,start,count:3});
    }
    function quad(a,b,c,d,meta,coords,ns){
      const points=[a,b,c,d],order=I.quad(),uv=coords||I.defaultUV();
      for(let j=0;j<6;j+=3){
        const ids=order.slice(j,j+3);
        triangle(...ids.map(i=>points[i]),meta,ids.map(i=>uv[i]),ns&&ids.map(i=>ns[i]));
      }
    }
    function append(input,pose){
      const t=transform(pose||local());
      for(const g of input.groups){
        const corners=Array.from({length:g.count},(_,k)=>{
          const j=g.start+k;
          return {p:read(input.positions,j),n:read(input.normals,j),u:input.uv[j*2],v:input.uv[j*2+1]};
        });
        const moved=I.append(t,corners);
        for(let i=0;i<moved.length;i+=3){
          const tri=moved.slice(i,i+3);
          triangle(...tri.map(c=>xyz(c.p)),g,tri.map(c=>[c.u,c.v]),tri.map(c=>xyz(c.n)));
        }
      }
    }
    function finish(){
      return {positions:flatten(positions),normals:flatten(normals),uv:floats(uv),
        groups:data.freeze(data.clone(groups)),bounds:positions.length?bounds(I.bounds(positions)):null};
    }
    return {triangle,quad,append,finish};
  }
  function closestTrianglePoint(p,t){
    const {at,weights}=I.closest(point(p),point(t.a),point(t.b),point(t.c),point(t.u),point(t.v));
    return {at:xyz(at),weights:xyz(weights)};
  }
  function toKitMesh(source,resolveMaterial){
    if(typeof resolveMaterial!=='function')throw Error('A material resolver is required');
    const vertices=[],ids=[],materials=new Map(),mats=[];
    for(const g of source.groups){
      const name=JSON.stringify([g.owner,g.material]);
      if(!materials.has(name)){
        const color=resolveMaterial(g.owner,g.material);
        if(!vector(color)||color.some(v=>v<0||v>1))throw Error('Material resolver must return normalized RGB');
        materials.set(name,mats.length);
        mats.push({name,rgb:color.slice()});
      }
      for(let i=0;i<g.count;i++){
        vertices.push(read(source.positions,g.start+i));
        if(!(i%3))ids.push(materials.get(name));
      }
    }
    const {positions,triangles}=I.weld(vertices);
    return mesh.make(flatten(positions),triangles,null,ids,mats);
  }
  return {builder,toKitMesh,closestTrianglePoint};
}
