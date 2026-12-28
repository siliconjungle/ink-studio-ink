module Studio.SceneCameraAtlas;
import "portlens_atlas.ink" as atlas;
import "portlens_capture.ink" as capturePlan;

record View {id:String,rect:atlas.Tile,fps:f64,source:Bool,}
record Plan {width:u32,height:u32,maxViews:u32,maxPixels:u32,views:List<View>,}
record Tile {view:View,uv:List<f64>,sample:capturePlan.Tile,version:u32,}
record State {plan:Plan,tiles:List<Tile>,time:Option<f64>,next:u32,disposed:Bool,}
record Capture {state:State,updated:List<String>,deferred:List<String>,pixels:u32,rewound:Bool,}
fn valid(id:String)->Bool {
    let count=string_byte_len(id);
    if count==0||count>64 {return false;}
    var i:u32=0;
    var ok:Bool=true;
    while ok&&i<count limit 64 {
        let n=string_byte_at(id,i).fold(fn(x)=>x,fn(u)=>0);
        ok=n>=48&&n<=57||n>=65&&n<=90||n>=97&&n<=122||n==95||n==45;
        i=i+1;
    }
    return ok;
}
fn check(q:View)->Bool {
    let t=q.rect;
    return valid(q.id)&&q.fps>0f64&&q.fps<=240f64&&t.x<=4096&&t.y<=4096&&t.width<=4096&&t.height<=4096;
}
pub fn prepare(p:Plan)->Result<List<Tile>,String> {
    if p.width==0||p.height==0||p.width>4096||p.height>4096||p.maxViews==0||p.maxViews>64||
        p.maxPixels==0||p.maxPixels>16777216||length(p.views)==0||length(p.views)>64 {return Err("invalid camera atlas budgets");}
    var rows:Buffer<Tile>=Buffer.empty();
    var rects:List<atlas.Tile>=[];
    var retained:u32=0;
    var issue:String="";
    for v in p.views {
        if !check(v)||length(p.views.filter(fn(q)=>q.id==v.id))!=1 {issue="invalid camera atlas view";}
        if issue=="" {
            let t=v.rect;
            let fit=atlas.place(t,rects,p.width,p.height,p.maxPixels,v.source,retained,1048576);
            if !fit.fits||fit.tooLarge||fit.overlap {issue="invalid camera atlas tile or retained output budget";}
            let sample=capturePlan.Tile{width:t.width,height:t.height,fps:v.fps,captured:false,time:0f64};
            rows=rows.push(Tile{view:v,uv:fit.uv,sample:sample,version:0});
            retained=fit.retained;
            rects=rects.concat([t]);
        }
    }
    if issue!="" {return Err(issue);}
    return Ok(rows.freeze());
}
pub fn create(p:Plan)->Result<State,String> {
    let rows=prepare(p)?;
    return Ok(State{plan:p,tiles:rows,time:None,next:0,disposed:false});
}
fn clear(s:State)->State {
    let tiles=s.tiles.map(fn(t)=>Tile{..t,sample:capturePlan.Tile{..t.sample,captured:false,time:0f64},version:t.version+1});
    return State{..s,tiles:tiles,time:None,next:0};
}
pub fn reset(s:State)->Result<State,String> {
    if s.disposed {return Err("disposed camera atlas");}
    return Ok(clear(s));
}
pub fn dispose(s:State)->State {return State{..s,disposed:true};}
// Commit the returned state once rendering succeeds. The backend owns
// image data, while versions invalidate the corresponding surface copies.
fn run(s:State,time:f64,rewound:Bool)->Capture {
    let steps=capturePlan.schedule(s.tiles.map(fn(t)=>t.sample),s.next,time,s.plan.maxViews,s.plan.maxPixels);
    var updated:Buffer<String>=Buffer.empty();
    var deferred:Buffer<String>=Buffer.empty();
    var next:u32=s.next;
    var pixels:u32=0;
    let names=s.plan.views.map(fn(v)=>v.id);
    for step in steps {
        let id=names.at_or(step.index,"");
        if step.defer {deferred=deferred.push(id);} else {updated=updated.push(id);}
        pixels=step.pixels;
        next=step.next;
    }
    let ids=updated.freeze();
    let tiles=s.tiles.map(fn(t)=>if length(ids.filter(fn(id)=>t.view.id==id))>0 {
        Tile{..t,sample:capturePlan.Tile{..t.sample,captured:true,time:time},version:t.version+1}
    } else {t});
    return Capture{state:State{..s,time:Some(time),next:next,tiles:tiles},updated:ids,deferred:deferred.freeze(),pixels:pixels,rewound:rewound};
}
pub fn capture(s:State,time:f64)->Result<Capture,String> {
    if s.disposed||!is_finite(time) {return Err("invalid camera capture");}
    let rewind=s.time.fold(fn(t)=>capturePlan.rewind(true,t,time),fn(u)=>false);
    return Ok(run(if rewind {clear(s)} else {s},time,rewind));
}
