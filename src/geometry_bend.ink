module Studio.GeometryBend;
import "animation_keyframe.ink" as timeline;
import "geometry_math.ink" as m;
import "geometry_retained.ink" as d;
import "geometry_retained_path.ink" as rail;
import "portcurve_retained.ink" as k;
import "rig.ink" as v;

// pas-curve-bend.js. Each pose derives from the same rest document.
// Stretch applies to tangent handles but never to the frame's up vector.
record Key {time:f64,angle:f64,ease:String,handles:Option<List<f64>>,}
record Request {
    format:String,version:u32,revision:Option<String>,spline:String,
    origin:v.Point,axis:v.Point,toward:v.Point,length:f64,keys:List<Key>,
}
record Binding {
    rest:d.Document,revision:String,target:d.Spline,origin:v.Point,axes:k.Axes,length:f64,track:timeline.Track,duration:f64,
}
record Movement {id:String,segment:String,t:f64,before:v.Point,after:v.Point,distance:f64,}
record Report {
    revision:String,outputRevision:String,spline:String,time:f64,angle:f64,restLength:f64,posedLength:f64,attachments:List<Movement>,
}
record Sample {document:d.Document,report:Report,}
pub fn key(time:f64,angle:f64)->Key {return Key{time:time,angle:angle,ease:"smooth",handles:None};}
pub fn request(id:String,origin:v.Point,axis:v.Point,toward:v.Point,size:f64,keys:List<Key>)->Request {
    return Request{format:"ink-studio/curve-bend",version:1,revision:None,spline:id,origin:origin,axis:axis,toward:toward,length:size,keys:keys};
}
pub fn create(source:d.Document,input:Request)->Result<Binding,String> {
    let rest=d.create(source)?;
    let revision=d.fingerprint(rest);
    if input.format!="ink-studio/curve-bend" || input.version!=1 {return Err("Expected a version 1 curve bend");}
    if input.revision.fold(fn(id)=>id!=revision,fn(e)=>false) {return Err("Curve bend was authored against a different revision");}
    let selected=rest.splines.filter(fn(s)=>s.id==input.spline);
    if length(selected)!=1 || !d.vector(input.origin) || !d.vector(input.axis) || !d.vector(input.toward) ||
        m.len(input.axis)<1e-8f64 || m.len(input.toward)<1e-8f64 || !(input.length>=1e-4f64 && input.length<=1e5f64) ||
        length(input.keys)==0 || length(input.keys)>256 {
        return Err("Curve bend needs a spline, frame, reference length and 1 to 256 keys");
    }
    let axes=k.axes(k.xyz(input.axis),k.xyz(input.toward));
    if !axes.valid {return Err("Curve bend direction must differ from its longitudinal axis");}
    if !foldl(input.keys,true,fn(row)=>fn(ok)=>ok && m.abs(row.angle)<=6.283185307179586f64) {
        return Err("Curve bend keys need an angle within one turn");
    }
    let keys=input.keys.map(fn(row)=>timeline.Key{time:row.time,values:[[row.angle]],ease:row.ease,handles:row.handles});
    let track=timeline.create([timeline.Channel{name:"angle",mode:"number"}],keys)?;
    return Ok(Binding{rest:rest,revision:revision,target:selected.at_or(0,d.spline("",[],[])),origin:input.origin,
        axes:axes,length:input.length,track:track,duration:track.duration});
}
fn pose(b:Binding,angle:f64)->Result<d.Document,String> {
    if angle==0f64 {return Ok(b.rest);}
    let points=b.target.points.map(fn(p)=>d.control(p));
    let moved=k.bend(points,k.xyz(b.origin),b.axes.along,b.axes.normal,b.axes.binormal,k.xyz(b.target.up),angle,b.length);
    let blank=d.point("",v.zero());
    let output=moved.points.map_indexed(fn(i)=>fn(p)=>d.fromControl(b.target.points.at_or(i,blank).id,p));
    let spline=d.Spline{..b.target,up:k.vec(moved.up),points:output};
    let rows=b.rest.splines.map(fn(s)=>if s.id==spline.id {spline} else {s});
    return d.create(d.Document{..b.rest,splines:rows});
}
fn changes(before:List<rail.Attachment>,after:List<rail.Attachment>)->List<Movement> {
    let positions=after.map(fn(row)=>row.anchor.p);
    return before.map_indexed(fn(i)=>fn(row)=>Movement{id:row.id,segment:row.anchor.segment,t:row.anchor.t,before:row.anchor.p,
        after:positions.at_or(i,v.zero()),distance:m.dist(row.anchor.p,positions.at_or(i,v.zero()))});
}
pub fn sample(b:Binding,time:f64)->Result<Sample,String> {
    if !is_finite(time) || time<0f64 {return Err("Curve bend sample time must be nonnegative");}
    let columns=timeline.sample(b.track,time)?;
    let angle=columns.fold(fn(values)=>values.at_or(0,[]).at_or(0,0f64),fn(e)=>0f64);
    let doc=pose(b,angle)?;
    let rest=rail.build(b.rest,b.target)?;
    let target:Result<rail.Path,String>=if angle==0f64 {Ok(rest)} else {rail.compile(doc,Some(b.target.id))};
    let posed=target?;
    let attachments=rest.source.attachments;
    let before=rail.attached([rest],attachments)?;
    let after=rail.attached([posed],attachments)?;
    let revision=if angle==0f64 {b.revision} else {d.fingerprint(doc)};
    let report=Report{revision:b.revision,outputRevision:revision,spline:b.target.id,time:time,angle:angle,
        restLength:rest.length,posedLength:posed.length,attachments:changes(before,after)};
    return Ok(Sample{document:doc,report:report});
}
