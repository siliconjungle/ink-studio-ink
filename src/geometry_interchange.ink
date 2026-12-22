module StudioGeometryInterchange;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "geometry_mesh.ink" as mesh;
import "geometry_profile.ink" as profile;
import "js_number.ink" as number;
import "js_math.ink" as math;

// The host tokenizes text, parses its number literals and handles bytes.
// Resolve OBJ statements in source order so negative references are relative
// to the vertices, UVs and normals declared at that particular line.
record RawCorner { vertex:f64,uv:f64,normal:f64, }
record Line { op:String,name:String,codes:List<u32>,numbers:List<f64>,corners:List<RawCorner>, }
record Material { name:String,rgb:r.Point, }
fn color(name:String,value:r.Point)->Material { return Material{name:name,rgb:value}; }
fn vec(values:List<f64>,i:u32)->r.Point {
    return r.point(values.at_or(i,math.nan()),values.at_or(i+1,math.nan()),values.at_or(i+2,math.nan()));
}
fn tint(codes:List<u32>)->r.Point {
    let start:u32=2166136261;
    let value=foldl(codes,start,fn(c)=>fn(h)=>(h^c)*16777619);
    let a=f64_from_u32(rem_or(value,360,0))/360f64*r.tau();
    return r.point(0.6f64+0.25f64*m.cos(a),0.6f64+0.25f64*m.cos(a-2.094f64),0.6f64+0.25f64*m.cos(a+2.094f64));
}
pub fn mtl(lines:List<Line>)->List<Material> {
    var out:Buffer<Material>=Buffer.empty();
    var id:String="";
    var active:Bool=false;
    for line in lines {
        if line.op=="newmtl" {
            id=line.name;
            out=out.push(color(id,mesh.defaultMaterial()));
            active=true;
        }
        if line.op=="Kd" && active { out=out.push(color(id,vec(line.numbers,0))); }
    }
    return out.freeze();
}
fn material(line:Line,lib:List<Material>)->Material {
    let value=foldl(lib,tint(line.codes),fn(row)=>fn(rgb)=>if row.name==line.name { row.rgb } else { rgb });
    return color(line.name,value);
}
record Materials { rows:List<Material>,current:u32, }
fn selectMaterial(state:Materials,line:Line,lib:List<Material>)->Materials {
    var pos:u32=0;
    var matched:u32=length(state.rows);
    for item in state.rows {
        if item.name==line.name { matched=pos; }
        pos=pos+1;
    }
    if matched<pos { return Materials{rows:state.rows,current:matched}; }
    return Materials{rows:state.rows.concat([material(line,lib)]),current:pos};
}

fn resolve(k:f64,n:u32)->u32 {
    if !is_finite(k) { return 4294967295; }
    return number.uint32(if k<0f64 { f64_from_u32(n)+k } else { k-1f64 });
}
record Corner { vertex:u32,uv:u32,normal:u32, }
record Counts { vertices:u32,uv:u32,normals:u32, }
fn index(c:RawCorner,n:Counts)->Corner {
    return Corner{vertex:resolve(c.vertex,n.vertices),uv:resolve(c.uv,n.uv),normal:resolve(c.normal,n.normals)};
}
record Face { corners:List<Corner>,material:u32, }
record Scan { counts:Counts,materials:Materials,faces:Buffer<Face>, }
fn read(state:Scan,line:Line,lib:List<Material>)->Scan {
    let n=state.counts;
    if line.op=="v" { return Scan{..state,counts:Counts{..n,vertices:n.vertices+1}}; }
    if line.op=="vt" { return Scan{..state,counts:Counts{..n,uv:n.uv+1}}; }
    if line.op=="vn" { return Scan{..state,counts:Counts{..n,normals:n.normals+1}}; }
    if line.op=="usemtl" { return Scan{..state,materials:selectMaterial(state.materials,line,lib)}; }
    if line.op!="f" { return state; }
    let face=Face{corners:line.corners.map(fn(c)=>index(c,n)),material:state.materials.current};
    return Scan{..state,faces:state.faces.push(face)};
}
record Vertices { points:List<r.Point>,colors:List<r.Point>,uv:List<profile.UV>,normals:List<r.Point>, }
fn vertices(lines:List<Line>)->Vertices {
    var points:Buffer<r.Point>=Buffer.empty();
    var colors:Buffer<r.Point>=Buffer.empty();
    var uv:Buffer<profile.UV>=Buffer.empty();
    var normals:Buffer<r.Point>=Buffer.empty();
    var tinted:Bool=false;
    for line in lines {
        let v=line.numbers;
        if line.op=="v" {
            points=points.push(vec(v,0));
            if length(v)>=6 { colors=colors.push(vec(v,3));tinted=true; }
            else { colors=colors.push(mesh.defaultMaterial()); }
        }
        if line.op=="vt" { uv=uv.push(profile.uv(v.at_or(0,math.nan()),1f64-v.at_or(1,math.nan()))); }
        if line.op=="vn" { normals=normals.push(vec(v,0)); }
    }
    return Vertices{points:points.freeze(),colors:if tinted { colors.freeze() } else { [] },uv:uv.freeze(),normals:normals.freeze()};
}
fn polygonNormal(points:List<r.Point>)->r.Point {
    let first=points.at_or(0,r.zero());
    var normal:r.Point=r.zero();
    var i:u32=1;
    for a in points {
        let b=points.at_or(i,first);
        normal=r.add(normal,r.cross(r.sub(a,first),r.sub(b,first)));
        i=i+1;
    }
    return normal;
}
fn axis(v:r.Point)->u32 {
    if m.abs(v.z)>r.max(m.abs(v.x),m.abs(v.y)) { return 2; }
    if m.abs(v.y)>m.abs(v.x) { return 1; }
    return 0;
}
fn project(q:r.Point,axis:u32)->profile.UV {
    if axis==0 { return profile.uv(q.y,q.z); }
    if axis==1 { return profile.uv(q.z,q.x); }
    return profile.uv(q.x,q.y);
}
fn cap(face:Face,points:List<r.Point>,attributes:Bool)->profile.Cap {
    if !attributes || length(face.corners)<=3 {
        let span=face.corners.drop(2);
        return profile.Cap{error:0,faces:span.map_indexed(fn(i)=>fn(v)=>profile.Face{a:0,b:i+1,c:i+2})};
    }
    let positions=face.corners.map(fn(c)=>points.at_or(c.vertex,r.zero()));
    let n=polygonNormal(positions);
    let k=axis(n);
    let flip=if k==0 { n.x<0f64 } else { if k==1 { n.y<0f64 } else { n.z<0f64 } };
    let data=profile.triangulate(positions.map(fn(q)=>project(q,k)),false);
    if !flip { return data; }
    return profile.Cap{..data,faces:data.faces.map(fn(f)=>profile.Face{a:f.c,b:f.b,c:f.a})};
}
record Tri { corners:List<Corner>,material:u32, }
record Geometry { triangles:Buffer<Tri>,error:u32, }
fn triangle(face:Face,id:profile.Face)->Tri {
    let invalid=Corner{vertex:0,uv:4294967295,normal:4294967295};
    return Tri{material:face.material,corners:[id.a,id.b,id.c].map(fn(i)=>face.corners.at_or(i,invalid))};
}
fn triangulate(state:Geometry,face:Face,points:List<r.Point>,attributes:Bool)->Geometry {
    if state.error!=0 { return state; }
    let c=cap(face,points,attributes);
    let data=foldl(c.faces,state.triangles,fn(id)=>fn(out)=>out.push(triangle(face,id)));
    return Geometry{triangles:data,error:c.error};
}
record Obj { data:Vertices,materials:List<Material>,triangles:List<Tri>,error:u32, }
pub fn obj(lines:List<Line>,lib:List<Material>,attributes:Bool)->Obj {
    let vertices=vertices(lines);
    let mats=Materials{rows:[color("default",mesh.defaultMaterial())],current:0};
    let start=Scan{counts:Counts{vertices:0,uv:0,normals:0},materials:mats,faces:Buffer.empty()};
    let scan=foldl(lines,start,fn(line)=>fn(state)=>read(state,line,lib));
    let empty=Geometry{triangles:Buffer.empty(),error:0};
    let result=foldl(scan.faces.freeze(),empty,fn(f)=>fn(state)=>triangulate(state,f,vertices.points,attributes));
    return Obj{data:vertices,materials:scan.materials.rows,triangles:result.triangles.freeze(),error:result.error};
}
record ObjFace { announce:Bool,material:u32,corners:List<f64>, }
pub fn faceLines(indices:List<u32>,mats:List<u32>)->List<ObjFace> {
    var out:Buffer<ObjFace>=Buffer.empty();
    var previous:u32=4294967295;
    var i:u32=0;
    for index in indices {
        if rem_or(i,3,0)==0 {
            let current=mats.at_or(quot_or(i,3,0),0);
            let ids=[index,indices.at_or(i+1,0),indices.at_or(i+2,0)].map(fn(v)=>f64_from_u32(v)+1f64);
            out=out.push(ObjFace{announce:current!=previous,material:current,corners:ids});
            previous=current;
        }
        i=i+1;
    }
    return out.freeze();
}

// glTF accessors specify the component representation separately from the
// vector width. The host supplies DataView reads and retains the source buffer.
record Accessor { size:u32,width:u32,method:String,top:f64,scale:f64,integers:Bool,stride:u32, }
fn width(kind:String)->u32 {
    if kind=="SCALAR" { return 1; }
    if kind=="VEC2" { return 2; }
    if kind=="VEC3" { return 3; }
    if kind=="VEC4" { return 4; }
    return if kind=="MAT4" { 16 } else { 0 };
}
fn layout(method:String,size:u32,top:f64,kind:String,normalized:Bool,stride:u32)->Accessor {
    let n=width(kind);
    return Accessor{size:size,width:n,method:method,top:top,scale:if normalized { 1f64/top } else { 1f64 },
        integers:top!=1f64 && !normalized,stride:if stride==0 { size*n } else { stride }};
}
pub fn accessor(code:u32,kind:String,normalized:Bool,stride:u32)->Accessor {
    if code==5120 { return layout("getInt8",1,127f64,kind,normalized,stride); }
    if code==5121 { return layout("getUint8",1,255f64,kind,normalized,stride); }
    if code==5122 { return layout("getInt16",2,32767f64,kind,normalized,stride); }
    if code==5123 { return layout("getUint16",2,65535f64,kind,normalized,stride); }
    if code==5125 { return layout("getUint32",4,4294967295f64,kind,normalized,stride); }
    if code==5126 { return layout("getFloat32",4,1f64,kind,normalized,stride); }
    return layout("",0,1f64,kind,false,stride);
}
pub fn gamma(v:f64)->f64 { return math.pow(v,1f64/2.2f64); }
pub fn baseColor(p:r.Point)->r.Point { return r.point(gamma(p.x),gamma(p.y),gamma(p.z)); }
fn transform(p:r.Point,t:List<f64>)->r.Point {
    return r.point(t.at_or(0,0f64)*p.x+t.at_or(4,0f64)*p.y+t.at_or(8,0f64)*p.z+t.at_or(12,0f64),
        t.at_or(1,0f64)*p.x+t.at_or(5,0f64)*p.y+t.at_or(9,0f64)*p.z+t.at_or(13,0f64),
        t.at_or(2,0f64)*p.x+t.at_or(6,0f64)*p.y+t.at_or(10,0f64)*p.z+t.at_or(14,0f64));
}
fn tinted(p:r.Point,tint:r.Point)->r.Point {
    let c=baseColor(p);
    return r.point(c.x*tint.x,c.y*tint.y,c.z*tint.z);
}
record Primitive { points:List<r.Point>,colors:List<r.Point>,indices:List<u32>, }
pub fn primitive(t:List<f64>,points:List<r.Point>,colors:List<r.Point>,mat:r.Point,tint:Bool,
    indexed:Bool,indices:List<u32>,base:u32)->Primitive {
    let rgb=if tint { mat } else { r.point(1f64,1f64,1f64) };
    let positions=points.map(fn(p)=>transform(p,t));
    let values=points.map_indexed(fn(i)=>fn(p)=>
        if length(colors)==0 { mat } else { tinted(colors.at_or(i,r.zero()),rgb) });
    let ids=if indexed { indices } else { profile.indices(length(points)) };
    let source=ids.take(quot_or(length(ids),3,0)*3);
    return Primitive{points:positions,colors:values,indices:source.map(fn(i)=>i+base)};
}
pub fn roots(children:List<List<u32>>)->List<u32> {
    var used:Buffer<Bool>=buffer_fill(length(children),false);
    for list in children {
        for i in list { used=used.set(i,true); }
    }
    var out:Buffer<u32>=Buffer.empty();
    for j in profile.indices(length(children)) {
        if !used.at_or(j,false) { out=out.push(j); }
    }
    return out.freeze();
}
pub fn validLayout(n:f64)->Bool { return n>=0f64 && n<=31f64 && n==floor(n); }
pub fn binding(name:String,mask:Bool)->Bool {
    return mask || name=="pigment" || name=="normal" || name=="metallicRoughness" || name=="emission" ||
        name=="decal" || name=="bake" || name=="masks";
}
record Binding { name:String,layout:u32, }
fn find(rows:List<Binding>,name:String,otherwise:u32)->u32 {
    return foldl(rows,otherwise,fn(row)=>fn(value)=>if row.name==name { row.layout } else { value });
}
pub fn resolveUV(rows:List<Binding>,name:String)->u32 {
    let useBake=name=="normal" || name=="metallicRoughness" || name=="emission" || name=="masks";
    let default=if useBake { find(rows,"bake",0) } else { 0 };
    return find(rows,name,default);
}
record Choices { name:String,sets:List<u32>,metadata:Bool, }
pub fn assignments(channels:List<Choices>)->List<Binding> {
    var out:Buffer<Binding>=Buffer.empty();
    for ch in channels {
        let first=ch.sets.at_or(0,0);
        if length(ch.sets)==1 && (first!=0 || ch.metadata) { out=out.push(Binding{name:ch.name,layout:first}); }
    }
    return out.freeze();
}
pub fn conflicts(channels:List<Choices>,textures:List<Choices>,rows:List<Binding>)->List<Choices> {
    var out:Buffer<Choices>=Buffer.empty();
    for ch in channels { if length(ch.sets)>1 { out=out.push(Choices{..ch,sets:ch.sets.sort()}); } }
    for t in textures {
        let done=foldl(channels,false,fn(ch)=>fn(b)=>b || (ch.name==t.name && length(ch.sets)>1));
        let expected=resolveUV(rows,t.name);
        let seen=foldl(t.sets,false,fn(k)=>fn(b)=>b || k==expected);
        let sets=if seen { t.sets } else { t.sets.concat([expected]) };
        if !done && length(sets)>1 { out=out.push(Choices{..t,sets:sets.sort()}); }
    }
    return out.freeze();
}

// Classify a GLB chunk without passing the entire binary buffer through the
// value ABI. Offsets use binary64 so a truncated length cannot wrap to zero.
pub fn validHeader(magic:u32)->Bool { return magic==0x46546c67; }
record Chunk { kind:u32,start:f64,end:f64, }
pub fn chunk(pos:f64,size:u32,tag:u32)->Chunk {
    let kind:u32=if tag==0x4e4f534a { 1 } else { if tag==0x004e4942 { 2 } else { 0 } };
    return Chunk{kind:kind,start:pos+8f64,end:pos+8f64+f64_from_u32(size)};
}
