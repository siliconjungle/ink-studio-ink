module Studio.SceneShapes;
import "rig.ink" as r;
import "scene_mesh.ink" as mesh;
import "geometry_math.ink" as math;
import "geometry_spatial.ink" as space;
import "geometry_implicit.ink" as marching;
import "geometry_profile.ink" as profile;
import "portscene_core.ink" as graph;
import "portscene_sdf.ink" as sdf;
import "std:binary64_decimal" as decimal;

// par-geometry-sdf.js. Keep the sampling domain alongside the compiled
// expression. A disjoint intersection still needs a valid sampling domain.
record Field {plan:sdf.Plan,bounds:space.Box,}
record Shape {center:r.Point,radius:f64,half:r.Point,round:f64,major:f64,minor:f64,height:f64,rotation:r.Point,}
pub fn defaults()->Shape {
    return Shape{center:r.zero(),radius:0.7f64,half:r.point(0.6f64,0.6f64,0.6f64),round:0f64,
        major:0.68f64,minor:0.19f64,height:1f64,rotation:r.zero()};
}
fn positive(x:f64)->Bool {return x>=0.0001f64&&x<=1e4f64;}
fn sizes(p:r.Point)->Bool {return positive(p.x)&&positive(p.y)&&positive(p.z);}
fn domain(b:space.Box)->Bool {
    return mesh.vector(b.min)&&mesh.vector(b.max)&&b.min.x<b.max.x&&b.min.y<b.max.y&&b.min.z<b.max.z;
}
fn checked(plan:sdf.Plan,b:space.Box)->Result<Field,String> {
    if plan.work>4096 {return Err("Signed field exceeds its composition budget");}
    if !domain(b) {return Err("Expected finite increasing XYZ bounds");}
    return Ok(Field{plan:plan,bounds:b});
}
pub fn transformSDF(f:Field,t:r.Transform)->Result<Field,String> {
    let det=math.det(t.axes);
    if det==0f64||det-det!=0f64 {return Err("Transforms need finite position/rotation and nonzero scale");}
    return checked(sdf.transform(f.plan,t),space.bounds(t,f.bounds));
}
pub fn boundSDF(f:Field,b:space.Box)->Result<Field,String> {return checked(sdf.bound(f.plan),b);}
fn primitive(kind:String,d:r.Point,half:r.Point,round:f64)->Field {
    let extent=r.scale(half,1.002f64);
    return Field{plan:sdf.primitive(kind,d,round),bounds:space.Box{min:r.scale(extent,-1f64),max:extent}};
}
fn local(kind:String,o:Shape)->Result<Field,String> {
    let a=o.radius;
    let h=o.half;
    if kind=="sphere" && positive(a) {
        let dims=r.point(a,a,a);
        return Ok(primitive(kind,dims,dims,0f64));
    }
    if kind=="box" && sizes(h) && o.round>=0f64 && o.round<=r.min(h.x,r.min(h.y,h.z)) {
        return Ok(primitive(kind,h,h,o.round));
    }
    if kind=="torus" && positive(o.major)&&positive(o.minor)&&o.minor<o.major {
        let x=o.major+o.minor;
        return Ok(primitive(kind,r.point(o.major,o.minor,0f64),r.point(x,o.minor,x),0f64));
    }
    if (kind=="cylinder"||kind=="capsule") && positive(o.height)&&positive(a) {
        let y=o.height/2f64+(if kind=="capsule" {a} else {0f64});
        return Ok(primitive(kind,r.point(a,o.height,0f64),r.point(a,y,a),0f64));
    }
    return Err("Invalid sphere, rounded box, torus, capsule or cylinder dimensions");
}
pub fn shape(kind:String,o:Shape)->Result<Field,String> {
    if !mesh.vector(o.center)||!mesh.vector(o.rotation) {return Err("SDF shape needs a finite center and rotation");}
    let f=local(kind,o)?;
    if o.center==r.zero()&&o.rotation==r.zero() {return Ok(f);}
    return transformSDF(f,space.local(o.center,o.rotation,r.point(1f64,1f64,1f64)));
}
pub fn sample(f:Field,p:r.Point)->sdf.Hit {return sdf.evaluate(f.plan,p);}
fn intersect(a:space.Box,b:space.Box)->space.Box {
    return space.Box{min:space.hi(a.min,b.min),max:space.lo(a.max,b.max)};
}
fn combined(fs:List<Field>,operation:String)->Result<Field,String> {
    let zero=space.Box{min:r.zero(),max:r.zero()};
    let bounds=fs.map(fn(f)=>f.bounds);
    let first=bounds.at_or(0,zero);
    let b=if operation=="subtract" {first} else {if operation=="intersection" {
        foldl(bounds,first,fn(q)=>fn(box)=>intersect(box,q))
    } else {space.enclose(bounds)}};
    return checked(sdf.combine(fs.map(fn(f)=>f.plan),operation),if domain(b) {b} else {space.enclose(bounds)});
}
pub fn combineSDF(fs:List<Field>,operation:String)->Result<Field,String> {
    if length(fs)==0||length(fs)>32||(operation=="subtract"&&length(fs)<2)||
        (operation!="subtract"&&operation!="union"&&operation!="intersection") {return Err("Invalid signed-field combination");}
    return combined(fs,operation);
}
pub fn symmetrySDF(f:Field,axis:String,plane:f64)->Result<Field,String> {
    if plane-plane!=0f64||(axis!="x"&&axis!="y"&&axis!="z") {return Err("Signed field symmetry needs an axis and a finite plane");}
    let u=if axis=="x" {r.point(1f64,0f64,0f64)} else {if axis=="y" {r.point(0f64,1f64,0f64)} else {r.point(0f64,0f64,1f64)}};
    let x=r.sub(r.point(1f64,1f64,1f64),r.scale(u,2f64));
    let other=transformSDF(f,r.Transform{offset:r.scale(u,2f64*plane),axes:r.diagonal(x.x,x.y,x.z)})?;
    return combined([f,other],"union");
}
fn suffix(n:u32)->String {return string_concat("/",decimal.finite(f64_from_u32(n)).fold(fn(s)=>s,fn(unit)=>"0"));}
fn copy(f:Field,q:graph.Copy,prefix:String)->Field {
    let pose=r.Transform{axes:r.identity(),offset:q.position};
    let plan=sdf.transform(f.plan,pose);
    let id=string_concat(prefix,string_concat(suffix(q.ix),string_concat(suffix(q.iy),suffix(q.iz))));
    let tag=sdf.Paint{objectId:id,materialId:"",pigment:0,fixed:1};
    return Field{bounds:space.bounds(pose,f.bounds),plan:if prefix=="" {plan} else {sdf.tag(plan,tag)}};
}
pub fn repeatSDF(f:Field,x:u32,y:u32,z:u32,spacing:r.Point,center:r.Point,prefix:String)->Result<Field,String> {
    if x<1||y<1||z<1||x>32||y>32||z>32||x*y*z>256||!sizes(spacing)||!mesh.vector(center) {
        return Err("Signed field repeat needs positive spacing and 1–256 copies, up to 32 per axis");
    }
    if !validId(prefix,92) {return Err("Signed field repeat needs an ID prefix up to 92 characters without surrounding whitespace");}
    let extra:u32=if prefix=="" {1} else {2};
    if (f.plan.work+extra)*x*y*z>=4096 {return Err("Signed field exceeds its composition budget");}
    let fs=graph.repeats(x,y,z,spacing,center).map(fn(q)=>copy(f,q,prefix));
    return combined(fs,"union");
}

// p29-sdf-conversion.js and p06-implicit-meshing.js. Two adjacent z
// planes suffice. Each lattice point is sampled once, x fastest. Only
// positions cross the Float32 seam before exact welding by toKitMesh.
record Options {resolution:f64,maxCells:u32,maxTriangles:Option<u32>,color:r.Point,}
pub fn options()->Options {return Options{resolution:0.12f64,maxCells:30000,maxTriangles:None,color:mesh.tint()};}
record Surface {sampling:marching.Grid,mesh:mesh.Mesh,}
fn plane(f:Field,g:marching.Grid,k:u32)->List<List<f64>> {
    let xs=marching.coordinates(g.x,0,g.width);
    let ys=marching.coordinates(g.y,0,g.y.n+1);
    let z=marching.coordinates(g.z,k,1).at_or(0,0f64);
    return ys.map(fn(y)=>xs.map(fn(x)=>sample(f,r.point(x,y,z)).value));
}
record Sweep {lower:List<List<f64>>,points:Buffer<r.Point>,remaining:u32,over:Bool,}
fn layer(f:Field,g:marching.Grid,k:u32,state:Sweep)->Sweep {
    let a=state.lower;
    let b=plane(f,g,k+1);
    var points:Buffer<r.Point>=state.points;
    var remaining:u32=state.remaining;
    var over:Bool=false;
    for j in profile.indices(g.y.n) {
        if !over {
            let faces=marching.triangles(g,k*g.plane+j*g.width,a.at_or(j,[]),a.at_or(j+1,[]),b.at_or(j,[]),b.at_or(j+1,[]),false);
            for face in faces {
                if remaining==0 {over=true;} else {
                    remaining=remaining-1;
                    if math.len(face.normal)>=1e-8f64*1e-8f64 {points=points.push(face.a).push(face.b).push(face.c);}
                }
            }
        }
    }
    return Sweep{lower:b,points:points,remaining:remaining,over:over};
}
pub fn sdfMesh(f:Field,o:Options)->Result<Surface,String> {
    if !domain(f.bounds)||!(o.resolution>0f64)||o.resolution-o.resolution!=0f64||o.maxCells<8 {
        return Err("Implicit meshes need a finite box, field and sampling budget");
    }
    if o.maxCells>2000000 {return Err("Implicit mesh extent and sampling budget exceed supported limits");}
    let max:u32=o.maxTriangles.fold(fn(n)=>n,fn(unit)=>24000000);
    if max==0 {return Err("Implicit mesh triangle budget must be a positive integer");}
    let g=marching.grid(f.bounds.min,f.bounds.max,o.resolution,o.maxCells);
    if g.samples>quot_or(120000000,f.plan.work,0) {return Err("Signed field exceeds its sampling work budget");}
    let init=Sweep{lower:plane(f,g,0),points:Buffer.empty(),remaining:max,over:false};
    let out=repeat_until(g.z.n,init,fn(s)=>s.over,fn(k)=>fn(state)=>layer(f,g,k,state));
    if out.over {return Err("Implicit mesh exceeds its triangle budget");}
    let result=mesh.solid(out.points.freeze(),o.color)?;
    return Ok(Surface{sampling:g,mesh:result});
}

// JavaScript checks the UTF-16 length of names and rejects whitespace
// only at the two ends. Multi-byte continuation bytes never add a unit.
fn byte(s:String,i:u32)->u32 {return string_byte_at(s,i).fold(fn(b)=>b,fn(unit)=>0);}
fn whitespace(s:String,i:u32)->Bool {
    let a=byte(s,i);
    let b=byte(s,i+1);
    let c=byte(s,i+2);
    if a<128 {return (a>=9&&a<=13)||a==32;}
    if a==194 {return b==160;}
    if a==225 {return b==154&&c==128;}
    if a==226 {return (b==128&&(c<=138||c==168||c==169||c==175))||(b==129&&c==159);}
    return (a==227&&b==128&&c==128)||(a==239&&b==187&&c==191);
}
fn validId(s:String,limit:u32)->Bool {
    let n=string_byte_len(s);
    if n==0 {return true;}
    if n>limit*3 {return false;}
    var units:u32=0;
    var last:u32=0;
    for i in profile.indices(n) {
        let a=byte(s,i);
        if a<128||a>=192 {
            units=units+1;
            if a>=240 {units=units+1;}
            last=i;
        }
    }
    return units<=limit&&!whitespace(s,0)&&!whitespace(s,last);
}
// Pigment zero inherits the existing color, other values index the
// caller's palette using the same handles as StudioSceneFields.
pub fn tagSDF(f:Field,objectId:String,materialId:String,pigment:u32)->Result<Field,String> {
    if !validId(objectId,100)||!validId(materialId,100) {
        return Err("Signed field IDs need up to 100 characters without surrounding whitespace");
    }
    let paint=sdf.Paint{objectId:objectId,materialId:materialId,pigment:pigment,fixed:1};
    return checked(sdf.tag(f.plan,paint),f.bounds);
}
