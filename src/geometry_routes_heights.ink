module Studio.GeometryRoutesHeights;
import "geometry_routes_bands.ink" as fit;
import "geometry_routes_sections.ink" as sec;
import "geometry_routes_hull.ink" as hull;
import "geometry_profile.ink" as p;
import "geometry_plans.ink" as plan;
import "geometry_math.ink" as m;
import "js_math.ink" as js;
import "rig.ink" as v;

record Options {section:sec.Section,minHeight:f64,maxHeight:f64,spacing:f64,maxStations:u32,maxSamples:u32,}
record Station {point:p.UV,band:fit.Band,}
record Outcome {status:String,samples:u32,stations:List<Station>,}
pub fn defaults(section:sec.Section,low:f64,high:f64)->Options {
    return Options{section:section,minHeight:low,maxHeight:high,spacing:0.12f64,maxStations:256,maxSamples:10000};
}
record Program {guide:sec.Guide,grid:sec.Grid,o:Options,}
fn valid(o:Options)->Bool {
    return hull.scalar(o.minHeight) && hull.scalar(o.maxHeight) && o.minHeight<=o.maxHeight &&
        is_finite(o.spacing) && o.spacing>1e-9f64 && o.maxStations>=2 && o.maxStations<=4096 &&
        o.maxSamples>=1 && o.maxSamples<=1000000;
}
fn prepare(path:List<p.UV>,o:Options)->Result<Program,String> {
    if !hull.ring(path,2,4097) || !valid(o) {
        return Err("Section height bands need a finite planar guide, height range, spacing and clearance callback");
    }
    let grid=sec.grid(o.section,o.spacing)?;
    let guide=sec.guide(path.map(fn(q)=>v.point(q.x,0f64,q.y)),o.spacing);
    if !sec.valid(guide) {return Err("Section height bands need nonzero horizontal spans");}
    return Ok(Program{guide:guide,grid:grid,o:o});
}
record Row {index:u32,span:sec.Span,start:f64,tick:f64,}
record StationScan {center:v.Point,range:sec.Range,cursor:sec.Cursor,}
record Run {row:Row,scan:StationScan,stations:Buffer<Station>,status:String,samples:u32,}
fn strips(program:Program,row:Row)->List<sec.Strip> {
    let cross=sec.cross(row.span,program.grid);
    if row.tick<row.span.rows || row.index+1==length(program.guide.spans) {return cross;}
    let next=program.guide.spans.at_or(row.index+1,row.span);
    let turn=sec.turn(row.span,next);
    if turn==0f64 {return cross;}
    return cross.concat(sec.cross(next,program.grid)).concat(sec.join(program.grid,row.span,turn));
}
fn begin(program:Program,row:Row)->StationScan {
    let s=row.span;
    let point=if row.tick==s.rows {s.end} else {m.mad(s.start,s.delta,row.tick/s.rows)};
    let cursor=sec.begin(strips(program,row),program.grid.spacing);
    return StationScan{center:point,range:sec.range(program.o.minHeight,program.o.maxHeight),cursor:cursor};
}
fn initial(program:Program)->Run {
    let span=program.guide.spans.at_or(0,sec.span(v.zero(),v.point(1f64,0f64,0f64),1f64));
    let row=Row{index:0,span:span,start:0f64,tick:0f64};
    let status=if program.guide.stations>f64_from_u32(program.o.maxStations) {"budget"} else {""};
    return Run{row:row,scan:begin(program,row),stations:Buffer.empty(),status:status,samples:0};
}
fn complete(program:Program,s:Run,range:sec.Range)->Run {
    let r=s.row;
    let last=r.tick==r.span.rows;
    let at=r.start+r.span.run*(r.tick/r.span.rows);
    let b=fit.Band{..fit.band(at,range.low,range.high),keep:r.tick==0f64 || last};
    let stations=s.stations.push(Station{point:plan.vec(s.scan.center),band:b});
    if last && r.index+1==length(program.guide.spans) {return Run{..s,stations:stations,status:"ok"};}
    let row=if last {
        Row{index:r.index+1,span:program.guide.spans.at_or(r.index+1,r.span),start:r.start+r.span.run,tick:1f64}
    } else {Row{..r,tick:r.tick+1f64}};
    return Run{..s,row:row,scan:begin(program,row),stations:stations};
}
fn observe(program:Program,range:Option<sec.Range>,state:Run)->Run {
    let s=Run{..state,samples:state.samples+1};
    let previous=s.scan.range;
    let value=range.fold(fn(r)=>r,fn(u)=>previous);
    if is_nan(value.low) || is_nan(value.high) {return Run{..s,status:"invalid"};}
    let limited=sec.range(js.max(previous.low,value.low),js.min(previous.high,value.high));
    if limited.low>limited.high {return Run{..s,status:"blocked"};}
    let next=sec.advance(s.scan.cursor,program.grid.spacing);
    if next.done {return complete(program,s,limited);}
    return Run{..s,scan:StationScan{..s.scan,range:limited,cursor:next}};
}
fn finish(s:Run)->Result<Outcome,String> {
    if s.status=="invalid" {return Err("Section clearance must return a center height interval or null");}
    let status=if s.status=="" {"budget"} else {s.status};
    let stations=if status=="ok" {s.stations.freeze()} else {[]};
    return Ok(Outcome{status:status,samples:s.samples,stations:stations});
}
record Query {x:f64,z:f64,low:f64,high:f64,}
fn query(scan:StationScan)->Query {
    let pt=sec.location(scan.cursor,scan.center);
    let range=scan.cursor.current.vertical;
    return Query{x:pt.x,z:pt.y,low:range.low,high:range.high};
}
fn probe(q:Query,clearHeights:fn(f64,f64,f64,f64)->Option<sec.Range>)->Option<sec.Range> {
    return clearHeights(q.x,q.z,q.low,q.high);
}
pub fn sectionHeightBands(path:List<p.UV>,o:Options,
        clearHeights:fn(f64,f64,f64,f64)->Option<sec.Range>)->Result<Outcome,String> {
    let program=prepare(path,o)?;
    return finish(repeat_until(o.maxSamples,initial(program),fn(s)=>s.status!="",
        fn(i)=>fn(s)=>observe(program,probe(query(s.scan),clearHeights),s)));
}
