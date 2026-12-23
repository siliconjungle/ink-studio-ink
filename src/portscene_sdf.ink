module StudioSceneFields;
import "rig.ink" as r;
import "geometry_math.ink" as g;
import "geometry_spatial.ink" as spatial;
import "js_math.ink" as math;

// Evaluate analytic graphs as a stack of distances and surface owners.
// Each transform saves its input point and applies its scale on the way out.
// The native lattice compiler takes over at the 16-work-unit boundary.
// The host retains the exact frozen pigment and constant tag objects.
// Slots are opaque handles and never refer to the application object IDs.
record Paint { objectId:String, materialId:String, pigment:u32, fixed:u32, }
record Op { kind:String, dimensions:r.Point, pose:r.Transform, scale:f64, paint:Paint, }
record Plan { ops:List<Op>, work:u32, objects:List<String>, materials:List<String>, tagged:Bool, }
record Hit { value:f64, paint:Paint, }
fn emptyPaint()->Paint { return Paint{objectId:"",materialId:"",pigment:0,fixed:0}; }
fn instruction(kind:String)->Op {
    return Op{kind:kind,dimensions:r.zero(),pose:r.Transform{axes:r.identity(),offset:r.zero()},scale:1f64,paint:emptyPaint()};
}
pub fn primitive(kind:String,dims:r.Point,rounding:f64)->Plan {
    let op=instruction(kind);
    return Plan{ops:[Op{..op,dimensions:dims,scale:rounding}],work:1,objects:[],materials:[],tagged:false};
}
pub fn transform(plan:Plan,pose:r.Transform)->Plan {
    let start=instruction("enter");
    let finish=instruction("leave");
    let scale=spatial.distanceScale(pose.axes);
    let enter=Op{..start,pose:r.Transform{axes:g.inv(pose.axes),offset:pose.offset},scale:scale};
    let leave=Op{..finish,scale:scale};
    return Plan{..plan,work:plan.work+1,ops:[enter].concat(plan.ops).concat([leave])};
}
pub fn bound(plan:Plan)->Plan { return Plan{..plan,work:plan.work+1}; }
pub fn tag(plan:Plan,paint:Paint)->Plan {
    let op=instruction("tag");
    let objects=if paint.objectId=="" {plan.objects} else {[paint.objectId]};
    let materials=if paint.materialId=="" {plan.materials} else {[paint.materialId]};
    return Plan{ops:plan.ops.concat([Op{..op,paint:paint}]),work:plan.work+1,
        objects:objects,materials:materials,tagged:true};
}
fn overlay(base:Paint,top:Paint)->Paint {
    return Paint{
        objectId:if top.objectId=="" {base.objectId} else {top.objectId},
        materialId:if top.materialId=="" {base.materialId} else {top.materialId},
        pigment:if top.pigment==0 {base.pigment} else {top.pigment},
        fixed:top.fixed
    };
}
pub fn combine(plans:List<Plan>,kind:String)->Plan {
    let subtract=kind=="subtract";
    let fold=instruction(if subtract {"union"} else {kind});
    var ops:List<Op>=[];
    var objects:List<String>=[];
    var materials:List<String>=[];
    var work:u32=1;
    var tagged:Bool=false;
    var count:u32=0;
    for p in plans {
        work=work+p.work;
        if work<=4096 {
            if count==0 || !subtract { objects=objects.concat(p.objects); }
            materials=materials.concat(p.materials);
            tagged=tagged || p.tagged;
            ops=ops.concat(p.ops);
            if count>0 && (!subtract || count>1) { ops=ops.concat([fold]); }
            count=count+1;
        }
    }
    if subtract { ops=ops.concat([instruction("subtract")]); }
    return Plan{ops:ops,work:work,objects:objects,materials:materials,tagged:tagged};
}
fn distance(kind:String,d:r.Point,p:r.Point,k:f64)->f64 {
    if kind=="sphere" {return g.len(p)-d.x;}
    if kind=="box" {
        let q=r.point(g.abs(p.x)-d.x+k,g.abs(p.y)-d.y+k,g.abs(p.z)-d.z+k);
        let outer=r.point(r.max(q.x,0f64),r.max(q.y,0f64),r.max(q.z,0f64));
        return g.len(outer)+r.min(r.max(q.x,r.max(q.y,q.z)),0f64)-k;
    }
    let cap=g.abs(p.y)-d.y/2f64;
    if kind=="capsule" { return g.len(r.point(p.x,r.max(0f64,cap),p.z))-d.x; }
    let edge=math.hypot(p.x,p.z)-d.x;
    if kind=="torus" {return math.hypot(edge,p.y)-d.y;}
    return math.hypot(r.max(0f64,edge),r.max(0f64,cap))+r.min(0f64,r.max(edge,cap));
}
fn resolveHit(kind:String,a:Hit,b:Hit)->Hit {
    if kind=="union" {return if b.value<a.value {b} else {a};}
    if kind=="intersection" {return if b.value>a.value {b} else {a};}
    if -b.value>a.value {
        let base=overlay(a.paint,b.paint);
        let paint=if b.paint.fixed==0 {a.paint} else {Paint{..base,objectId:a.paint.objectId,fixed:1}};
        return Hit{value: -b.value,paint:paint};
    }
    return a;
}
record State { saved:Map<u32,r.Point>, stack:Map<u32,Hit>, top:u32, depth:u32, p:r.Point, hit:Hit, }
fn execute(s:State,op:Op)->State {
    let kind=op.kind;
    let hit=s.hit;
    if kind=="enter" {
        return State{..s,saved:s.saved.set(s.depth,s.p),depth:s.depth+1,
            p:r.apply(op.pose.axes,r.sub(s.p,op.pose.offset))};
    }
    if kind=="leave" {
        return State{..s,depth:s.depth-1,p:s.saved.get_or(s.depth-1,s.p),hit:Hit{..hit,value:hit.value*op.scale}};
    }
    if kind=="tag" { return State{..s,hit:Hit{..hit,paint:overlay(hit.paint,op.paint)}}; }
    if kind=="union" || kind=="intersection" || kind=="subtract" {
        return State{..s,top:s.top-1,hit:resolveHit(kind,s.stack.get_or(s.top-1,hit),hit)};
    }
    return State{..s,stack:s.stack.set(s.top,hit),top:s.top+1,
        hit:Hit{value:distance(kind,op.dimensions,s.p,op.scale),paint:emptyPaint()}};
}
pub fn evaluate(plan:Plan,position:r.Point)->Hit {
    let start=State{saved:Map.empty(),stack:Map.empty(),top:0,depth:0,p:position,
        hit:Hit{value:0f64,paint:emptyPaint()}};
    let end=foldl(plan.ops,start,fn(op)=>fn(s)=>execute(s,op));
    return end.hit;
}

// Native catalogs always reserve zero for a missing label. Fold in the
// fallback before all other labels and preserve JS UTF-16 sort order in ABI.
pub fn catalog(labels:List<String>,fallback:String)->List<String> {
    var out:Buffer<String>=Buffer.empty();
    out=out.push("");
    if fallback!="" {out=out.push(fallback);}
    var previous:String="";
    for label in labels {
        if label!=fallback && label!=previous {out=out.push(label);}
        previous=label;
    }
    return out.freeze();
}
