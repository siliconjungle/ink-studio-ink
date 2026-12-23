import {point,xyz} from './geometry-values.mjs';

const finite=(v,n)=>(Array.isArray(v)||ArrayBuffer.isView(v))&&v.length===n&&Array.from(v).every(Number.isFinite);
const uv=v=>({x:v[0],y:v[1]});
const batch=4096;
const read=(a,i)=>({x:a[3*i],y:a[3*i+1],z:a[3*i+2]});

export function texturedSurface(I,V){
  function validate(input){
    const {points,uvs,triangles}=input||{};
    const reject=()=>{throw RangeError('Textured surface needs finite XYZ points, normalized UVs and valid triangle indices');};
    if(!points||points.length%3||!uvs||uvs.length!==points.length/3*2||!triangles||triangles.length%3)reject();
    for(let i=0;i<Math.max(points.length,triangles.length);i+=batch){
      const part=a=>Array.from(a.slice(i,i+batch));
      const p=part(points),uv=part(uvs),ids=part(triangles);
      if(![p,uv,ids].every(a=>a.every(x=>typeof x==='number'))||!I.valid(p,uv,ids,points.length/3))reject();
    }
    return input;
  }
  function grid({segments=[1,1],maxTriangles=200000,point:samplePoint,flip=false}){
    if(!finite(segments,2)||!Number.isSafeInteger(maxTriangles)||!I.size(segments[0],segments[1],maxTriangles)||
      typeof samplePoint!=='function')
      throw RangeError('Surface grid needs positive segments, a point function and a bounded triangle budget');
    const [nx,ny]=segments,n=(nx+1)*(ny+1);
    const points=new Float32Array(n*3),uvs=new Float32Array(n*2),triangles=new Uint32Array(nx*ny*6);
    for(let start=0;start<n;start+=batch){
      const coords=I.coordinates(nx,ny,start,Math.min(n-start,batch));
      uvs.set(coords,start*2);
      for(let j=0;j<coords.length;j+=2){
        const v=samplePoint(coords[j],coords[j+1]);
        if(!finite(v,3))throw RangeError('Surface point function must return finite XYZ coordinates');
        points.set(v,(start+j/2)*3);
      }
    }
    for(let start=0;start<nx*ny;start+=batch)
      triangles.set(I.triangles(nx,start,Math.min(nx*ny-start,batch),!!flip),start*6);
    function sample(u,v){
      if(!Number.isFinite(u)||!Number.isFinite(v)||u<0||u>1||v<0||v>1)
        throw RangeError('Surface coordinates must be in [0,1]');
      const {a,b,c,weight}=I.locate(nx,ny,u,v);
      const hit=I.sample(read(points,a),read(points,b),read(points,c),weight,!!flip);
      return {point:xyz(hit.point),normal:xyz(hit.normal)};
    }
    if(!points.every(Number.isFinite))throw RangeError('Surface points exceed finite float storage');
    return {points,uvs,triangles,segments:[nx,ny],sample};
  }
  function heightfield({bounds,segments=[32,32],height,maxTriangles}={}){
    if(!finite(bounds,4)||bounds[0]>=bounds[1]||bounds[2]>=bounds[3]||
      !(typeof height==='function'||ArrayBuffer.isView(height)||Array.isArray(height)))
      throw RangeError('Heightfield needs increasing XZ bounds and a height function or grid');
    const [x0,x1,z0,z1]=bounds,supplied=typeof height!=='function';
    if(supplied&&height.length!==(segments[0]+1)*(segments[1]+1))
      throw RangeError('Height grid dimensions must match segments');
    const d={x0,x1,z0,z1,nx:segments[0],ny:segments[1]};
    const surface=grid({segments,maxTriangles,point(u,v){
      const p=I.heightPoint(d,u,v);
      return [p.x,supplied?height[p.index]:height(p.x,p.z),p.z];
    }});
    function sampleHeight(x,z){
      if(!Number.isFinite(x)||!Number.isFinite(z))throw RangeError('Height query must be finite');
      const at=I.heightLocation(d,x,z),values=surface.points;
      return I.height(at,values[at.a*3+1],values[at.b*3+1],values[at.c*3+1]);
    }
    return {...surface,bounds:bounds.slice(),height:sampleHeight};
  }
  function sweep({path,profile,segments=64,up=[0,1,0],frame,closed=false,maxTriangles}={}){
    if(!path||!(path.length>0)||!Number.isFinite(path.length)||typeof path.at!=='function'||
      !Array.isArray(profile)||profile.length<2||!profile.every(p=>finite(p,2))||
      !finite(up,3)||V.len(up)<1e-10||frame!==undefined&&typeof frame!=='function')
      throw RangeError('Profile sweep needs an arc-length path, finite profile and frame or up axis');
    const optional=v=>v?[point(v)]:[];
    return grid({segments:[profile.length-1,segments],maxTriangles,flip:true,point(u,v){
      const d=I.pathAt(v,!!closed,path.length),f=frame?frame(d):path.at(d);
      const basis=I.basis(point(up),point(f.tan),optional(f.right),optional(f.up));
      if(!basis.valid)throw RangeError('Surface frame must have nonzero perpendicular axes');
      if(!finite(f.p,3))throw RangeError('Path frame needs a finite position');
      const {i,t}=I.profileSpan(u,profile.length);
      return xyz(I.profilePoint(point(f.p),basis,uv(profile[i]),uv(profile[i+1]),t));
    }});
  }
  return {grid,heightfield,sweep,validate};
}
