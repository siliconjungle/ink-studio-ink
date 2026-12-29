module Studio.GeometryRoutesSweep;
import "geometry_routes_sections.ink" as sec;
import "geometry_routes_hull.ink" as hull;
import "geometry_profile.ink" as p;
import "geometry_math.ink" as m;
import "rig.ink" as v;

record Options {section:sec.Section,spacing:f64,minClearance:f64,maxSamples:u32,}
record Outcome {status:String,samples:u32,point:Option<v.Point>,clearance:Option<f64>,}
pub fn defaults(section:sec.Section)->Options {
    return Options{section:section,spacing:0.12f64,minClearance:0f64,maxSamples:10000};
}
record Program {guide:sec.Guide,grid:sec.Grid,o:Options,}
fn valid(o:Options)->Bool {
    return is_finite(o.minClearance) && o.minClearance>=0f64 && o.spacing>1e-9f64 &&
        is_finite(o.spacing) && o.maxSamples>0 && o.maxSamples<=1000000;
}
fn prepare(points:List<v.Point>,o:Options,path:Bool)->Result<Program,String> {
    let n=length(points);
    let finite=foldl(points,true,fn(pt)=>fn(ok)=>ok && hull.point(pt));
    if path && (n<2 || n>4097 || !finite) {return Err("A swept path needs 2 to 4097 finite points");}
    let issue="A swept route needs a finite section, spacing and a clearance field";
    if n==2 && (!finite || !valid(o)) {return Err(issue);}
    let guide=sec.guide(points,o.spacing);
    if !sec.valid(guide) {return Err("Swept routes need a nonzero horizontal run");}
    let grid=sec.grid(o.section,o.spacing)?;
    if !valid(o) {return Err(issue);}
    return Ok(Program{guide:guide,grid:grid,o:o});
}
fn result(status:String,n:u32)->Outcome {
    return Outcome{status:status,samples:n,point:None,clearance:None};
}
record Run {
    span:sec.Span,index:u32,row:f64,join:Bool,center:v.Point,cursor:sec.Cursor,
    location:p.UV,layers:f64,layer:f64,answer:Outcome,
}
fn column(s:Run,grid:sec.Grid,limit0:u32)->Run {
    let layers=sec.ticks(s.cursor.current.vertical,grid.spacing);
    if layers+1f64>f64_from_u32(limit0-s.answer.samples) {
        return Run{..s,answer:result("budget",s.answer.samples)};
    }
    return Run{..s,location:sec.location(s.cursor,s.center),layers:layers,layer:0f64};
}
fn start(program:Program,index:u32,samples:u32)->Run {
    let grid=program.grid;
    let fallback=sec.span(v.zero(),v.point(1f64,0f64,0f64),1f64);
    let span=program.guide.spans.at_or(index,fallback);
    let cursor=sec.begin(sec.cross(span,grid),grid.spacing);
    let s=Run{span:span,index:index,row:0f64,join:false,center:span.start,cursor:cursor,
        location:p.uv(0f64,0f64),layers:0f64,layer:0f64,answer:result("",samples)};
    // A straight span is all-or-nothing. Joins charge one column at a time.
    if (span.rows+1f64)*grid.rowSamples>f64_from_u32(program.o.maxSamples-samples) {
        return Run{..s,answer:result("budget",samples)};
    }
    return column(s,grid,program.o.maxSamples);
}
fn following(program:Program,s:Run)->Run {
    let grid=program.grid;
    if !s.join && s.row<s.span.rows {
        let row=s.row+1f64;
        let at=m.mad(s.span.start,s.span.delta,row/s.span.rows);
        let cursor=sec.begin(s.cursor.strips,grid.spacing);
        return column(Run{..s,row:row,center:at,cursor:cursor},grid,program.o.maxSamples);
    }
    if s.index+1==length(program.guide.spans) {return Run{..s,answer:result("ok",s.answer.samples)};}
    if !s.join {
        let next=program.guide.spans.at_or(s.index+1,s.span);
        let turns=sec.join(grid,s.span,sec.turn(s.span,next));
        if length(turns)>0 {
            let cursor=sec.begin(turns,grid.spacing);
            return column(Run{..s,join:true,center:s.span.end,cursor:cursor},grid,program.o.maxSamples);
        }
    }
    return start(program,s.index+1,s.answer.samples);
}
fn next(program:Program,s:Run)->Run {
    if s.layer<s.layers {return Run{..s,layer:s.layer+1f64};}
    let cursor=sec.advance(s.cursor,program.grid.spacing);
    if cursor.done {return following(program,s);}
    return column(Run{..s,cursor:cursor},program.grid,program.o.maxSamples);
}
fn point(s:Run)->v.Point {
    let dy=sec.value(s.cursor.current.vertical,s.layer,s.layers);
    return v.point(s.location.x,s.center.y+dy,s.location.y);
}
fn observe(program:Program,s:Run,d:f64)->Run {
    let n=s.answer.samples+1;
    if is_nan(d) {return Run{..s,answer:result("invalid",n)};}
    if d<program.o.minClearance {
        return Run{..s,answer:Outcome{status:"blocked",samples:n,point:Some(point(s)),clearance:Some(d)}};
    }
    return next(program,Run{..s,answer:result("",n)});
}
fn finish(answer:Outcome)->Result<Outcome,String> {
    if answer.status=="invalid" {return Err("A clearance field must return a signed distance");}
    return Ok(answer);
}
fn evaluate(request:Result<Program,String>,clearance:fn(v.Point)->f64)->Result<Outcome,String> {
    let program=request?;
    let state=repeat_until(program.o.maxSamples,start(program,0,0),fn(s)=>s.answer.status!="",
        fn(i)=>fn(s)=>observe(program,s,clearance(point(s))));
    return finish(state.answer);
}
pub fn sweep(start0:v.Point,end:v.Point,o:Options,clearance:fn(v.Point)->f64)->Result<Outcome,String> {
    return evaluate(prepare([start0,end],o,false),clearance);
}
pub fn sweepPath(points:List<v.Point>,o:Options,clearance:fn(v.Point)->f64)->Result<Outcome,String> {
    return evaluate(prepare(points,o,true),clearance);
}
