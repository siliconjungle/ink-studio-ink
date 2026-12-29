module Studio.GeometryRetained;
import "rig.ink" as v;
import "geometry_math.ink" as m;
import "portcurve_retained.ink" as k;
import "portcurve_sampling.ink" as samples;
import "splats_provenance.ink" as names;
import "scene_revisions.ink" as enc;

// p06a-retained-splines.js. Handles are offsets from an authored point.
// IDs are global within each of the four namespaces in a document.
record Point {id:String,position:v.Point,inHandle:v.Point,outHandle:v.Point,radius:f64,tilt:f64,}
record Segment {id:String,from:String,to:String,}
record Spline {id:String,closed:Bool,up:v.Point,points:List<Point>,segments:List<Segment>,}
record Attachment {id:String,spline:String,segment:String,t:f64,}
record Document {format:String,version:u32,id:String,splines:List<Spline>,attachments:List<Attachment>,}
pub fn point(id:String,p:v.Point)->Point {
    return Point{id:id,position:p,inHandle:v.zero(),outHandle:v.zero(),radius:0.08f64,tilt:0f64};
}
pub fn segment(id:String,from:String,to:String)->Segment {return Segment{id:id,from:from,to:to};}
pub fn spline(id:String,points:List<Point>,segments:List<Segment>)->Spline {
    return Spline{id:id,closed:false,up:v.point(0f64,1f64,0f64),points:points,segments:segments};
}
pub fn document(id:String,splines:List<Spline>,attachments:List<Attachment>)->Document {
    return Document{format:"ink-studio/retained-splines",version:1,id:id,splines:splines,attachments:attachments};
}
fn byte(s:String,i:u32)->u32 {return string_byte_at(s,i).fold(fn(n)=>n,fn(e)=>0);}
fn word(c:u32)->Bool {return c==95 || (c>=65 && c<=90) || (c>=97 && c<=122) || (c>=48 && c<=57);}
fn id(s:String)->Bool {
    let n=string_byte_len(s);
    if n==0 || n>128 || !word(byte(s,0)) {return false;}
    var ok:Bool=true;
    for i in samples.ids(n).drop(1) {
        let c=byte(s,i);
        ok=ok && (word(c) || c==45 || c==46 || c==47);
    }
    return ok;
}
fn vector(p:v.Point)->Bool {return m.abs(p.x)<=1e5f64 && m.abs(p.y)<=1e5f64 && m.abs(p.z)<=1e5f64;}
fn valid(p:Point)->Bool {
    return id(p.id) && vector(p.position) && vector(p.inHandle) && vector(p.outHandle) &&
        vector(v.add(p.position,p.inHandle)) && vector(v.add(p.position,p.outHandle)) &&
        p.radius>=1e-6f64 && p.radius<=100f64 && m.abs(p.tilt)<=201.06192982974676f64;
}
fn distinct(keys:List<String>)->Bool {return length(names.dictionary(keys).first)==length(keys);}
fn edge(s:Spline,i:u32,seg:Segment)->String {
    let empty=point("",v.zero());
    let a=s.points.at_or(i,empty);
    let b=s.points.at_or(rem_or(i+1,length(s.points),0),empty);
    if !id(seg.id) || seg.from!=a.id || seg.to!=b.id {return "Segments need distinct IDs and consecutive control points";}
    if m.dist(a.position,b.position)<=1e-8f64 && m.len(a.outHandle)<=1e-8f64 && m.len(b.inHandle)<=1e-8f64 {
        return string_concat("Collapsed segment ",seg.id);
    }
    return "";
}
fn check(s:Spline)->String {
    let n=length(s.points);
    if !id(s.id) {return "Invalid spline ID";}
    if !vector(s.up) || m.len(s.up)<=1e-8f64 || n<2 || (s.closed && n<3) || n>513 ||
        length(s.segments)!=(if s.closed {n} else {n-1}) {
        return "Spline needs ordered points, connecting segments and a nonzero up vector";
    }
    var error:String="";
    for p in s.points {
        if error=="" && !valid(p) {error=string_concat("Invalid control point ",p.id);}
    }
    var i:u32=0;
    for span in s.segments {
        if error=="" {error=edge(s,i,span);}
        i=i+1;
    }
    return error;
}
// The dictionary gives each first occurrence a one-based slot. Resolving
// all references together keeps the 4096-attachment case linear in count.
fn attached(rows:List<Attachment>,keys:List<String>,owners:List<String>)->Bool {
    let ids=names.dictionary(keys.concat(rows.map(fn(row)=>row.segment))).ids.drop(length(keys));
    var i:u32=0;
    var ok:Bool=true;
    for row in rows {
        let slot=ids.at_or(i,0);
        ok=ok && id(row.id) && slot>0 && slot<=length(keys) && owners.at_or(slot-1,"")==row.spline &&
            row.t>=0f64 && row.t<=1f64;
        i=i+1;
    }
    return ok && distinct(rows.map(fn(row)=>row.id));
}
pub fn create(doc:Document)->Result<Document,String> {
    let n=length(doc.splines);
    if doc.format!="ink-studio/retained-splines" || doc.version!=1 || !id(doc.id) || n==0 || n>64 {
        return Err("Expected a version 1 document with 1–64 splines");
    }
    if length(doc.attachments)>4096 {return Err("Document exceeds the attachment budget");}
    if !distinct(doc.splines.map(fn(s)=>s.id)) {return Err("Spline IDs must be distinct");}
    var error:String="";
    var keys:List<String>=[];
    var owners:List<String>=[];
    var controls:List<String>=[];
    for s in doc.splines {
        if error=="" {error=check(s);}
        if error=="" {
            keys=keys.concat(s.segments.map(fn(seg)=>seg.id));
            owners=owners.concat(s.segments.map(fn(seg)=>s.id));
            controls=controls.concat(s.points.map(fn(p)=>p.id));
            if length(keys)>512 {error="Document exceeds the 512 segment budget";}
        }
    }
    if error!="" {return Err(error);}
    if !distinct(controls) {return Err("Duplicate control point");}
    if !distinct(keys) {return Err("Segments need distinct IDs and consecutive control points");}
    if !attached(doc.attachments,keys,owners) {return Err("Invalid or duplicate route attachment");}
    return Ok(doc);
}
fn control(p:Point)->k.Control {
    return k.Control{position:k.xyz(p.position),inHandle:k.xyz(p.inHandle),outHandle:k.xyz(p.outHandle),radius:p.radius,tilt:p.tilt};
}
fn fromControl(key:String,p:k.Control)->Point {
    return Point{id:key,position:k.vec(p.position),inHandle:k.vec(p.inHandle),outHandle:k.vec(p.outHandle),radius:p.radius,tilt:p.tilt};
}

// Valid IDs are ASCII. Emit the normalized field order of the original
// document, including defaults, before applying its two revision seeds.
fn encodePoint(p:Point)->String {
    return enc.cat(["{\"id\":",enc.str(p.id),",\"position\":",enc.vec(p.position),",\"inHandle\":",enc.vec(p.inHandle),
        ",\"outHandle\":",enc.vec(p.outHandle),",\"radius\":",enc.num(p.radius),",\"tilt\":",enc.num(p.tilt),"}"]);
}
fn encodeSegment(s:Segment)->String {
    return enc.cat(["{\"id\":",enc.str(s.id),",\"from\":",enc.str(s.from),",\"to\":",enc.str(s.to),"}"]);
}
fn encodeAttachment(row:Attachment)->String {
    return enc.cat(["{\"id\":",enc.str(row.id),",\"spline\":",enc.str(row.spline),",\"segment\":",enc.str(row.segment),",\"t\":",enc.num(row.t),"}"]);
}
fn bytes(s:String)->List<u32> {return samples.ids(string_byte_len(s)).map(fn(i)=>byte(s,i));}
fn append(prior:List<u32>,s:String)->List<u32> {return k.revisionChunk(prior,bytes(s));}
fn comma(first:Bool)->String {return if first {""} else {","};}
// Stream each record separately. A large attachment list should never
// need a second copy of its entire JSON text or a full UTF-16 buffer.
fn fingerprint(doc:Document)->String {
    let head=enc.cat(["{\"format\":",enc.str(doc.format),",\"version\":1,\"id\":",enc.str(doc.id),",\"splines\":["]);
    var h:List<u32>=k.revision(bytes(head));
    var first:Bool=true;
    for s in doc.splines {
        h=append(h,enc.cat([comma(first),"{\"id\":",enc.str(s.id),",\"closed\":",enc.bool(s.closed),",\"up\":",enc.vec(s.up),",\"points\":["]));
        var start:Bool=true;
        for p in s.points {h=append(h,string_concat(comma(start),encodePoint(p)));start=false;}
        h=append(h,"],\"segments\":[");
        start=true;
        for seg in s.segments {h=append(h,string_concat(comma(start),encodeSegment(seg)));start=false;}
        h=append(h,"]}");
        first=false;
    }
    h=append(h,"],\"attachments\":[");
    first=true;
    for row in doc.attachments {h=append(h,string_concat(comma(first),encodeAttachment(row)));first=false;}
    let values=append(h,"]}");
    return enc.cat([enc.base36(values.at_or(0,0)),"-",enc.base36(values.at_or(1,0)),"-",enc.base36(values.at_or(2,0))]);
}
pub fn revision(source:Document)->Result<String,String> {
    let doc=create(source)?;
    return Ok(fingerprint(doc));
}
