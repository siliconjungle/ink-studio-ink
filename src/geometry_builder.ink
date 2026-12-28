module StudioGeometryBuilder;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "geometry_mesh.ink" as g;
import "geometry_profile.ink" as profile;
import "geometry_spatial.ink" as space;
import "geometry_interchange.ink" as io;
import "scene_mesh.ink" as mesh;

// p02-procedural-mesh. Groups address consecutive corners, not welded
// vertices. Keep source precision until finish, including for bounds.
record Meta {owner:String,surface:String,material:String,}
record Group {meta:Meta,start:u32,count:u32,}
record Attributes {meta:Meta,uv:Option<List<profile.UV>>,normals:Option<List<r.Point>>,}
record Builder {corners:Buffer<g.Corner>,groups:Buffer<Group>,error:String,}
record Mesh {corners:List<g.Corner>,groups:List<Group>,bounds:Option<space.Box>,}
pub fn builder()->Builder {return Builder{corners:Buffer.empty(),groups:Buffer.empty(),error:""};}
pub fn attributes(owner:String,surface:String,material:String)->Attributes {
    return Attributes{meta:Meta{owner:owner,surface:surface,material:material},uv:None,normals:None};
}
fn finite(v:r.Point)->Bool {return is_finite(v.x)&&is_finite(v.y)&&is_finite(v.z);}
pub fn local(position:r.Point,rotation:r.Point,scale:r.Point)->Result<r.Transform,String> {
    if !finite(position)||!finite(rotation)||!finite(scale)||m.abs(scale.x)<1e-8f64||m.abs(scale.y)<1e-8f64||m.abs(scale.z)<1e-8f64 {
        return Err("Invalid affine transform");
    }
    return Ok(space.local(position,rotation,scale));
}
fn group(groups:Buffer<Group>,meta:Meta,start:u32)->Buffer<Group> {
    let item=Group{meta:meta,start:start,count:3};
    if groups.len()==0 {return groups.push(item);}
    let i=groups.len()-1;
    let last=groups.at_or(i,item);
    if g.grouping(last.meta==meta,last.start,last.count,start) {
        return groups.set(i,Group{..last,count:last.count+3});
    }
    return groups.push(item);
}
fn valid(v:g.Corner)->Bool {return finite(v.p)&&finite(v.n)&&is_finite(v.u)&&is_finite(v.v);}
fn emit(out:Builder,a:g.Corner,b:g.Corner,c:g.Corner,meta:Meta)->Builder {
    if !valid(a)||!valid(b)||!valid(c) {return Builder{..out,error:"Invalid corner attributes"};}
    if !g.face(a.p,b.p,c.p).emit {return out;}
    let start=out.corners.len();
    let rows=group(out.groups,meta,start);
    return Builder{corners:out.corners.push(a).push(b).push(c),groups:rows,error:out.error};
}
fn corner(v:r.Point,normal:r.Point,uv:profile.UV)->g.Corner {
    return g.Corner{p:v,n:normal,u:uv.x,v:uv.y};
}
fn build(out:Builder,points:List<r.Point>,a:Attributes,ids:List<u32>)->Builder {
    let fallback=profile.uv(0f64,0f64);
    let uv=a.uv.fold(fn(rows)=>rows,fn(unit)=>buffer_fill(length(points),fallback).freeze());
    let ns=a.normals.fold(fn(rows)=>rows,fn(unit)=>[]);
    if length(uv)!=length(points)||(a.normals!=None&&length(ns)!=length(points)) {
        return Builder{..out,error:"Invalid attribute count"};
    }
    var state:Builder=out;
    var i:u32=0;
    while i<length(ids) limit 2 {
        let x=ids.at_or(i,0);
        let y=ids.at_or(i+1,0);
        let z=ids.at_or(i+2,0);
        let p=points.at_or(x,r.zero());
        let q=points.at_or(y,r.zero());
        let v=points.at_or(z,r.zero());
        let normal=g.face(p,q,v).normal;
        let first=corner(p,ns.at_or(x,normal),uv.at_or(x,fallback));
        let second=corner(q,ns.at_or(y,normal),uv.at_or(y,fallback));
        let last=corner(v,ns.at_or(z,normal),uv.at_or(z,fallback));
        state=emit(state,first,second,last,a.meta);
        i=i+3;
    }
    return state;
}
pub fn triangle(out:Builder,a:r.Point,b:r.Point,c:r.Point,info:Attributes)->Builder {
    return build(out,[a,b,c],info,[0,1,2]);
}
pub fn quad(out:Builder,a:r.Point,b:r.Point,c:r.Point,d:r.Point,info:Attributes)->Builder {
    let uv=g.defaultUV().map(fn(v)=>profile.uv(v.at_or(0,0f64),v.at_or(1,0f64)));
    let resolved=if info.uv==None {Attributes{..info,uv:Some(uv)}} else {info};
    return build(out,[a,b,c,d],resolved,g.quad());
}
fn ordered(groups:List<Group>,size:u32)->Bool {
    var i:u32=0;
    var ok:Bool=true;
    for row in groups {
        ok=ok&&row.start==i&&row.count<=size-i&&rem_or(row.count,3,1)==0;
        if ok {i=i+row.count;}
    }
    return ok&&i==size;
}
pub fn append(out:Builder,input:Mesh,t:r.Transform)->Builder {
    if !ordered(input.groups,length(input.corners)) {return Builder{..out,error:"Invalid triangle groups"};}
    let moved=g.append(t,input.corners);
    let blank=corner(r.zero(),r.zero(),profile.uv(0f64,0f64));
    var state:Builder=out;
    for row in input.groups {
        for j in profile.indices(quot_or(row.count,3,0)) {
            let i=row.start+j*3;
            state=emit(state,moved.at_or(i,blank),moved.at_or(i+1,blank),moved.at_or(i+2,blank),row.meta);
        }
    }
    return state;
}
fn single(p:r.Point)->r.Point {return r.point(g.single(p.x),g.single(p.y),g.single(p.z));}
fn pack(v:g.Corner)->g.Corner {
    return g.Corner{p:single(v.p),n:single(v.n),u:g.single(v.u),v:g.single(v.v)};
}
pub fn finish(out:Builder)->Result<Mesh,String> {
    if out.error!="" {return Err(out.error);}
    let rows=out.corners.freeze();
    let box:Option<space.Box>=if length(rows)==0 {None} else {Some(g.bounds(rows.map(fn(v)=>v.p)))};
    return Ok(Mesh{corners:rows.map(fn(v)=>pack(v)),groups:out.groups.freeze(),bounds:box});
}

// Match JSON.stringify([owner,material]), including escaped author IDs.
fn slice(s:String,a:u32,b:u32)->String {return string_slice(s,a,b).fold(fn(v)=>v,fn(unit)=>"");}
fn hex(n:u32)->String {return slice("0123456789abcdef",n,n+1);}
fn escape(v:u32)->String {
    if v==34 {return "\\\"";}
    if v==92 {return "\\\\";}
    if v==8 {return "\\b";}
    if v==9 {return "\\t";}
    if v==10 {return "\\n";}
    if v==12 {return "\\f";}
    if v==13 {return "\\r";}
    return string_concat("\\u00",string_concat(hex(quot_or(v,16,0)),hex(v&15)));
}
fn quote(s:String)->String {
    var out:String="\"";
    var start:u32=0;
    for i in profile.indices(string_byte_len(s)) {
        let v=string_byte_at(s,i).fold(fn(n)=>n,fn(unit)=>0);
        if v==34||v==92||v<32 {
            out=string_concat(out,string_concat(slice(s,start,i),escape(v)));
            start=i+1;
        }
    }
    return string_concat(out,string_concat(slice(s,start,string_byte_len(s)),"\""));
}
fn materialKey(meta:Meta)->String {
    let pair=string_concat(quote(meta.owner),string_concat(",",quote(meta.material)));
    return string_concat("[",string_concat(pair,"]"));
}
fn unit(v:f64)->Bool {return v>=0f64&&v<=1f64;}
fn slot(names:List<String>,id:String)->u32 {
    var found:u32=length(names);
    var i:u32=0;
    for s in names {if id==s {found=i;}i=i+1;}
    return found;
}
pub fn toKitMesh(input:Mesh,resolve:fn(String,String)->r.Point)->Result<mesh.Mesh,String> {
    if !ordered(input.groups,length(input.corners)) {return Err("Invalid triangle groups");}
    let table=materials(input.groups);
    let colors=table.pairs.map(fn(v)=>resolve(v.owner,v.material));
    return indexed(input,table,colors);
}
record Materials {slots:List<u32>,pairs:List<Meta>,}
fn materials(groups:List<Group>)->Materials {
    var names:List<String>=[];
    var pairs:Buffer<Meta>=Buffer.empty();
    var tmat:Buffer<u32>=Buffer.empty();
    for row in groups {
        let key=materialKey(row.meta);
        let index=slot(names,key);
        if index==length(names) {
            names=names.concat([key]);
            pairs=pairs.push(row.meta);
        }
        for j in profile.indices(quot_or(row.count,3,0)) {tmat=tmat.push(index);}
    }
    return Materials{slots:tmat.freeze(),pairs:pairs.freeze()};
}
fn indexed(input:Mesh,table:Materials,colors:List<r.Point>)->Result<mesh.Mesh,String> {
    if !foldl(colors,true,fn(v)=>fn(ok)=>ok&&unit(v.x)&&unit(v.y)&&unit(v.z)) {return Err("Material resolver must return normalized RGB");}
    let mats=table.pairs.map_indexed(fn(i)=>fn(v)=>io.Material{name:materialKey(v),rgb:colors.at_or(i,r.zero())});
    let data=g.weld(input.corners.map(fn(v)=>v.p));
    return Ok(mesh.make(mesh.flatten(data.positions),data.triangles,[],table.slots,mats));
}

// Preserve every profile vertex so a wall edge and its cap weld without
// T junctions. Use the XY cap and +Z band convention of p47-mosaic-surfaces.
fn vertex(loop:List<profile.UV>,i:u32,z:f64)->r.Point {
    let p=loop.at_or(i,profile.uv(0f64,0f64));
    return r.point(p.x,p.y,z);
}
fn cap(out:Builder,loop:List<profile.UV>,faces:List<profile.Face>,z:f64,reverse:Bool,info:Attributes)->Builder {
    var state:Builder=out;
    for f in faces {
        let a=vertex(loop,f.a,z);
        let b=vertex(loop,f.b,z);
        let c=vertex(loop,f.c,z);
        state=triangle(state,if reverse {c} else {a},b,if reverse {a} else {c},info);
    }
    return state;
}
fn walls(out:Builder,loop:List<profile.UV>,lo:f64,hi:f64,info:Attributes)->Builder {
    var state:Builder=out;
    var i:u32=0;
    for p in loop {
        let j=rem_or(i+1,length(loop),0);
        state=quad(state,vertex(loop,i,lo),vertex(loop,j,lo),vertex(loop,j,hi),vertex(loop,i,hi),info);
        i=i+1;
    }
    return state;
}
pub fn extrude(out:Builder,points:List<profile.UV>,lo:f64,hi:f64,top:Meta,side:Meta)->Builder {
    let validPoints=foldl(points,true,fn(p)=>fn(ok)=>ok&&is_finite(p.x)&&is_finite(p.y));
    if !validPoints||length(points)<3||!is_finite(lo)||!is_finite(hi)||hi-lo<=1e-8f64 {
        return Builder{..out,error:"Invalid extrusion profile or elevations"};
    }
    let area=foldl(profile.ring(points),0f64,fn(edge)=>fn(v)=>v+edge.a.x*edge.b.y-edge.a.y*edge.b.x);
    let loop=if area<0f64 {profile.indices(length(points)).map(fn(i)=>points.at_or(length(points)-1-i,profile.uv(0f64,0f64)))} else {points};
    let plan=profile.triangulate(loop,true);
    if plan.error!=0 {return Builder{..out,error:"Cannot tessellate profile"};}
    let info=Attributes{meta:top,uv:None,normals:None};
    let front=cap(out,loop,plan.faces,hi,false,info);
    let back=cap(front,loop,plan.faces,lo,true,info);
    return walls(back,loop,lo,hi,Attributes{..info,meta:side});
}
