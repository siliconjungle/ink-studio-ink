module Studio.GeometryRetainedPath;
import "geometry_retained.ink" as d;
import "geometry_adaptive.ink" as a;
import "geometry_path.ink" as p;
import "geometry_math.ink" as m;
import "geometry_quaternion.ink" as q;
import "portcurve_retained.ink" as k;
import "rig.ink" as v;

// Retain both coordinates. A segment parameter addresses an exact cubic.
// Distance queries invert the adaptive polyline's cumulative stations.
record Section {key:String,start:f64,length:f64,limited:Bool,net:k.Net,lengths:List<f64>,parameters:List<f64>,}
record Sampling {mode:String,segments:u32,limited:Bool,}
record Path {
    id:String,kind:String,source:d.Document,path:p.Path,closed:Bool,length:f64,
    starts:List<f64>,sections:List<Section>,breaks:List<f64>,sampling:Sampling,
}
record Anchor {spline:String,segment:String,t:f64,station:f64,p:v.Point,radius:f64,tilt:f64,}
record Attachment {id:String,anchor:Anchor,}
record Inspection {id:String,revision:String,splines:List<Path>,attachments:List<Attachment>,}
record Frame {axes:p.Frame,tilt:f64,}
fn blank()->Section {
    let zero=v.zero();
    let net=k.Net{a:zero,b:zero,c:zero,d:zero,r0:0f64,r1:0f64,t0:0f64,t1:0f64};
    return Section{key:"",start:0f64,length:0f64,limited:false,net:net,lengths:[],parameters:[]};
}
fn sample(net:k.Net,b:a.Budget)->Result<k.Samples,String> {
    let result=a.openSection(fn(t)=>k.vec(k.cubic(net,t)),b)?;
    let rows=result.knots;
    return Ok(k.Samples{points:rows.map(fn(row)=>k.xyz(row.point)),parameters:rows.map(fn(row)=>row.u),limited:result.limited});
}
fn sampleNets(nets:List<k.Net>)->Result<List<k.Samples>,String> {
    let max=m.unsigned(k.budget(f64_from_u32(length(nets))));
    let budget=a.Budget{..a.defaults(),minSegments:8,maxSegments:max,tolerance:0.0005f64};
    var rows:Buffer<k.Samples>=Buffer.empty();
    var error:String="";
    for net in nets {
        if error=="" {
            let row=sample(net,budget);
            error=row.fold(fn(ok)=>"",fn(reason)=>reason);
            if error=="" {rows=rows.push(row.fold(fn(ok)=>ok,fn(e)=>k.Samples{points:[],parameters:[],limited:false}));}
        }
    }
    if error!="" {return Err(error);}
    return Ok(rows.freeze());
}
fn section(rail:k.Rail,net:k.Net,key:String,s:k.Samples,i:u32)->Section {
    let lengths=rail.lengths.at_or(i,[]);
    return Section{key:key,start:rail.starts.at_or(i,0f64),length:lengths.at_or(length(lengths)-1,0f64),
        limited:s.limited,net:net,lengths:lengths,parameters:s.parameters};
}
fn build(doc:d.Document,s:d.Spline)->Result<Path,String> {
    let nets=k.nets(s.points.map(fn(row)=>d.control(row)),s.closed);
    let rows=sampleNets(nets)?;
    let rail=k.assemble(rows);
    let shape=p.path(rail.knots.map(fn(pt)=>k.vec(pt)),p.Options{closed:Some(s.closed),up:s.up})?;
    if length(shape.rail.points)!=length(rail.parameters) {return Err("Retained samples collapsed at a spline boundary");}
    let path=p.Path{..shape,parameters:rail.parameters};
    let sections=rows.map_indexed(fn(i)=>fn(row)=>section(rail,nets.at_or(i,blank().net),
        s.segments.at_or(i,d.segment("","","")).id,row,i));
    let src=d.Document{..doc,splines:[s],attachments:doc.attachments.filter(fn(row)=>row.spline==s.id)};
    return Ok(Path{id:s.id,kind:"retained-spline",source:src,path:path,closed:s.closed,length:path.rail.distance,
        starts:rail.starts,sections:sections,breaks:rail.breaks,
        sampling:Sampling{mode:"adaptive",segments:length(rail.knots)-1,limited:rail.limited}});
}
pub fn compile(source:d.Document,id:Option<String>)->Result<Path,String> {
    let doc=d.create(source)?;
    let candidates=id.fold(fn(key)=>doc.splines.filter(fn(s)=>s.id==key),fn(e)=>doc.splines);
    if length(candidates)!=1 {return Err("Choose an existing spline ID");}
    return build(doc,candidates.at_or(0,d.spline("",[],[])));
}
pub fn snapshot(rail:Path)->d.Document {return rail.source;}
fn total(rail:Path)->f64 {return rail.starts.at_or(length(rail.sections),0f64);}
fn sampleAddress(rail:Path,row:Section,t:f64)->Anchor {
    let point=k.anchor(row.net,row.parameters,row.lengths,row.start,total(rail),t);
    return Anchor{spline:rail.id,segment:row.key,t:t,station:point.station,p:k.vec(point.p),radius:point.radius,tilt:point.tilt};
}
pub fn anchor(rail:Path,key:String,t:f64)->Result<Anchor,String> {
    let row=rail.sections.filter(fn(s)=>s.key==key).at_or(0,blank());
    if row.key=="" || !(t>=0f64 && t<=1f64) {return Err("Unknown segment or invalid cubic parameter");}
    return Ok(sampleAddress(rail,row,t));
}
record Address {row:Section,t:f64,}
fn distance(rail:Path,d0:f64)->Address {
    let value=v.max(0f64,v.min(total(rail),d0));
    let row=rail.sections.at_or(k.bracket(rail.starts,value),blank());
    return Address{row:row,t:k.localTime(row.parameters,row.lengths,value,row.start,row.length)};
}
pub fn locate(rail:Path,station:f64)->Result<Anchor,String> {
    if !(station>=0f64 && station<=1f64) {return Err("A route station must be between zero and one");}
    let x=distance(rail,station*total(rail));
    return Ok(sampleAddress(rail,x.row,x.t));
}
fn evaluateUnit(rail:Path,u:f64)->v.Point {
    let address=k.address(u,f64_from_u32(length(rail.sections)));
    return k.vec(k.cubic(rail.sections.at_or(address.index,blank()).net,address.t));
}
pub fn evaluate(rail:Path,u:f64)->Result<v.Point,String> {
    if !is_finite(u) {return Err("Parameter must be finite");}
    return Ok(evaluateUnit(rail,u));
}
pub fn closest(rail:Path,x:v.Point)->Result<p.Closest,String> {return p.closest(p.index(rail.path),x);}
pub fn curvature(rail:Path,d0:f64,step:f64)->Result<p.Bend,String> {
    return p.parametricCurvature(rail.path,d0,step,fn(u)=>evaluateUnit(rail,u));
}
fn profile(rail:Path,d0:f64)->Result<Address,String> {
    if !is_finite(d0) {return Err("Distance must be finite");}
    return Ok(distance(rail,k.profile(d0,rail.length,total(rail),rail.closed)));
}
pub fn radiusAt(rail:Path,d0:f64)->Result<f64,String> {
    let sample0=profile(rail,d0)?;
    return Ok(k.radius(sample0.row.net,sample0.t));
}
pub fn frame(rail:Path,d0:f64)->Result<Frame,String> {
    let f=p.frame(rail.path,d0)?;
    let x=profile(rail,d0)?;
    let tilt=k.tilt(x.row.net,x.t);
    if tilt==0f64 {return Ok(Frame{axes:f,tilt:tilt});}
    let normal=k.vec(k.rotate(k.xyz(f.normal),k.xyz(f.binormal),tilt));
    let binormal=v.cross(f.tangent,normal);
    let matrix=m.cols(f.tangent,normal,binormal);
    if !q.proper(matrix) {return Err("Quaternion: matrix must be a proper orthonormal rotation");}
    let rotated=p.Frame{..f,normal:normal,binormal:binormal,matrix:matrix,rotation:q.fromMatrix(matrix)};
    return Ok(Frame{axes:rotated,tilt:tilt});
}
fn all(doc:d.Document)->Result<List<Path>,String> {
    var paths:List<Path>=[];
    var error:String="";
    for spline in doc.splines {
        if error=="" {
            let result=build(doc,spline);
            error=result.fold(fn(path)=>"",fn(e)=>e);
            paths=paths.concat(result.fold(fn(path)=>[path],fn(e)=>[]));
        }
    }
    if error!="" {return Err(error);}
    return Ok(paths);
}
fn select(paths:List<Path>,id:String)->Result<Path,String> {
    var chosen:Result<Path,String>=Err("Choose an existing spline ID");
    for path in paths {if path.id==id {chosen=Ok(path);}}
    return chosen;
}
fn resolve(paths:List<Path>,a0:d.Attachment)->Result<Attachment,String> {
    let rail=select(paths,a0.spline)?;
    let found=anchor(rail,a0.segment,a0.t)?;
    return Ok(Attachment{id:a0.id,anchor:found});
}
fn attached(paths:List<Path>,rows:List<d.Attachment>)->Result<List<Attachment>,String> {
    var out:Buffer<Attachment>=Buffer.empty();
    var error:String="";
    for row in rows {
        if error=="" {
            let result=resolve(paths,row);
            error=result.fold(fn(a0)=>"",fn(e)=>e);
            for value in result.fold(fn(a0)=>[a0],fn(e)=>[]) {out=out.push(value);}
        }
    }
    if error!="" {return Err(error);}
    return Ok(out.freeze());
}
pub fn inspect(source:d.Document)->Result<Inspection,String> {
    let doc=d.create(source)?;
    let paths=all(doc)?;
    let rows=attached(paths,doc.attachments)?;
    return Ok(Inspection{id:doc.id,revision:d.fingerprint(doc),splines:paths,attachments:rows});
}
