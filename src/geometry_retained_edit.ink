module Studio.GeometryRetainedEdit;
import "geometry_retained.ink" as d;
import "geometry_math.ink" as m;
import "portcurve_retained.ink" as k;
import "portcurve_sampling.ink" as steps;
import "rig.ink" as v;

// p06a-retained-splines.js. These pure operations build a candidate
// topology. The planner validates the entire document after each step.
record Branch {newSpline:String,newStart:String,}
record Split {segment:String,t:f64,point:String,rightSegment:String,branch:Option<Branch>,}
record Cut {point:String,newSpline:Option<String>,newStart:String,}
record Join {first:String,second:String,firstEnd:Option<u32>,secondEnd:Option<u32>,tolerance:f64,bridge:Option<String>,}
record SetPoint {
    point:String,position:Option<v.Point>,inHandle:Option<v.Point>,outHandle:Option<v.Point>,radius:Option<f64>,tilt:Option<f64>,
}
enum Edit {Split(Split),Cut(Cut),Join(Join),SetPoint(SetPoint),}
pub fn join(first:String,second:String)->Join {
    return Join{first:first,second:second,firstEnd:None,secondEnd:None,tolerance:1e-8f64,bridge:None};
}
pub fn patch(point:String)->SetPoint {
    return SetPoint{point:point,position:None,inHandle:None,outHandle:None,radius:None,tilt:None};
}
record Mapping {from:String,to:String,start:f64,end:f64,reverse:Bool,}
record Weight {id:String,weight:f64,}
record Control {id:String,from:List<Weight>,}
record Weld {retainedPoint:String,removedPoint:String,positionDelta:f64,radiusDelta:f64,tiltDelta:f64,}
record Report {
    op:Edit,mappings:List<Mapping>,controls:List<Control>,fields:List<String>,
    reverseFirst:Bool,reverseSecond:Bool,gap:f64,weld:Option<Weld>,
}
record Draft {splines:List<d.Spline>,report:Report,}
fn report(op:Edit)->Report {
    return Report{op:op,mappings:[],controls:[],fields:[],reverseFirst:false,reverseSecond:false,gap:0f64,weld:None};
}
fn keyIndex(keys:List<String>,key:String)->u32 {
    return repeat_until(length(keys),0,fn(i)=>keys.at_or(i,"")==key,fn(i)=>fn(n)=>n+1);
}
record Selection {spline:d.Spline,index:u32,}
fn find(splines:List<d.Spline>,key:String,segment:Bool)->Result<Selection,String> {
    let message=if segment {"Unknown segment "} else {"Unknown control point "};
    var result:Result<Selection,String>=Err(string_concat(message,key));
    for s in splines {
        let keys=if segment {s.segments.map(fn(row)=>row.id)} else {s.points.map(fn(p)=>p.id)};
        let i=keyIndex(keys,key);
        if i<length(keys) {result=Ok(Selection{spline:s,index:i});}
    }
    return result;
}
fn point(s:d.Spline,i:u32)->d.Point {return s.points.at_or(i,d.point("",v.zero()));}
fn replace(rows:List<d.Spline>,id:String,after:List<d.Spline>)->List<d.Spline> {
    let i=keyIndex(rows.map(fn(s)=>s.id),id);
    return rows.take(i).concat(after).concat(rows.drop(i+1));
}
fn cut(rows:List<d.Spline>,op:Cut)->Result<Draft,String> {
    if !d.id(op.point) || !d.id(op.newStart) {return Err("Invalid cut request");}
    let found=find(rows,op.point,false)?;
    let s=found.spline;
    let i=found.index;
    let duplicate=d.Point{..point(s,i),id:op.newStart};
    let control=Control{id:op.newStart,from:[Weight{id:op.point,weight:1f64}]};
    let info=Report{..report(Edit.Cut(op)),controls:[control]};
    if s.closed {
        if op.newSpline!=None {return Err("Cutting a loop keeps the original spline ID");}
        let points=s.points.drop(i).concat(s.points.take(i)).concat([duplicate]);
        let chain=s.segments.drop(i).concat(s.segments.take(i));
        let edges=chain.map_indexed(fn(j)=>fn(edge)=>if j+1==length(chain) {d.Segment{..edge,to:op.newStart}} else {edge});
        let open=d.Spline{..s,closed:false,points:points,segments:edges};
        return Ok(Draft{splines:replace(rows,s.id,[open]),report:info});
    }
    let name=op.newSpline.fold(fn(key)=>key,fn(e)=>"");
    if i==0 || i+1==length(s.points) || !d.id(name) {return Err("Cutting an open spline needs an interior point and a new spline ID");}
    let first=d.Spline{..s,points:s.points.take(i+1),segments:s.segments.take(i)};
    let tail=s.segments.drop(i).map_indexed(fn(j)=>fn(edge)=>if j==0 {d.Segment{..edge,from:op.newStart}} else {edge});
    let last=d.Spline{..s,id:name,points:[duplicate].concat(s.points.drop(i+1)),segments:tail};
    return Ok(Draft{splines:replace(rows,s.id,[first,last]),report:info});
}
fn branch(rows:List<d.Spline>,op:Split,right:Branch)->Result<List<d.Spline>,String> {
    let next=cut(rows,Cut{point:op.point,newStart:right.newStart,newSpline:Some(right.newSpline)})?;
    return Ok(next.splines);
}
fn divide(rows:List<d.Spline>,op:Split)->Result<Draft,String> {
    if !(op.t>=1e-6f64 && op.t<=0.999999f64) || !d.id(op.point) || !d.id(op.rightSegment) ||
        !op.branch.fold(fn(b)=>d.id(b.newSpline) && d.id(b.newStart),fn(e)=>true) {return Err("Invalid split request");}
    let found=find(rows,op.segment,true)?;
    let s=found.spline;
    if s.closed && op.branch!=None {return Err("Open a closed spline at a knot before separating it");}
    let i=found.index;
    let j=rem_or(i+1,length(s.points),0);
    let a=point(s,i);
    let b=point(s,j);
    let parts=k.split(d.control(a),d.control(b),op.t);
    let middle=d.fromControl(op.point,parts.middle);
    let adjusted=s.points.map_indexed(fn(index)=>fn(p)=>if index==i {d.Point{..p,outHandle:k.vec(parts.left)}} else {
        if index==j {d.Point{..p,inHandle:k.vec(parts.right)}} else {p}});
    let points=adjusted.take(i+1).concat([middle]).concat(adjusted.drop(i+1));
    let edges=[d.segment(op.segment,a.id,op.point),d.segment(op.rightSegment,op.point,b.id)];
    let path=d.Spline{..s,points:points,segments:s.segments.take(i).concat(edges).concat(s.segments.drop(i+1))};
    let divided=replace(rows,s.id,[path]);
    let next=op.branch.fold(fn(spec)=>branch(divided,op,spec),fn(e)=>Ok(divided))?;
    let from=[Weight{id:a.id,weight:1f64-op.t},Weight{id:b.id,weight:op.t}];
    let controls=[Control{id:op.point,from:from}].concat(op.branch.fold(fn(spec)=>[Control{id:spec.newStart,from:from}],fn(e)=>[]));
    let mappings=[Mapping{from:op.segment,to:op.segment,start:0f64,end:op.t,reverse:false},
        Mapping{from:op.segment,to:op.rightSegment,start:op.t,end:1f64,reverse:false}];
    return Ok(Draft{splines:next,report:Report{..report(Edit.Split(op)),controls:controls,mappings:mappings}});
}
fn fields(op:SetPoint)->List<String> {
    var names:List<String>=[];
    if op.inHandle!=None {names=names.concat(["inHandle"]);}
    if op.outHandle!=None {names=names.concat(["outHandle"]);}
    if op.position!=None {names=names.concat(["position"]);}
    if op.radius!=None {names=names.concat(["radius"]);}
    if op.tilt!=None {names=names.concat(["tilt"]);}
    return names;
}
fn setPoint(rows:List<d.Spline>,op:SetPoint)->Result<Draft,String> {
    let names=fields(op);
    if length(names)==0 {return Err("Set-point requires position, handles, radius or tilt");}
    let found=find(rows,op.point,false)?;
    let s=found.spline;
    let p=point(s,found.index);
    let changed=d.Point{id:p.id,position:op.position.fold(fn(x)=>x,fn(e)=>p.position),
        inHandle:op.inHandle.fold(fn(x)=>x,fn(e)=>p.inHandle),outHandle:op.outHandle.fold(fn(x)=>x,fn(e)=>p.outHandle),
        radius:op.radius.fold(fn(x)=>x,fn(e)=>p.radius),tilt:op.tilt.fold(fn(x)=>x,fn(e)=>p.tilt)};
    let result=d.Spline{..s,points:s.points.map(fn(item)=>if item.id==p.id {changed} else {item})};
    return Ok(Draft{splines:replace(rows,s.id,[result]),report:Report{..report(Edit.SetPoint(op)),fields:names}});
}

// pa7-chain-joins checks starts before ends, replacing an accepted pair
// only for a strictly smaller gap. A tie must keep the first pair.
record Ends {first:u32,second:u32,gap:f64,}
fn endpoint(s:d.Spline,which:u32)->v.Point {return point(s,if which==0 {0} else {length(s.points)-1}).position;}
fn nearest(a:d.Spline,b:d.Spline,op:Join)->Result<Ends,String> {
    if !is_finite(op.tolerance) || op.tolerance<0f64 || op.firstEnd.fold(fn(i)=>i>1,fn(e)=>false) ||
        op.secondEnd.fold(fn(i)=>i>1,fn(e)=>false) {return Err("Invalid join tolerance or endpoint");}
    let left=op.firstEnd.fold(fn(i)=>[i],fn(e)=>[0,1]);
    let right=op.secondEnd.fold(fn(i)=>[i],fn(e)=>[0,1]);
    var found:Bool=false;
    var best:Ends=Ends{first:0,second:0,gap:op.tolerance};
    for i in left {
        for j in right {
            let gap=m.dist(endpoint(a,i),endpoint(b,j));
            if gap<=best.gap && (!found || gap<best.gap) {best=Ends{first:i,second:j,gap:gap};found=true;}
        }
    }
    if !found {return Err("Join endpoints are outside the requested tolerance");}
    return Ok(best);
}
fn reversePoint(p:d.Point)->d.Point {return d.Point{..p,inHandle:p.outHandle,outHandle:p.inHandle,tilt: -p.tilt};}
fn reverseSegment(s:d.Segment)->d.Segment {return d.segment(s.id,s.to,s.from);}
fn directed(s:d.Spline,reverse:Bool)->d.Spline {
    if !reverse {return s;}
    let points=steps.ids(length(s.points)).map(fn(i)=>reversePoint(point(s,length(s.points)-1-i)));
    let edges=steps.ids(length(s.segments)).map(fn(i)=>reverseSegment(s.segments.at_or(length(s.segments)-1-i,d.segment("","",""))));
    return d.Spline{..s,points:points,segments:edges};
}
fn reversed(s:d.Spline,reverse:Bool)->List<Mapping> {
    if !reverse {return [];}
    return s.segments.map(fn(edge)=>Mapping{from:edge.id,to:edge.id,start:0f64,end:1f64,reverse:true});
}
fn weld(a:d.Point,b:d.Point,gap:f64)->Weld {
    return Weld{retainedPoint:a.id,removedPoint:b.id,positionDelta:gap,radiusDelta:a.radius-b.radius,tiltDelta:a.tilt-b.tilt};
}
fn connect(rows:List<d.Spline>,op:Join)->Result<Draft,String> {
    if op.first==op.second || !op.bridge.fold(fn(key)=>d.id(key),fn(e)=>true) {return Err("Invalid join request");}
    let empty=d.spline("",[],[]);
    let a=rows.filter(fn(s)=>s.id==op.first).at_or(0,empty);
    let b=rows.filter(fn(s)=>s.id==op.second).at_or(0,empty);
    if a.id=="" || b.id=="" || a.closed || b.closed {return Err("Join needs two distinct open splines");}
    let ends=nearest(a,b,op)?;
    let reverseFirst=ends.first==0;
    let reverseSecond=ends.second==1;
    let left=directed(a,reverseFirst);
    let right=directed(b,reverseSecond);
    let end=point(left,length(left.points)-1);
    let start=point(right,0);
    let bridge=op.bridge.fold(fn(id)=>id,fn(e)=>"");
    let mappings=reversed(a,reverseFirst).concat(reversed(b,reverseSecond));
    let result=Report{..report(Edit.Join(op)),mappings:mappings,reverseFirst:reverseFirst,reverseSecond:reverseSecond,
        gap:ends.gap,weld:if bridge=="" {Some(weld(end,start,ends.gap))} else {None}};
    let points=if bridge!="" {left.points.concat(right.points)} else {
        left.points.take(length(left.points)-1).concat([d.Point{..end,outHandle:start.outHandle}]).concat(right.points.drop(1))};
    let extra=if bridge!="" {[d.segment(bridge,end.id,start.id)].concat(right.segments)} else {
        right.segments.map_indexed(fn(i)=>fn(seg)=>if i==0 {d.Segment{..seg,from:end.id}} else {seg})};
    let merged=d.Spline{..a,points:points,segments:left.segments.concat(extra)};
    let output=rows.filter(fn(s)=>s.id!=b.id).map(fn(s)=>if s.id==a.id {merged} else {s});
    return Ok(Draft{splines:output,report:result});
}
fn apply(rows:List<d.Spline>,op:Edit)->Result<Draft,String> {
    return match op {
        Edit.Split(s)=>divide(rows,s),
        Edit.Cut(c)=>cut(rows,c),
        Edit.Join(j)=>connect(rows,j),
        Edit.SetPoint(p)=>setPoint(rows,p),
    };
}
