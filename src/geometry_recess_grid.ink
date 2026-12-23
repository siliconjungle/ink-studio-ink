module StudioGeometryRecessGrid;
import "geometry_recess.ink" as recess;
import "geometry_profile.ink" as p;
import "geometry_planes.ink" as order;
import "geometry_math.ink" as m;
import "rig.ink" as r;
import "js_math.ink" as math;

// One job covers a horizontal cap span, a gridded wall, or a radial
// triangle. Charge the whole job before releasing any of its points.
record Job {kind:u32,a:r.Point,b:r.Point,c:r.Point,columns:u32,rows:u32,}
record Progress {stage:u32,row:u32,used:f64,}
record Batch {jobs:List<Job>,progress:Progress,over:Bool,}
record Plan {jobs:Buffer<Job>,size:u32,used:f64,over:Bool,}
fn start(used:f64)->Plan {return Plan{jobs:Buffer.empty(),size:0,used:used,over:false};}
fn reserve(plan:Plan,job:Job,cost:f64)->Plan {
    if plan.over||plan.used+cost>1000000f64 {return Plan{..plan,over:true};}
    return Plan{jobs:plan.jobs.push(job),size:plan.size+1,used:plan.used+cost,over:false};
}
fn finish(plan:Plan,stage:u32,row:u32)->Batch {
    let cursor=Progress{stage:stage,row:row,used:plan.used};
    return Batch{jobs:plan.jobs.freeze(),progress:cursor,over:plan.over};
}
fn divisions(length:f64,spacing:f64)->f64 {return math.max(1f64,ceil(length/spacing));}
fn triangle(a:r.Point,b:r.Point,c:r.Point,spacing:f64,plan:Plan)->Plan {
    let side=math.max(m.dist(a,b),math.max(m.dist(b,c),m.dist(c,a)));
    let n=divisions(side,spacing);
    let job=Job{kind:2,a:a,b:r.sub(b,a),c:r.sub(c,a),columns:m.unsigned(n),rows:m.unsigned(n)};
    return reserve(plan,job,(n+1f64)*(n+2f64)/2f64);
}
pub fn radial(faces:List<recess.Face>,spacing:f64)->Batch {
    var plan:Plan=start(0f64);
    for face in faces {
        if !plan.over {
            let a=face.vertices.at_or(0,r.zero());
            let b=face.vertices.at_or(1,r.zero());
            let c=face.vertices.at_or(2,r.zero());
            plan=triangle(a,b,c,spacing,plan);
            if length(face.vertices)>3 {plan=triangle(a,c,face.vertices.at_or(3,r.zero()),spacing,plan);}
        }
    }
    return finish(plan,4,0);
}
fn wall(edges:List<p.Edge>,lo:f64,hi:f64,spacing:f64,s:Plan)->Plan {
    let depth=hi-lo;
    let rows=divisions(depth,spacing);
    var plan:Plan=s;
    for e in edges {
        let columns=divisions(math.hypot(e.dx,e.dy),spacing);
        let job=Job{kind:1,a:recess.at(e.a,lo),b:r.point(e.dx,e.dy,depth),c:r.zero(),
            columns:m.unsigned(columns),rows:m.unsigned(rows)};
        plan=reserve(plan,job,columns*(rows+1f64));
    }
    return plan;
}
record Cap {edges:List<p.Edge>,lo:f64,height:f64,rows:f64,z:f64,spacing:f64,}
fn cap(primary:List<p.Edge>,extra:List<p.Edge>,z:f64,spacing:f64)->Cap {
    let initial=primary.at_or(0,p.edge(recess.empty(),recess.empty())).a.y;
    let lo=foldl(primary,initial,fn(e)=>fn(v)=>math.min(v,e.a.y));
    let hi=foldl(primary,initial,fn(e)=>fn(v)=>math.max(v,e.a.y));
    return Cap{edges:primary.concat(extra),lo:lo,height:hi-lo,rows:divisions(hi-lo,spacing),z:z,spacing:spacing};
}
fn crossings(edges:List<p.Edge>,y:f64)->List<f64> {
    let rows=edges.filter(fn(e)=>(e.a.y>y)!=(e.b.y>y));
    let keys=rows.map(fn(e)=>e.a.x+e.dx*(y-e.a.y)/e.dy);
    return order.order(keys).map(fn(i)=>keys.at_or(i,0f64));
}
record Scan {row:u32,plan:Plan,}
fn scan(c:Cap,state:Scan)->Scan {
    let y=c.lo+c.height*(f64_from_u32(state.row)+0.5f64)/c.rows;
    let xs=crossings(c.edges,y);
    var plan:Plan=state.plan;
    for i in p.indices(quot_or(length(xs),2,0)) {
        let x=xs.at_or(2*i,0f64);
        let span=xs.at_or(2*i+1,x)-x;
        if span>0f64 {
            let columns=divisions(span,c.spacing);
            let job=Job{kind:0,a:r.point(x,y,c.z),b:r.point(span,0f64,0f64),c:r.zero(),columns:m.unsigned(columns),rows:0};
            plan=reserve(plan,job,columns);
        }
    }
    return Scan{row:state.row+1,plan:plan};
}
fn select(s:recess.Surface,spacing:f64,stage:u32)->Cap {
    if stage==0 {return cap(s.outer,s.inner,s.front,spacing);}
    if stage==1 {return cap(s.outer,[],s.back,spacing);}
    return cap(s.inner,[],s.floor,spacing);
}
pub fn grid(s:recess.Surface,spacing:f64,progress:Progress)->Batch {
    let stage=progress.stage;
    if stage==3 {
        let outer=wall(s.outer,s.back,s.front,spacing,start(progress.used));
        return finish(wall(s.inner,s.floor,s.front,spacing,outer),4,0);
    }
    let c=select(s,spacing,stage);
    if c.rows>1000000f64 {return Batch{jobs:[],progress:progress,over:true};}
    let first=Scan{row:progress.row,plan:start(progress.used)};
    let end=repeat_until(128,first,fn(q)=>q.plan.over||q.plan.size>=512||f64_from_u32(q.row)>=c.rows,
        fn(i)=>fn(q)=>scan(c,q));
    let done=f64_from_u32(end.row)>=c.rows;
    return finish(end.plan,if done {stage+1} else {stage},if done {0} else {end.row});
}

// A continuation bounds the transfer even when one triangle or one long
// wall accounts for almost the entire million-point authoring allowance.
record Cursor {job:u32,i:u32,j:u32,}
record Page {points:List<r.Point>,cursor:Cursor,}
record Output {points:Buffer<r.Point>,cursor:Cursor,}
fn value(job:Job,cursor:Cursor)->r.Point {
    let a=job.a;
    let b=job.b;
    let c=job.c;
    let i=f64_from_u32(cursor.i);
    let j=f64_from_u32(cursor.j);
    let n=f64_from_u32(job.columns);
    if job.kind==0 {return r.point(a.x+b.x*(i+0.5f64)/n,a.y,a.z);}
    if job.kind==1 {return r.point(a.x+b.x*i/n,a.y+b.y*i/n,a.z+b.z*j/f64_from_u32(job.rows));}
    return r.point(a.x+b.x*i/n+c.x*j/n,a.y+b.y*i/n+c.y*j/n,a.z+b.z*i/n+c.z*j/n);
}
fn next(job:Job,cursor:Cursor)->Cursor {
    let radial=job.kind==2;
    let rows=if radial {job.rows-cursor.i} else {job.rows};
    if cursor.j<rows {return Cursor{..cursor,j:cursor.j+1};}
    let columns=if radial {job.columns+1} else {job.columns};
    if cursor.i+1<columns {return Cursor{job:cursor.job,i:cursor.i+1,j:0};}
    return Cursor{job:cursor.job+1,i:0,j:0};
}
fn emit(job:Job,out:Output)->Output {
    let q=value(job,out.cursor);
    return Output{points:out.points.push(q),cursor:next(job,out.cursor)};
}
pub fn page(jobs:List<Job>,cursor:Cursor)->Page {
    let blank=Job{kind:0,a:r.zero(),b:r.zero(),c:r.zero(),columns:1,rows:0};
    let start=Output{points:Buffer.empty(),cursor:cursor};
    let out=repeat_until(2048,start,fn(s)=>s.cursor.job>=length(jobs),
        fn(i)=>fn(s)=>emit(jobs.at_or(s.cursor.job,blank),s));
    return Page{points:out.points.freeze(),cursor:out.cursor};
}
