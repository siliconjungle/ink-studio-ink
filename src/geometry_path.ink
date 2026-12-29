module Studio.GeometryPath;

import "rig.ink" as v;
import "geometry_curve.ink" as c;
import "geometry_math.ink" as m;
import "geometry_spatial.ink" as space;
import "geometry_quaternion.ink" as q;
import "portcurve_sampling.ink" as k;
import "js_math.ink" as math;

// p01-curve-families.js. Unlike curve.at, this API measures distance
// in world units and selects the outgoing edge at an interior knot.
record Options {closed:Option<Bool>,up:v.Point,}
record Snapshot {points:List<v.Point>,closed:Bool,up:v.Point,}
record Path {rail:c.Path,closed:Bool,up:v.Point,rotations:List<q.Q>,parameters:List<f64>,}
record Station {lo:u32,hi:u32,t:f64,d:f64,}
record Position {p:v.Point,tan:v.Point,}
record Frame {p:v.Point,tangent:v.Point,normal:v.Point,binormal:v.Point,rotation:q.Q,t:f64,matrix:v.Matrix,}
pub fn defaults()->Options {return Options{closed:None,up:v.point(0f64,1f64,0f64)};}
fn valid(p:v.Point)->Bool {
    return m.abs(p.x)<=1e9f64 && m.abs(p.y)<=1e9f64 && m.abs(p.z)<=1e9f64;
}
fn compact(input:List<v.Point>)->List<v.Point> {
    var out:Buffer<v.Point>=Buffer.empty();
    var previous:v.Point=v.zero();
    for p in input {
        if out.len()==0 || m.dist(p,previous)>1e-12f64 {
            out=out.push(p);
            previous=p;
        }
    }
    return out.freeze();
}
fn oriented(f:c.Frame)->v.Matrix {return m.cols(f.tangent,f.normal,f.binormal);}
fn prepare(points:List<v.Point>,closed:Bool,up:v.Point)->Result<Path,String> {
    if length(points)>4097 {return Err("Curve: closed path exceeds 4096 segments");}
    if length(points)<2 {return Err("Curve: curve sampling collapsed; increase segments or change parameters");}
    if !valid(up) || m.len(up)<=1e-9f64 {return Err("Curve: invalid frame up vector");}
    let rail=c.path(points);
    if !is_finite(rail.distance) || rail.distance<=1e-12f64 {return Err("Curve: path must have positive finite length");}
    let axes=c.transport(points,up,closed).map(fn(f)=>oriented(f));
    let ok=foldl(axes,true,fn(a)=>fn(value)=>value && q.proper(a));
    let rotations=if ok {axes.map(fn(a)=>q.fromMatrix(a))} else {[]};
    return Ok(Path{rail:rail,up:up,closed:closed,rotations:rotations,parameters:[]});
}
pub fn path(input:List<v.Point>,o:Options)->Result<Path,String> {
    if length(input)<2 || length(input)>4097 || !foldl(input,true,fn(p)=>fn(ok)=>ok && valid(p)) {
        return Err("Curve: path needs 2–4097 finite XYZ points");
    }
    let pts=compact(input);
    let n=length(pts);
    let first=pts.at_or(0,v.zero());
    let joined=m.dist(first,pts.at_or(n-1,first))<1e-8f64;
    let closed=o.closed.fold(fn(value)=>value,fn(e)=>n>3 && joined);
    if !closed {return prepare(pts,false,o.up);}
    let count=if joined {n-1} else {n};
    if count<3 {return Err("Curve: closed paths need three distinct samples");}
    return prepare(pts.take(count).concat([first]),true,o.up);
}
pub fn snapshot(p:Path)->Snapshot {
    return Snapshot{points:p.rail.points,closed:p.closed,up:p.up};
}
fn locate(stations:List<f64>,d:f64)->Station {
    var lo:u32=0;
    var hi:u32=length(stations)-1;
    while hi-lo>1 limit 32 {
        let mid=quot_or(lo+hi,2,0);
        if stations.at_or(mid,0f64)<=d {lo=mid;} else {hi=mid;}
    }
    let start=stations.at_or(lo,0f64);
    return Station{lo:lo,hi:hi,t:(d-start)/(stations.at_or(hi,0f64)-start),d:d};
}
fn station(p:Path,d:f64)->Station {
    return locate(p.rail.stations,k.arcPosition(d,p.rail.distance,p.closed));
}
fn point(p:Path,i:u32)->v.Point {return p.rail.points.at_or(i,v.zero());}
fn position(p:Path,s:Station)->Position {
    let a=point(p,s.lo);
    let b=point(p,s.hi);
    return Position{p:m.lerp(a,b,s.t),tan:m.unit(v.sub(b,a))};
}
pub fn at(p:Path,d:f64)->Result<Position,String> {
    if !is_finite(d) {return Err("Curve: distance must be finite");}
    return Ok(position(p,station(p,d)));
}
pub fn sample(p:Path,u:f64)->Result<v.Point,String> {
    if !is_finite(u) {return Err("Curve: sample coordinate must be finite");}
    return Ok(position(p,station(p,v.sat(u)*p.rail.distance)).p);
}
fn pose(p:Path,s:Station)->Frame {
    let rotation=q.slerp(p.rotations.at_or(s.lo,q.id()),p.rotations.at_or(s.hi,q.id()),s.t);
    let matrix=q.toMatrix(rotation);
    let axes=v.transpose(matrix);
    return Frame{p:position(p,s).p,tangent:axes.x,normal:axes.y,binormal:axes.z,
        rotation:rotation,t:s.d/p.rail.distance,matrix:matrix};
}
pub fn frame(p:Path,d:f64)->Result<Frame,String> {
    if !is_finite(d) {return Err("Curve: distance must be finite");}
    if length(p.rotations)==0 {return Err("Quaternion: matrix must be a proper orthonormal rotation");}
    return Ok(pose(p,station(p,d)));
}

// p03-curve-analysis.js. The branch split and near-first traversal matter
// at shared endpoints, where both the distance and arc length can tie.
record Node {bounds:space.Box,ids:List<u32>,left:u32,right:u32,}
record Index {path:Path,nodes:List<Node>,}
fn blank()->Node {return Node{bounds:space.box(v.zero(),v.zero()),ids:[],left:0,right:0};}
fn edge(p:Path,i:u32)->space.Row {
    let a=point(p,i);
    let b=point(p,i+1);
    return space.Row{bounds:space.box(space.lo(a,b),space.hi(a,b)),rank:f64_from_u32(i)};
}
pub fn index(p:Path)->Index {
    var todo:Buffer<List<u32>>=Buffer.empty();
    todo=todo.push(k.ids(length(p.rail.points)-1));
    var nodes:Buffer<Node>=Buffer.empty();
    while nodes.len()<todo.len() limit 1023 {
        let ids=todo.at_or(nodes.len(),[]);
        let rows=ids.map(fn(i)=>edge(p,i));
        if length(ids)<=8 {
            let box=space.enclose(rows.map(fn(row)=>row.bounds));
            nodes=nodes.push(Node{..blank(),bounds:box,ids:ids});
        } else {
            let split=space.branch(rows,true);
            nodes=nodes.push(Node{..blank(),bounds:split.bounds,left:todo.len(),right:todo.len()+1});
            todo=todo.push(split.left.map(fn(i)=>ids.at_or(i,0))).push(split.right.map(fn(i)=>ids.at_or(i,0)));
        }
    }
    return Index{path:p,nodes:nodes.freeze()};
}
record Closest {p:v.Point,along:f64,t:f64,tan:v.Point,segment:u32,fraction:f64,distance:f64,parameter:Option<f64>,}
record Best {sample:k.Projection,segment:u32,}
fn projection(p:Path,i:u32,x:v.Point)->k.Projection {
    let a=point(p,i);
    let delta=v.sub(point(p,i+1),a);
    return k.project(k.asList(x),k.asList(a),k.asList(delta),m.len(delta),p.rail.stations.at_or(i,0f64));
}
fn bound(node:Node,x:v.Point)->f64 {
    return k.boxDistance(k.asList(x),k.asList(node.bounds.min),k.asList(node.bounds.max));
}
fn visit(tree:Index,x:v.Point)->Best {
    var todo:List<u32>=[0];
    var best:Best=Best{segment:0,sample:k.Projection{fraction:0f64,p:[],square:math.infinity(),along:0f64,tan:[]}};
    while length(todo)>0 limit 1023 {
        let node=tree.nodes.at_or(todo.at_or(0,0),blank());
        todo=todo.drop(1);
        if bound(node,x)<=best.sample.square {
            if node.left>0 {
                let first=bound(tree.nodes.at_or(node.left,blank()),x)<=bound(tree.nodes.at_or(node.right,blank()),x);
                let pair=if first {[node.left,node.right]} else {[node.right,node.left]};
                todo=pair.concat(todo);
            } else {
                for i in node.ids {
                    let a=projection(tree.path,i,x);
                    if a.square<best.sample.square || (a.square==best.sample.square && a.along<best.sample.along) {
                        best=Best{sample:a,segment:i};
                    }
                }
            }
        }
    }
    return best;
}
fn parameter(p:Path,i:u32,t:f64)->f64 {return k.blend(p.parameters.at_or(i,0f64),p.parameters.at_or(i+1,0f64),t);}
pub fn closest(tree:Index,x:v.Point)->Result<Closest,String> {
    if !valid(x) {return Err("Curve analysis: closest query needs a finite XYZ point");}
    let best=visit(tree,x);
    let a=best.sample;
    let u:Option<f64>=if length(tree.path.parameters)==0 {None} else {Some(parameter(tree.path,best.segment,a.fraction))};
    return Ok(Closest{p:k.vec(a.p),along:a.along,t:a.along/tree.path.rail.distance,tan:k.vec(a.tan),
        segment:best.segment,fraction:a.fraction,distance:sqrt(a.square),parameter:u});
}

record Bend {
    p:v.Point,tan:v.Point,normal:Option<v.Point>,value:Option<f64>,radius:Option<f64>,
    defined:Bool,method:String,along:f64,parameter:Option<f64>,
}
record Measure {defined:Bool,value:f64,normal:v.Point,}
fn measure(ok:Bool,value:f64,n:v.Point)->Measure {
    let valid=ok && is_finite(value);
    return Measure{defined:valid,value:value,normal:if valid && value>1e-10f64 {n} else {v.zero()}};
}
fn pack(pos:Position,s:Station,b:Measure,method:String,u:Option<f64>)->Bend {
    let radius=if b.value>0f64 {1f64/b.value} else {math.infinity()};
    return Bend{p:pos.p,tan:pos.tan,normal:if m.len(b.normal)>0f64 {Some(b.normal)} else {None},
        value:if b.defined {Some(b.value)} else {None},radius:if b.defined {Some(radius)} else {None},
        defined:b.defined,method:method,along:s.d,parameter:u};
}
fn vertex(p:Path,index:u32)->Measure {
    let n=if p.closed {length(p.rail.points)-1} else {length(p.rail.points)};
    if n<3 {return measure(true,0f64,v.zero());}
    let i=if p.closed {rem_or(index,n,0)} else {if index==0 {1} else {if index==n-1 {n-2} else {index}}};
    let a=point(p,rem_or(i+n-1,n,0));
    let b=point(p,i);
    let c0=point(p,rem_or(i+1,n,0));
    let bend=k.circumcircle(k.asList(a),k.asList(b),k.asList(c0));
    return measure(bend.defined,bend.value,k.vec(bend.normal));
}
fn stepOK(step:f64)->Bool {return step>=1e-6f64 && step<=0.02f64;}
pub fn curvature(p:Path,d:f64,step:f64)->Result<Bend,String> {
    if !stepOK(step) {return Err("Curve analysis: invalid derivative step");}
    if !is_finite(d) {return Err("Curve analysis: distance must be finite");}
    let s=station(p,d);
    let a=vertex(p,s.lo);
    let b=vertex(p,s.hi);
    let n=k.unit(m.lerp(a.normal,b.normal,s.t));
    let bend=measure(a.defined && b.defined,k.blend(a.value,b.value,s.t),n);
    return Ok(pack(position(p,station(p,s.d)),s,bend,"circumcircle",None));
}

// Parametric paths keep their evaluator in the caller. Use one-sided
// stencils near open endpoints, and wrap all five probes on loops.
record Stencil {offsets:List<f64>,first:List<f64>,second:List<f64>,}
fn stencil(t:f64,h:f64,closed:Bool)->Stencil {
    let edge=[35f64,-104f64,114f64,-56f64,11f64];
    if !closed && t<2f64*h {
        return Stencil{offsets:[0f64,1f64,2f64,3f64,4f64],first:[-25f64,48f64,-36f64,16f64,-3f64],second:edge};
    }
    if !closed && t>1f64-2f64*h {
        return Stencil{offsets:[0f64,-1f64,-2f64,-3f64,-4f64],first:[25f64,-48f64,36f64,-16f64,3f64],second:edge};
    }
    return Stencil{offsets:[-2f64,-1f64,0f64,1f64,2f64],first:[1f64,-8f64,0f64,8f64,-1f64],second:[-1f64,16f64,-30f64,16f64,-1f64]};
}
pub fn parametricCurvature(p:Path,d:f64,h:f64,evaluate:fn(f64)->v.Point)->Result<Bend,String> {
    if !stepOK(h) {return Err("Curve analysis: invalid derivative step");}
    if !is_finite(d) {return Err("Curve analysis: distance must be finite");}
    if length(p.parameters)!=length(p.rail.points) {return Err("Curve: sampling parameters must match retained points");}
    let s=station(p,d);
    let t=parameter(p,s.lo,s.t);
    let plan=stencil(t,h,p.closed);
    let at0=evaluate(k.arcPosition(t,1f64,p.closed));
    let samples=plan.offsets.map(fn(i)=>k.asList(evaluate(k.arcPosition(t+i*h,1f64,p.closed))));
    let a=k.derivatives(samples,k.asList(at0),plan.first,plan.second,h);
    let tangent=if a.defined {k.vec(a.tan)} else {position(p,station(p,s.d)).tan};
    let b=measure(a.defined,a.value,k.vec(a.normal));
    return Ok(pack(Position{p:at0,tan:tangent},s,b,"parametric",Some(t)));
}

// Draw a two-dimensional stroke set in the moving normal plane. Lengths
// and stroke width share one fit factor. Lift is already in world units.
record XY {x:f64,y:f64,}
record Layout {offset:Option<f64>,align:String,fit:Bool,lift:f64,wrap:Bool,maxStep:f64,}
record Drawing {strokes:List<List<v.Point>>,width:f64,extent:f64,}
record Fit {low:f64,start:f64,scale:f64,extent:f64,}
pub fn layout(p:Path)->Layout {
    return Layout{offset:None,align:"center",fit:false,lift:0f64,wrap:p.closed,maxStep:0.05f64};
}
fn fit(p:Path,o:Layout,low:f64,high:f64)->Result<Fit,String> {
    let size=p.rail.distance;
    let extent=high-low;
    let scale=if o.fit && extent>size {size/extent} else {1f64};
    let anchor=if o.align=="start" {0f64} else {if o.align=="end" {1f64} else {0.5f64}};
    let offset=o.offset.fold(fn(t)=>t,fn(e)=>size*anchor);
    if !is_finite(offset) {return Err("Curve: invalid drawing offset");}
    let start=offset-extent*scale*anchor;
    if !o.wrap && (start< -1e-9f64 || start+extent*scale>size+1e-9f64) {
        return Err("Curve: drawing exceeds open path; reduce size or change offset");
    }
    return Ok(Fit{low:low,start:start,scale:scale,extent:extent*scale});
}
fn projectStroke(p:Path,u:XY,angle:f64)->v.Point {
    let frame0=pose(p,station(p,u.x));
    let normal=if angle==0f64 {frame0.normal} else {
        v.add(v.scale(frame0.normal,math.cos(angle)),v.scale(frame0.binormal,math.sin(angle)))};
    return m.mad(frame0.p,normal,u.y);
}
// Densify in local coordinates first. Both ordinary and retained
// curves use the same fit, point budget and station spacing.
fn coordinate(f:Fit,u:List<f64>,lift:f64)->XY {
    return XY{x:f.start+(u.at_or(0,0f64)-f.low)*f.scale,y:u.at_or(1,0f64)*f.scale+lift};
}
record LayoutPlan {strokes:List<List<XY>>,width:f64,extent:f64,}
fn draw(p:Path,lines:List<List<XY>>,width:f64,o:Layout,f:Fit)->Result<LayoutPlan,String> {
    var result:Buffer<List<XY>>=Buffer.empty();
    var budget:f64=0f64;
    for line in lines {
        var out:Buffer<XY>=Buffer.empty();
        var prev:List<f64>=[];
        for a in line {
            let pt=[a.x,a.y];
            let before=if length(prev)==0 {pt} else {prev};
            let count=k.strokeCount(pt,before,f.scale,o.maxStep);
            budget=budget+count;
            if budget<=65536f64 {
                for i in k.ids(m.unsigned(count)) {
                    let u=k.strokeSample(before,pt,f64_from_u32(i+1)/count);
                    out=out.push(coordinate(f,u,o.lift));
                }
            }
            prev=pt;
        }
        result=result.push(out.freeze());
    }
    if budget>65536f64 {return Err("Curve: curve drawing point budget exceeded");}
    if length(p.rotations)==0 {return Err("Quaternion: matrix must be a proper orthonormal rotation");}
    return Ok(LayoutPlan{strokes:result.freeze(),width:width*f.scale,extent:f.extent});
}
fn drawingPlan(p:Path,lines:List<List<XY>>,width:f64,o:Layout)->Result<LayoutPlan,String> {
    if (o.align!="start" && o.align!="center" && o.align!="end") || (o.wrap && !p.closed) ||
        !is_finite(o.lift) || !(o.maxStep>=1e-5f64 && o.maxStep<=1e3f64) {return Err("Curve: invalid curve drawing settings");}
    if length(lines)>8192 || !(width>=1e-5f64 && width<=1e3f64) {return Err("Curve: drawing needs bounded strokes");}
    var low:f64=math.infinity();
    var high:f64= -math.infinity();
    var count:u32=0;
    var ok:Bool=true;
    for line in lines {
        count=count+length(line);
        for a in line {
            ok=ok && m.abs(a.x)<=1e9f64 && m.abs(a.y)<=1e9f64;
            low=v.min(low,a.x);
            high=v.max(high,a.x);
        }
    }
    if !ok || count>32768 {return Err("Curve: drawing needs finite XY points");}
    if count==0 {return Ok(LayoutPlan{strokes:[],width:width,extent:0f64});}
    let fitted=fit(p,o,low,high)?;
    return draw(p,lines,width,o,fitted);
}
fn drawWithTilt(p:Path,lines:List<List<XY>>,width:f64,o:Layout,tilt:fn(f64)->f64)->Result<Drawing,String> {
    let plan=drawingPlan(p,lines,width,o)?;
    let strokes=plan.strokes.map(fn(line)=>line.map(fn(u)=>projectStroke(p,u,tilt(u.x))));
    return Ok(Drawing{strokes:strokes,width:plan.width,extent:plan.extent});
}
pub fn drawOnPath(p:Path,lines:List<List<XY>>,width:f64,o:Layout)->Result<Drawing,String> {
    return drawWithTilt(p,lines,width,o,fn(d)=>0f64);
}
