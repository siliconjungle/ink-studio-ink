module Studio.DioramaQuery;
import "std:json" as j;
import "rig.ink" as r;
import "geometry_profile.ink" as profile;
import "geometry_math.ink" as g;
import "diorama_space.ink" as space;
import "diorama_geometry.ink" as geo;
import "diorama_warp.ink" as warp;
import "diorama_shapes.ink" as shapes;
import "diorama_plan.ink" as plan;
import "diorama_schema.ink" as schema;
import "diorama_charts.ink" as charts;
import "noise.ink" as noise;
import "js_math.ink" as math;

record Program {scene:plan.Scene,tables:noise.Noise,}
record Span {first:u32,lines:List<geo.Line>,placed:Bool,}
record Sample {span:Span,points:List<r.Point>,distances:List<f64>,distance:f64,}
pub fn program(scene:plan.Scene)->Program {return Program{scene:scene,tables:shapes.tables(scene.seed)};}
fn span(scene:plan.Scene,index:u32,placed:Bool)->Span {
    let line=plan.command(scene,index);
    return Span{first:line.first,lines:scene.lines.drop(line.first).take(index-line.first+1),placed:placed};
}
fn pulled(op:geo.Op,q:r.Point)->r.Point {
    return match op {
        geo.Op.Draw(s)=>q, geo.Op.Join(c)=>q, geo.Op.Warp(w)=>warp.inverse(w,q),
        geo.Op.Skin(k)=>q, geo.Op.Register=>q,
    };
}
fn local(line:geo.Line,point:r.Point,posed:Bool)->r.Point {
    return if posed {space.inverse(line.pose,point)} else {point};
}
// Pass query coordinates down from the root. Each operand receives the
// same point before applying its own inverse transformation. Rest traces
// omit just the root pose. Their nested tools stay exactly as authored.
fn coordinates(part:Span,p:r.Point)->List<r.Point> {
    let n=length(part.lines);
    var points:Buffer<r.Point>=buffer_fill(n,p);
    var i:u32=n;
    for ignored in part.lines {
        i=i-1;
        let line=part.lines.at_or(i,ignored);
        if line.first<part.first+i {
            let q=local(line,points.at_or(i,p),part.placed||i+1<n);
            let pos=pulled(line.op,q);
            points=points.set(i-1,pos);
            if line.left<part.first+i-1 {points=points.set(line.left-part.first,pos);}
        }
    }
    return points.freeze();
}
fn apply(op:geo.Op,tables:noise.Noise,p:r.Point,left:f64,right:f64)->f64 {
    return match op {
        geo.Op.Draw(s)=>shapes.distance(s,p),
        geo.Op.Join(c)=>profile.join(c.how,left,right,c.size,c.steps),
        geo.Op.Warp(w)=>left/w.lip,
        geo.Op.Skin(k)=>geo.coat(k,p,tables,left),
        geo.Op.Register=>left,
    };
}
fn sample(tables:noise.Noise,part:Span,p:r.Point)->Sample {
    let points=coordinates(part,p);
    var values:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    var last:f64=1e9f64;
    for line in part.lines {
        let posed=part.placed||i+1<length(part.lines);
        let at=points.at_or(i,p);
        let q=local(line,at,posed);
        let left=values.at_or(line.left-part.first,last);
        let distance=apply(line.op,tables,q,left,last);
        last=geo.displaced(line,tables,at,distance,posed);
        values=values.push(last);
        i=i+1;
    }
    return Sample{span:part,points:points,distances:values.freeze(),distance:last};
}
pub fn evaluate(a:Program,index:u32,p:r.Point,placed:Bool)->Sample {
    return sample(a.tables,span(a.scene,index,placed),p);
}
pub fn distance(a:Program,index:u32,p:r.Point,placed:Bool)->f64 {
    return evaluate(a,index,p,placed).distance;
}
pub fn normal(a:Program,index:u32,p:r.Point,placed:Bool,epsilon:f64)->r.Point {
    let rows=span(a.scene,index,placed);
    let d=sample(a.tables,rows,p).distance;
    let x=sample(a.tables,rows,g.mad(p,r.identity().x,epsilon)).distance-d;
    let y=sample(a.tables,rows,g.mad(p,r.identity().y,epsilon)).distance-d;
    let z=sample(a.tables,rows,g.mad(p,r.identity().z,epsilon)).distance-d;
    return g.unit(r.point(x,y,z));
}

record MaterialHit {role:String,chart:Option<String>,paintIds:List<String>,}
record Choice {role:String,chart:Option<String>,cap:Option<String>,}
fn cut(how:String)->Bool {
    return schema.contains(["cut","cutRound","cutChamfer","cutStairs","cutColumns","engrave","groove"],how);
}
fn common(how:String)->Bool {
    return schema.contains(["common","commonRound","commonChamfer","commonStairs"],how);
}
fn clipped(op:geo.Joint,left:Choice,leftRole:String,a:f64,b:f64,res:f64)->Option<String> {
    let edge=if op.how=="common" {b} else {-b};
    if op.cap==None||math.abs(edge)>res*0.35f64||edge<=a+1e-7f64 {return left.cap;}
    return op.cap.fold(fn(v)=>Some(if v==j.null() {leftRole} else {geo.material(v).role}),fn(u)=>left.cap);
}
fn combined(op:geo.Joint,line:geo.Line,left:Choice,right:Choice,leftRole:String,ramp:String,a:f64,b:f64,res:f64)->Choice {
    let subtract=cut(op.how);
    let useLeft=subtract||(if common(op.how) {a>=b} else {a<=b});
    let chart:Option<String>=if subtract&& -b>=a {None} else {if useLeft {left.chart} else {right.chart}};
    let cap=clipped(op,left,leftRole,a,b,res);
    if line.explicit {return Choice{role:line.material.role,chart:chart,cap:cap};}
    if subtract||op.mask {return Choice{role:left.role,chart:chart,cap:cap};}
    let fromLeft=if op.preserveRamps {left.role} else {line.material.role};
    let fromRight=if op.preserveRamps||ramp=="" {right.role} else {ramp};
    return Choice{role:if b<a {fromRight} else {fromLeft},chart:chart,cap:cap};
}
fn selectNode(line:geo.Line,s:Sample,i:u32,left:Choice,right:Choice,res:f64)->Choice {
    let a=line.left-s.span.first;
    let pre=s.span.lines.at_or(a,line);
    let l=s.distances.at_or(a,0f64);
    let rIndex=if i>0 {i-1} else {i};
    let b=s.distances.at_or(rIndex,0f64);
    let ramp=s.span.lines.at_or(rIndex,line).material.ramp;
    let own=Choice{role:line.material.role,chart:None,cap:None};
    let use=if line.explicit {Choice{..own,chart:left.chart}} else {left};
    return match line.op {
        geo.Op.Draw(m)=>own, geo.Op.Join(c)=>combined(c,line,left,right,pre.material.role,ramp,l,b,res),
        geo.Op.Warp(w)=>use, geo.Op.Skin(k)=>use, geo.Op.Register=>left,
    };
}
fn projected(line:geo.Line,chosen:Choice,p:r.Point,n:r.Point,posed:Bool)->Choice {
    if line.projector==None {return chosen;}
    let point=local(line,p,posed);
    let normal=if posed {space.inverseDirection(line.pose,n)} else {n};
    let hit:Option<charts.Hit>=line.projector.fold(fn(c)=>charts.locate(c,point,normal),fn(u)=>None);
    return Choice{..chosen,chart:hit.fold(fn(v)=>Some(v.chart),fn(u)=>None)};
}
fn selected(s:Sample,n:r.Point,res:f64)->Choice {
    var last:Choice=Choice{role:"",chart:None,cap:None};
    var choices:Buffer<Choice>=Buffer.empty();
    var i:u32=0;
    for line in s.span.lines {
        let left=choices.at_or(line.left-s.span.first,last);
        let chosen=selectNode(line,s,i,left,last,res);
        last=projected(line,chosen,s.points.at_or(i,r.zero()),n,s.span.placed||i+1<length(s.span.lines));
        choices=choices.push(last);
        i=i+1;
    }
    let done=choices.freeze();
    return done.at_or(i-1,last);
}
pub fn materialAt(a:Program,index:u32,p:r.Point,n:r.Point,placed:Bool)->MaterialHit {
    let s=evaluate(a,index,p,placed);
    let choice=selected(s,n,plan.command(a.scene,index).options.res);
    return MaterialHit{role:choice.cap.fold(fn(v)=>v,fn(u)=>choice.role),chart:if choice.cap==None {choice.chart} else {None},paintIds:[]};
}
