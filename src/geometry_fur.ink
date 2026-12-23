module StudioGeometryFur;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "geometry_planes.ink" as order;
import "geometry_profile.ink" as p;
import "geometry_parts.ink" as parts;
import "js_math.ink" as math;
import "js_number.ink" as number;
import "noise.ink" as noise;

fn hash(index:u32)->f64 {
    let x=(index^wrapping_shr(index,16))*569420461;
    let y=(x^wrapping_shr(x,15))*1935289751;
    return noise.fraction(y^wrapping_shr(y,15));
}
fn alpha(x:u32,y:u32)->u32 {
    let u=(f64_from_u32(x)+0.5f64)/64f64;
    let v=(f64_from_u32(y)+0.5f64)/64f64;
    let edge=2f64*m.abs(u-0.5f64);
    let ridges=0.5f64+0.5f64*math.sin(74f64*u+20f64*u*u+5f64*v);
    let tip=1.04f64-0.56f64*edge*edge-ridges*0.19f64;
    let a=m.clamp(r.min((tip-v)*22f64,(1f64-edge)*11f64),0f64,1f64);
    return m.unsigned(number.round(a*255f64));
}
pub fn mask()->List<u32> {
    var pixels:Buffer<u32>=Buffer.empty();
    for y in 0..64 {
        for x in 0..64 {
            pixels=pixels.push(255);
            pixels=pixels.push(255);
            pixels=pixels.push(255);
            pixels=pixels.push(alpha(x,y));
        }
    }
    return pixels.freeze();
}

record Surface {area:f64,mid:r.Point,normal:r.Point,}
record Seed {id:u32,u:f64,v:f64,barycentric:r.Point,priority:f64,}
pub fn surface(a:r.Point,b:r.Point,c:r.Point)->Surface {
    let normal=r.cross(r.sub(b,a),r.sub(c,a));
    let mid=r.scale(r.add(r.add(a,b),c),1f64/3f64);
    return Surface{area:m.len(normal)*0.5f64,normal:m.unit(normal),mid:mid};
}
fn seed(id:u32)->Seed {
    let u=sqrt(hash(id*7+31));
    let v=hash(id*19+67);
    return Seed{id:id,u:u,v:v,barycentric:r.point(1f64-u,u*(1f64-v),u*v),priority:hash(id*151+67)};
}
pub fn scatter(index:u32,area:f64,density:f64,len:f64)->List<Seed> {
    let samples=math.min(24f64,density*area/(len*len));
    let integral=floor(samples);
    let n=m.unsigned(integral)+(if hash(index*607+719)<samples-integral {1} else {0});
    return order.indices(n).map(fn(j)=>seed(index*29+j));
}
pub fn root(a:r.Point,b:r.Point,c:r.Point,u:f64,v:f64)->r.Point {return m.lerp(a,m.lerp(b,c,v),u);}
pub fn select(priorities:List<f64>,limit:u32)->List<u32> {return order.order(priorities).take(limit);}
pub fn probes(root:r.Point,len:f64)->List<r.Point> {
    let v=r.scale(root,0.7f64/len);
    return [v,r.add(v,r.point(19.1f64,7.3f64,3.7f64)),r.add(v,r.point(5.2f64,31.7f64,11.9f64))];
}
pub fn base(size:u32)->u32 {return m.unsigned(floor(f64_from_u32(size)*0.32f64));}
record Tip {rim:Bool,index:u32,}
pub fn tip(id:u32,n:r.Point,rim:Bool,size:u32)->Tip {
    let useRim=rim && n.y<0.23f64 && hash(id*193+17)<0.73f64;
    let index=m.unsigned(floor(hash(id*29+233)*f64_from_u32(size)));
    return Tip{rim:useRim,index:index};
}

record Groom {id:u32,root:r.Point,normal:r.Point,len:f64,lay:f64,droop:f64,clump:f64,
    comb:r.Point,noise:r.Point,base:r.Point,end:r.Point,rim:Bool,wide:Bool,}
record Strand {origin:r.Point,direction:r.Point,side:r.Point,other:r.Point,len:f64,
    width:f64,droop:f64,base:r.Point,end:r.Point,gain:f64,}
record Vertex {p:r.Point,color:r.Point,share:Bool,}
record Mesh {vertices:List<Vertex>,faces:List<parts.Face>,}
record Coat {locks:Mesh,cards:Mesh,}
fn direction(g:Groom)->r.Point {
    let n=g.normal;
    let comb=m.norm(m.mad(g.comb,n,-r.dot(n,g.comb)),m.perp(n));
    let sway=r.sub(g.noise,r.point(0.5f64,0.5f64,0.5f64));
    return m.norm(m.mad(m.lerp(n,comb,g.lay),sway,g.clump*1.6f64),n);
}
fn strand(g:Groom)->Strand {
    let len=g.len*(0.7f64+0.7f64*hash(g.id*51+82));
    let width=len*(0.063f64+0.066f64*hash(g.id*53+1))*(if g.wide {1.1f64} else {1f64});
    let axis=direction(g);
    let side=m.perp(axis);
    return Strand{origin:m.mad(g.root,g.normal,-len*0.06f64),direction:axis,side:side,other:r.cross(axis,side),
        len:len,width:width,droop:g.droop,base:g.base,end:g.end,gain:if g.rim {0.76f64} else {0.65f64}};
}
fn center(s:Strand,t:f64)->r.Point {
    let v=m.mad(s.origin,s.direction,s.len*t);
    return m.mad(v,r.point(0f64,-1f64,0f64),s.len*s.droop*t*t*0.55f64);
}
fn tint(s:Strand,t:f64)->r.Point {return m.lerp(s.base,s.end,s.gain*math.pow(t,3.5f64));}
fn rectangle(a:f64,b:f64)->List<p.UV> {return [p.uv(0f64,a),p.uv(1f64,a),p.uv(1f64,b),p.uv(0f64,b)];}
fn ribbons(s:Strand,offset:u32)->Mesh {
    var vertices:Buffer<Vertex>=Buffer.empty();
    var faces:Buffer<parts.Face>=Buffer.empty();
    var start:u32=offset;
    for axis in [s.side,s.other] {
        for t in [0f64,0.3f64,0.64f64,1.08f64] {
            let w=s.width*(1.2f64-t*0.77f64);
            let c=center(s,t);
            let col=tint(s,t);
            vertices=vertices.push(Vertex{p:m.mad(c,axis,-w),color:col,share:false});
            vertices=vertices.push(Vertex{p:m.mad(c,axis,w),color:col,share:true});
        }
        for j in 0..3 {
            let a=start+2*j;
            let uv=rectangle(f64_from_u32(j)/3f64,f64_from_u32(j+1)/3f64);
            faces=faces.push(parts.Face{ids:[a,a+1,a+3,a+2],uv:uv});
        }
        start=start+8;
    }
    return Mesh{vertices:vertices.freeze(),faces:faces.freeze()};
}
fn lockFaces(offset:u32)->List<parts.Face> {
    var faces:Buffer<parts.Face>=Buffer.empty();
    let quad=rectangle(0f64,1f64);
    let tri=[p.uv(0f64,0f64),p.uv(1f64,0f64),p.uv(0.5f64,1f64)];
    faces=faces.push(parts.Face{ids:[offset+3,offset+2,offset+1,offset],uv:quad});
    for k in 0..4 {
        let b=rem_or(k+1,4,0);
        for j in 0..2 {
            let i=offset+4*j;
            faces=faces.push(parts.Face{ids:[i+k,i+b,i+b+4,i+k+4],uv:quad});
        }
        faces=faces.push(parts.Face{ids:[offset+8+k,offset+8+b,offset+12],uv:tri});
    }
    return faces.freeze();
}
fn solid(s:Strand,offset:u32)->Mesh {
    var vertices:Buffer<Vertex>=Buffer.empty();
    let axes=[s.side,s.other,r.scale(s.side,-1f64),r.scale(s.other,-1f64)];
    for t in [0f64,0.34f64,0.67f64] {
        let w=s.width*(0.92f64-t*0.5f64);
        let c=center(s,t);
        let col=tint(s,t);
        for axis in axes {vertices=vertices.push(Vertex{p:m.mad(c,axis,w),color:col,share:false});}
    }
    vertices=vertices.push(Vertex{p:center(s,0.97f64),color:tint(s,0.97f64),share:false});
    return Mesh{vertices:vertices.freeze(),faces:lockFaces(offset)};
}
pub fn groom(g:Groom,locks:u32,cards:u32)->Coat {
    let s=strand(g);
    let solidMesh=if hash(g.id*23+79)>0.45f64 {Mesh{vertices:[],faces:[]}} else {solid(s,locks)};
    return Coat{locks:solidMesh,cards:ribbons(s,cards)};
}
