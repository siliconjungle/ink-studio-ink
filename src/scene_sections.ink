module Studio.SceneSections;
import "rig.ink" as r;
import "js_math.ink" as math;
import "geometry_math.ink" as geo;
import "geometry_mesh.ink" as geometry;
import "geometry_curve.ink" as curve;
import "geometry_profile.ink" as profile;
import "geometry_interchange.ink" as io;
import "portmesh_core.ink" as topology;
import "portscene_services.ink" as sections;
import "scene_mesh.ink" as mesh;

// p59a-section-meshes.js sweep -> p04a-mesh-topology.js triangulate.
// Keep section/corner identity until the area-angle fans have been solved.
// A UV seam splits output vertices without splitting the smoothing fan.
record Override {width:Option<f64>,height:Option<f64>,roll:Option<f64>,crease:f64,material:Option<io.Material>,}
pub fn style()->Override {return Override{width:None,height:None,roll:None,crease:0f64,material:None};}
record Options {
    rows:List<Override>,creases:List<u32>,
    profile:sections.SweepProfile,twist:f64,sides:u32,up:r.Point,caps:Option<Bool>,
    material:io.Material,capMaterial:Option<io.Material>,
}
pub fn defaults()->Options {
    return Options{rows:[],creases:[],profile:sections.SweepProfile{shape:"flat",w:0.1f64,h:0.02f64,fold:0f64,cup:0f64,round:0.3f64},
        twist:0f64,sides:32,up:r.point(0f64,1f64,0f64),caps:None,
        material:io.Material{name:"default",rgb:geometry.defaultMaterial()},capMaterial:None};
}
record Face {corners:List<sections.Corner>,cap:Bool,row:u32,column:u32,material:u32,}
record Cage {rows:List<sections.Station>,creases:List<Bool>,rings:List<List<r.Point>>,faces:List<Face>,sides:u32,materials:List<io.Material>,}
fn coordinate(v:f64)->f64 {
    let x=floor(math.abs(v)*1e9f64+0.5f64)/1e9f64;
    return if v<0f64&&x!=0f64 {-x} else {x};
}
fn rounded(p:r.Point)->r.Point {return r.point(coordinate(p.x),coordinate(p.y),coordinate(p.z));}
fn setting(o:Options,i:u32)->Override {return o.rows.at_or(i,style());}
fn ring(frame:curve.Frame,o:Options,cols:List<f64>,i:u32)->List<r.Point> {
    let row=setting(o,i);
    let shape=sections.SweepProfile{..o.profile,w:row.width.fold(fn(x)=>x,fn(u)=>o.profile.w),h:row.height.fold(fn(x)=>x,fn(u)=>o.profile.h)};
    let roll=row.roll.fold(fn(x)=>x,fn(u)=>sections.roll(o.twist,frame.t));
    return sections.sweptSection(frame.p,frame.binormal,frame.normal,roll,shape,cols).map(fn(p)=>rounded(p));
}
fn shifts(items:List<sections.Corner>,offset:u32)->List<sections.Corner> {
    return items.map(fn(c)=>sections.Corner{..c,row:c.row+offset});
}
fn faces(layout:sections.Layout,cols:List<f64>,creases:List<Bool>,loft:Bool,offset:u32)->List<Face> {
    var out:Buffer<Face>=Buffer.empty();
    for band in layout.bands {
        for tile in sections.bandStrip(band,cols,creases,loft).tiles {
            out=out.push(Face{corners:shifts(tile.corners,offset),cap:false,row:band.a+offset,column:tile.column,material:0});
        }
    }
    for end in layout.ends {
        out=out.push(Face{corners:shifts(sections.capCorners(end,cols),offset),cap:true,row:end.row+offset,column:0,material:0});
    }
    return out.freeze();
}
fn flags(o:Options,n:u32)->List<Bool> {
    return profile.indices(n).map(fn(i)=>foldl(o.creases,false,fn(k)=>fn(found)=>found||i==k));
}
fn validRow(row:Override)->Bool {
    return row.crease>=0f64&&row.crease<=1f64&&row.width.fold(fn(x)=>x>1e-8f64&&x<=1e5f64,fn(u)=>true)&&
        row.height.fold(fn(x)=>x>1e-8f64&&x<=1e5f64,fn(u)=>true)&&row.roll.fold(fn(x)=>math.abs(x)<=1e5f64,fn(u)=>true);
}
fn finish(c:Cage,o:Options)->Result<Cage,String> {
    if length(o.rows)>0&&length(o.rows)!=length(c.rings) {return Err("Section settings must match the rings");}
    if !foldl(o.rows,true,fn(row)=>fn(ok)=>ok&&validRow(row)) {return Err("Invalid section settings");}
    let count:u32=foldl(c.creases,0,fn(v)=>fn(n)=>if v {n+1} else {n});
    if count!=length(o.creases) {return Err("Crease columns must be distinct and in range");}
    if length(c.faces)==0 {return Err("The source produced no faces");}
    return assign(c,o);
}
fn assign(c:Cage,o:Options)->Result<Cage,String> {
    var mats:List<io.Material>=[];
    var slots:Map<u32,u32>=Map.empty();
    var out:Buffer<Face>=Buffer.empty();
    for face in c.faces {
        let owner=setting(o,face.row).material.fold(fn(m)=>m,fn(u)=>o.material);
        let mat=if face.cap {o.capMaterial.fold(fn(m)=>m,fn(u)=>owner)} else {owner};
        let key=if face.cap {face.row+256} else {face.row};
        var slot:u32=slots.get_or(key,length(mats));
        if slot==length(mats) {
            slot=foldl(profile.indices(length(mats)),slot,fn(i)=>fn(k)=>if mats.at_or(i,mat).name==mat.name {i} else {k});
            if slot==length(mats) {mats=mats.concat([mat]);}
            slots=slots.set(key,slot);
        }
        out=out.push(Face{..face,material:slot});
    }
    if !foldl(mats,true,fn(m)=>fn(ok)=>ok&&mesh.color(m.rgb)&&m.name!="") {return Err("Invalid section material");}
    return Ok(Cage{..c,faces:out.freeze(),materials:mats});
}
fn straight(rings:List<List<r.Point>>,cols:List<f64>,o:Options,caps:Bool,closed:Bool,loft:Bool,winding:f64,mirror:Bool)->Result<Cage,String> {
    let rows=profile.indices(length(rings)).map(fn(i)=>sections.Station{pole:false,crease:setting(o,i).crease});
    let chain=sections.straightChain(caps,winding);
    let layout=sections.sectionLayout(rows,closed,caps,chain.reverse,mirror,chain.lo,chain.hi);
    let flags=flags(o,length(cols));
    return finish(Cage{rings:rings,rows:rows,creases:flags,faces:faces(layout,cols,flags,loft,0),sides:length(cols),materials:[]},o);
}
fn valid(o:Options)->Bool {
    let q=o.profile;
    return (q.shape=="round"||q.shape=="rect"||q.shape=="flat") && q.w>1e-8f64&&q.w<=1e5f64&&q.h>1e-8f64&&q.h<=1e5f64&&
        math.abs(q.fold)<r.pi()/2f64&&math.abs(q.cup)<=1e5f64&&q.round>=0f64&&q.round<=1f64&&
        math.abs(o.twist*r.tau())<=1e5f64&&mesh.vector(o.up);
}
fn station(row:List<f64>)->Bool {
    return length(row)==3&&foldl(row,true,fn(x)=>fn(ok)=>ok&&math.abs(x)<=1e5f64);
}
record Route {frames:List<curve.Frame>,closed:Bool,caps:Bool,}
fn route(path:mesh.Path,o:Options)->Result<Route,String> {
    let caps=o.caps.fold(fn(b)=>b,fn(unit)=>!path.closed);
    if o.sides<3||o.sides>128||(caps&&path.closed)||(!caps&&o.capMaterial!=None) {return Err("Invalid sampling or cap settings");}
    if !valid(o) {return Err("Invalid sweep frame or profile");}
    let raw=path.points;
    if length(raw)<2||length(raw)>257||!foldl(raw,true,fn(row)=>fn(ok)=>ok&&station(row)) {
        return Err("Sweep mesh needs 2–256 sections, plus an optional repeated seam");
    }
    let pts=raw.map(fn(p)=>r.point(p.at_or(0,0f64),p.at_or(1,0f64),p.at_or(2,0f64)));
    let repeated=path.closed&&geo.dist(pts.at_or(0,r.zero()),pts.at_or(length(pts)-1,r.zero()))<1e-8f64;
    let stations=if repeated {pts.take(length(pts)-1)} else {pts};
    if length(stations)>256||(path.closed&&length(stations)<3)||!sections.distinctStations(stations,path.closed) {
        return Err("Sweep stations need distinct adjacent positions");
    }
    let chain=if path.closed {stations.concat(stations.take(1))} else {stations};
    let frames=curve.transport(chain,o.up,path.closed).take(length(stations));
    return Ok(Route{frames:frames,closed:path.closed,caps:caps});
}
// Mesh profiles evaluate directly at each transport station. No float32
// lookup table here. Explicit section edits override the generated values.
record Dimensions {width:f64,height:f64,twist:f64,}
fn override(row:Override,v:Dimensions,t:f64)->Override {
    return Override{..row,width:if row.width==None {Some(v.width)} else {row.width},
        height:if row.height==None {Some(v.height)} else {row.height},
        roll:if row.roll==None {Some(sections.roll(v.twist,t))} else {row.roll}};
}
pub fn author(path:mesh.Path,o:Options,profileAt:fn(f64)->Dimensions)->Result<Options,String> {
    let chain=route(path,o)?;
    if length(o.rows)>0&&length(o.rows)!=length(chain.frames) {return Err("Section settings must match the rings");}
    let rows=chain.frames.map_indexed(fn(i)=>fn(f)=>override(setting(o,i),profileAt(f.t),f.t));
    if !foldl(rows,true,fn(row)=>fn(ok)=>ok&&validRow(row)) {return Err("Invalid section settings");}
    return Ok(Options{..o,rows:rows});
}
pub fn cage(path:mesh.Path,o:Options)->Result<Cage,String> {
    let chain=route(path,o)?;
    let frames=chain.frames;
    let cols=profile.indices(o.sides).map(fn(i)=>f64_from_u32(i)/f64_from_u32(o.sides));
    let rings=frames.map_indexed(fn(i)=>fn(f)=>ring(f,o,cols,i));
    return straight(rings,cols,o,chain.caps,chain.closed,false,1f64,false);
}
fn position(c:Cage,p:sections.Corner)->r.Point {return c.rings.at_or(p.row,[]).at_or(p.column,r.zero());}
fn blank()->sections.Corner {return sections.Corner{row:0,column:0,uv:[]};}
fn id(c:Cage,p:sections.Corner)->u32 {return p.row*c.sides+p.column;}
fn points(c:Cage,f:Face)->List<r.Point> {return f.corners.map(fn(q)=>geometry.roundPoint(position(c,q)));}
fn weight(ps:List<r.Point>,i:u32,area:r.Point,n:r.Point)->r.Point {
    let count=length(ps);
    let a=ps.at_or(rem_or(i+count-1,count,0),r.zero());
    let b=ps.at_or(i,r.zero());
    let d=ps.at_or(rem_or(i+1,count,0),r.zero());
    let angle=topology.corner(a,b,d,n);
    return topology.weighted(n,area,math.acos(angle.cosine),angle.reflex,true,true);
}
// A rim crease divides incoming from outgoing bands. A profile crease
// divides the two adjacent columns. Pole corners share the same vertex,
// with smoothing fans delimited by the preceding hard meridian.
fn fan(c:Cage,f:Face,p:sections.Corner)->u32 {
    let row=c.rows.at_or(p.row,sections.Station{pole:false,crease:0f64});
    if row.pole {
        var k:u32=0;
        for i in profile.indices(c.sides) {
            let j=rem_or(f.column+1+i,c.sides,0);
            if c.creases.at_or(j,false) {k=j;}
        }
        return p.row*c.sides*4+k;
    }
    let rim:u32=if row.crease>0f64&&f.row!=p.row {2} else {0};
    let edge:u32=if c.creases.at_or(p.column,false)&&f.column!=p.column {1} else {0};
    return id(c,p)*4+rim+edge;
}
record Sum {normal:r.Point,count:u32,}
fn zero()->Sum {return Sum{normal:r.zero(),count:0};}
fn normals(c:Cage)->List<r.Point> {
    var sums:Buffer<Sum>=buffer_fill(length(c.rings)*c.sides*4,zero());
    for face in c.faces {
        if !face.cap {
            let ps=points(c,face);
            let area=topology.polygon(ps,ps.at_or(0,r.zero()));
            let n=topology.direction(area);
            for i in profile.indices(length(ps)) {
                let j=fan(c,face,face.corners.at_or(i,blank()));
                let old=sums.at_or(j,zero());
                let sum=r.add(old.normal,weight(ps,i,area,n));
                sums=sums.set(j,Sum{normal:sum,count:old.count+1});
            }
        }
    }
    return sums.freeze().map(fn(v)=>if v.count>1 {topology.direction(v.normal)} else {r.zero()});
}
record Slot {index:u32,normal:r.Point,uv:List<f64>,}
record Packed {
    ids:Map<u32,List<Slot>>,count:u32,pos:Buffer<r.Point>,ns:Buffer<r.Point>,uv:Buffer<f64>,
    tri:Buffer<u32>,tmat:Buffer<u32>,error:Bool,
}
fn push(s:Packed,c:Cage,p:sections.Corner,n:r.Point)->Packed {
    let key=id(c,p);
    let slots=s.ids.get_or(key,[]);
    let slot=foldl(slots,s.count,fn(item)=>fn(k)=>if item.uv==p.uv&&item.normal==n {item.index} else {k});
    let tri=s.tri.push(slot);
    if slot!=s.count {return Packed{..s,tri:tri};}
    let next=slots.concat([Slot{index:slot,normal:n,uv:p.uv}]);
    return Packed{..s,tri:tri,count:s.count+1,ids:s.ids.set(key,next),pos:s.pos.push(position(c,p)),ns:s.ns.push(n),
        uv:s.uv.push(p.uv.at_or(0,0f64)).push(p.uv.at_or(1,0f64))};
}
fn triangle(s:Packed,c:Cage,f:Face,ns:List<r.Point>,ids:List<u32>)->Packed {
    let corners=ids.map(fn(i)=>f.corners.at_or(i,blank()));
    let dirs=corners.map(fn(p)=>if f.cap {r.zero()} else {ns.at_or(fan(c,f,p),r.zero())});
    let active=foldl(dirs,false,fn(n)=>fn(v)=>v||n!=r.zero());
    // Triangle fallback uses authored coordinates. Fan weights use Float32 points.
    let ps=corners.map(fn(p)=>position(c,p));
    let flat=if active {topology.direction(topology.polygon(ps,ps.at_or(0,r.zero())))} else {r.zero()};
    var out:Packed=s;
    for i in profile.indices(3) {
        let n=dirs.at_or(i,r.zero());
        out=push(out,c,corners.at_or(i,blank()),if n==r.zero() {flat} else {n});
    }
    return Packed{..out,tmat:out.tmat.push(f.material)};
}
fn emit(s:Packed,c:Cage,f:Face,ns:List<r.Point>)->Packed {
    if s.error {return s;}
    let tris=topology.tessellate(points(c,f),4);
    if tris.error!=0 {return Packed{..s,error:true};}
    return foldl(tris.faces,s,fn(t)=>fn(state)=>triangle(state,c,f,ns,[t.a,t.b,t.c]));
}
pub fn triangulate(c:Cage)->Result<mesh.Mesh,String> {
    let ns=normals(c);
    let init=Packed{ids:Map.empty(),count:0,pos:Buffer.empty(),ns:Buffer.empty(),uv:Buffer.empty(),
        tri:Buffer.empty(),tmat:Buffer.empty(),error:false};
    let out=foldl(c.faces,init,fn(f)=>fn(s)=>emit(s,c,f,ns));
    if out.error {return Err("Section face needs a simple polygon with nonzero area");}
    return mesh.indexed(mesh.Mesh{pos:mesh.flatten(out.pos.freeze()),tri:out.tri.freeze(),vcol:[],tmat:out.tmat.freeze(),
        normals:if foldl(ns,false,fn(v)=>fn(ok)=>ok||v!=r.zero()) {mesh.flatten(out.ns.freeze())} else {[]},uvs:out.uv.freeze(),mats:c.materials});
}
pub fn sweep(path:mesh.Path,o:Options)->Result<mesh.Mesh,String> {
    let src=cage(path,o)?;
    return triangulate(src);
}

// Rows are in the same order as the path stations or flattened meridians.
// Loft columns include all authored corners, even with unlike ring sizes.
record Loft {profile:List<profile.UV>,y:f64,center:profile.UV,scale:f64,roll:f64,}
pub fn loftRow(points:List<profile.UV>,y:f64)->Loft {
    return Loft{profile:points,y:y,center:profile.uv(0f64,0f64),scale:1f64,roll:0f64};
}
pub fn loftDefaults()->Options {return Options{..defaults(),sides:0};}
fn validUV(p:profile.UV)->Bool {return math.abs(p.x)<=1e5f64&&math.abs(p.y)<=1e5f64;}
fn polygon(points:List<profile.UV>)->Bool {
    return length(points)>=3&&length(points)<=128&&foldl(points,true,fn(p)=>fn(ok)=>ok&&validUV(p))&&
        math.abs(sections.sectionArea(points,length(points)))>1e-8f64;
}
fn validLoft(rows:List<Loft>,winding:f64)->Bool {
    var y:f64= -1e6f64;
    var valid:Bool=true;
    for row in rows {
        valid=valid&&polygon(row.profile)&&row.y-y>1e-8f64&&math.abs(row.y)<=1e5f64&&validUV(row.center)&&
            row.scale>1e-8f64&&row.scale<=1e5f64&&math.abs(row.roll)<=1e5f64&&sections.checkContours([row.profile])==0&&
            sections.sectionArea(row.profile,length(row.profile))*winding>0f64;
        y=row.y;
    }
    return valid;
}
fn loftRing(row:Loft,cols:List<f64>,pose:r.Transform)->List<r.Point> {
    let raw=sections.loftRing(row.profile,cols,row.y,[row.center.x,row.center.y],row.scale,row.roll);
    return raw.map(fn(p)=>rounded(r.place(pose,r.point(p.at_or(0,0f64),p.at_or(1,0f64),p.at_or(2,0f64)))));
}
pub fn loftCage(rows:List<Loft>,pose:Option<r.Transform>,o:Options)->Result<Cage,String> {
    let caps=o.caps.fold(fn(v)=>v,fn(u)=>true);
    if length(rows)<2||length(rows)>256||(o.sides!=0&&o.sides<3)||o.sides>128||(!caps&&o.capMaterial!=None) {return Err("Invalid loft settings");}
    let first=rows.at_or(0,loftRow([],0f64)).profile;
    let winding=sections.sectionArea(first,length(first));
    if !validLoft(rows,winding) {return Err("Loft profiles need simple matching winding and increasing elevations");}
    let cols=sections.columns([o.sides].concat(rows.map(fn(row)=>length(row.profile))));
    if length(cols)>128 {return Err("Profile correspondence exceeds 128 columns");}
    let t=pose.fold(fn(v)=>v,fn(u)=>r.Transform{axes:r.identity(),offset:r.zero()});
    let det=r.dot(t.axes.x,r.cross(t.axes.y,t.axes.z));
    if det==0f64||!is_finite(det) {return Err("Invalid loft pose");}
    return straight(rows.map(fn(row)=>loftRing(row,cols,t)),cols,o,caps,false,true,winding,det<0f64);
}
pub fn loft(rows:List<Loft>,pose:Option<r.Transform>,o:Options)->Result<mesh.Mesh,String> {
    let c=loftCage(rows,pose,o)?;
    return triangulate(c);
}
fn trimLoop(loop:List<profile.UV>)->List<profile.UV> {
    let a=loop.at_or(0,profile.uv(0f64,0f64));
    if length(loop)<2 {return loop;}
    let b=loop.at_or(length(loop)-1,a);
    return if a==b {loop.take(length(loop)-1)} else {loop};
}
fn validLoop(path:List<profile.UV>)->Bool {
    return polygon(path)&&foldl(path,true,fn(p)=>fn(ok)=>ok&&(p.x==0f64||p.x>1e-8f64));
}
fn revolved(origin:r.Point,p:profile.UV,cols:List<f64>)->List<r.Point> {
    let angles=if p.x==0f64 {[0f64]} else {cols};
    return angles.map(fn(u)=>rounded(profile.revolvePoint(origin,p.x,p.y,sections.arc(u))));
}
fn turn(c:Cage,loop:List<profile.UV>,chain:sections.Meridian,origin:r.Point,cols:List<f64>,o:Options)->Cage {
    let offset=length(c.rows);
    let rows=loop.map_indexed(fn(i)=>fn(p)=>sections.Station{pole:p.x==0f64,crease:setting(o,i+offset).crease});
    let layout=sections.sectionLayout(rows,true,false,chain.reverse,false,chain.lo,chain.hi);
    let rings=loop.map(fn(p)=>revolved(origin,p,cols));
    return Cage{..c,rows:c.rows.concat(rows),rings:c.rings.concat(rings),
        faces:c.faces.concat(faces(layout,cols,c.creases,false,offset))};
}
pub fn revolveCage(outline:List<List<profile.UV>>,origin:r.Point,o:Options)->Result<Cage,String> {
    if o.sides<3||o.sides>128||o.caps==Some(true)||o.capMaterial!=None||!station([origin.x,origin.y,origin.z]) {
        return Err("Invalid revolve origin or settings");
    }
    let loops=outline.map(fn(loop)=>trimLoop(loop));
    let count:u32=foldl(loops,0,fn(loop)=>fn(n)=>n+length(loop));
    if length(loops)==0||length(loops)>16||count>256||!foldl(loops,true,fn(loop)=>fn(ok)=>ok&&validLoop(loop))||sections.checkContours(loops)!=0 {
        return Err("Expected simple, disjoint meridian contours with nonnegative radii");
    }
    let cols=sections.columns([o.sides]);
    let chains=sections.meridians(loops);
    var c:Cage=Cage{rows:[],rings:[],creases:flags(o,o.sides),sides:o.sides,materials:[],faces:[]};
    for i in profile.indices(length(loops)) {
        let chain=chains.at_or(i,sections.Meridian{sign:0f64,depth:0,reverse:false,lo:0f64,hi:1f64});
        c=turn(c,loops.at_or(i,[]),chain,origin,cols,o);
    }
    return finish(c,o);
}
pub fn revolve(outline:List<List<profile.UV>>,origin:r.Point,o:Options)->Result<mesh.Mesh,String> {
    let c=revolveCage(outline,origin,o)?;
    return triangulate(c);
}
