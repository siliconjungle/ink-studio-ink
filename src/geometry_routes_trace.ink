module Studio.GeometryRoutesTrace;
import "geometry_routes.ink" as r;
import "geometry_routes_march.ink" as f;
import "geometry_routes_travel.ink" as travel;
import "geometry_routes_hull.ink" as hull;
import "geometry_profile.ink" as p;
import "geometry_plans.ink" as plan;
import "js_math.ink" as js;
import "js_number.ink" as number;
import "rig.ink" as v;

// The immutable field contains the accepted times and parent links.
// Pass the same speed sampler to trace so every off-grid move is checked.
record Options {step:f64,maxSteps:u32,}
record Outcome {status:String,point:Option<v.Point>,source:Option<u32>,route:Option<r.Route>,tracedTime:Option<f64>,}
pub fn defaults(field:f.Field)->Options {return Options{step:field.grid.stride*0.45f64,maxSteps:4095};}
fn distance(a:p.UV,b:p.UV)->f64 {return plan.size(plan.sub(b,a));}
fn last(points:List<p.UV>)->p.UV {return p.get(points,length(points)-1);}
fn valid(g:f.Grid,q:p.UV,o:Options)->Bool {
    return hull.valid(q) && f.contained(g,q) && is_finite(o.step) && o.step>1e-8f64 && o.step<=g.stride &&
        o.maxSteps>=1 && o.maxSteps<=4095;
}
record Move {target:p.UV,source:u32,value:f64,immediate:Bool,}
fn move(pt:p.UV)->Move {return Move{target:pt,source:256,value:js.infinity(),immediate:true};}
fn pin(pt:p.UV,source:u32)->Move {return Move{..move(pt),source:source};}
fn closePins(pins:List<p.UV>,q:p.UV,step:f64)->List<Move> {
    var options:Buffer<Move>=Buffer.empty();
    var i:u32=0;
    for pt in pins {
        if distance(q,pt)<=step*1.9f64 {options=options.push(pin(pt,i));}
        i=i+1;
    }
    return options.freeze();
}
// At most one stride is taken at once. A five-cell window around the
// rounded position contains every bilinear corner needed by the central
// differences, trial step and fallback neighbors, including boundary cells.
record Storage {values:Buffer<f64>,parents:Buffer<f.Parent>,}
record View {grid:f.Grid,pins:List<p.UV>,values:List<f64>,window:f.Window,parent:f.Parent,}
record Windowed {storage:Storage,view:View,}
fn storeField(field:f.Field)->Storage {
    var values:Buffer<f64>=Buffer.empty();
    var parents:Buffer<f.Parent>=Buffer.empty();
    for value in field.values {values=values.push(value);}
    for link in field.parents {parents=parents.push(link);}
    return Storage{values:values,parents:parents};
}
fn window(g:f.Grid,pins:List<p.UV>,pt:p.UV,data:Storage)->Windowed {
    let at=f.around(g,pt);
    let x=number.round(at.x);
    let z=number.round(at.y);
    let w=f.Window{x:x-2f64,z:z-2f64,stride:5};
    var values:Buffer<f64>=Buffer.empty();
    for j in 0..5 {
        for i in 0..5 {
            let id=f.indexAt(g,w.x+f64_from_u32(i),w.z+f64_from_u32(j));
            values=values.push(data.values.at_or(id,js.infinity()));
        }
    }
    let id=f.indexAt(g,x,z);
    let link=data.parents.at_or(id,f.Parent{source:256,previous:g.count});
    let view=View{grid:g,pins:pins,values:values.freeze(),window:w,parent:link};
    return Windowed{storage:data,view:view};
}
fn time(field:View,x:f64,z:f64)->f64 {
    return f.at(field.grid,field.pins,field.values,p.uv(x,z),field.window);
}
fn gradient(field:View,pt:p.UV,step:f64,value:f64)->List<Move> {
    let h=field.grid.stride*0.2f64;
    let dx=time(field,pt.x+h,pt.y)-time(field,pt.x-h,pt.y);
    let dz=time(field,pt.x,pt.y+h)-time(field,pt.x,pt.y-h);
    let size=js.hypot(dx,dz);
    if !is_finite(size) || size<=1e-8f64 {return [];}
    let q=p.uv(pt.x-step*dx/size,pt.y-step*dz/size);
    if f.contained(field.grid,q) && time(field,q.x,q.y)<value-1e-8f64 {return [move(q)];}
    return [];
}
fn parent(field:View,id:u32,pt:p.UV)->List<Move> {
    if id>=field.grid.count || distance(f.pointAt(field.grid,id),pt)>1e-8f64 {return [];}
    let link=field.parent;
    if link.source>=length(field.pins) {return [];}
    if link.previous>=field.grid.count {return [pin(p.get(field.pins,link.source),link.source)];}
    return [move(f.pointAt(field.grid,link.previous))];
}
fn neighbors(field:View,x:f64,z:f64,pt:p.UV,value:f64)->List<Move> {
    let g=field.grid;
    var options:Buffer<Move>=Buffer.empty();
    for j in [z-1f64,z,z+1f64] {
        for k in [x-1f64,x,x+1f64] {
            let id=f.indexAt(g,k,j);
            let d=field.values.at_or(f.local(field.window,k,j),js.infinity());
            if id<g.count && d<value-1e-8f64 {
                let q=f.pointAt(g,id);
                if distance(q,pt)>1e-8f64 {options=options.push(Move{target:q,source:256,value:d,immediate:false});}
            }
        }
    }
    return options.freeze();
}
fn choices(field:View,pt:p.UV,step:f64,value:f64)->List<Move> {
    let at=f.around(field.grid,pt);
    let x=number.round(at.x);
    let z=number.round(at.y);
    let direct=closePins(field.pins,pt,step);
    let descent=gradient(field,pt,step,value);
    let prior=parent(field,f.indexAt(field.grid,x,z),pt);
    return direct.concat(descent).concat(prior).concat(neighbors(field,x,z,pt,value));
}
record Run {
    path:List<p.UV>,offers:List<Move>,current:Move,best:Option<Move>,priority:f64,
    tick:u32,count:u32,pt:p.UV,status:String,source:u32,
}
fn stop(path:List<p.UV>,status:String,source:u32)->Run {
    return Run{path:path,offers:[],current:move(last(path)),best:None,priority:0f64,
        tick:0,count:0,pt:last(path),status:status,source:source};
}
fn request(g:f.Grid,s:Run,offers:List<Move>)->Run {
    let q=offers.at_or(0,move(s.pt));
    let from=last(s.path);
    return Run{..s,current:q,offers:offers.drop(1),pt:from,tick:0,count:travel.segmentCount(g,from,q.target)};
}
fn begin(field:View,path:List<p.UV>,o:Options)->Run {
    if length(path)>o.maxSteps {return stop(path,"budget",256);}
    let q=last(path);
    let value=time(field,q.x,q.y);
    let offers=choices(field,q,o.step,value);
    if length(offers)==0 {return stop(path,"unreachable",256);}
    let s=Run{..stop(path,"",256),priority:value};
    return request(field.grid,s,offers);
}
fn selectMove(path:List<p.UV>,choice:Move)->Run {
    if choice.source==256 {return stop(path.concat([choice.target]),"next",256);}
    let n=length(path);
    let prefix=if distance(last(path),choice.target)>1e-8f64 {path} else {path.take(n-1)};
    return stop(prefix.concat([choice.target]),if length(prefix)==0 {"at-source"} else {"ok"},choice.source);
}
fn advance(g:f.Grid,s:Run,clear:Bool)->Run {
    if clear && s.current.immediate {return selectMove(s.path,s.current);}
    let best:Option<Move>=if clear {Some(s.current)} else {s.best};
    let priority=if clear {s.current.value} else {s.priority};
    let rest=s.offers.filter(fn(q)=>q.immediate || q.value<priority-1e-8f64);
    if length(rest)>0 {return request(g,Run{..s,best:best,priority:priority},rest);}
    if best==None {return stop(s.path,"unreachable",256);}
    return selectMove(s.path,best.fold(fn(q)=>q,fn(u)=>s.current));
}
fn observe(g:f.Grid,s:Run,speed:f64)->Run {
    if !travel.validRate(speed) {return stop(s.path,"invalid",256);}
    if speed>0f64 && s.tick<s.count {
        let t=f64_from_u32(s.tick+1)/f64_from_u32(s.count);
        return Run{..s,tick:s.tick+1,pt:travel.lerp(last(s.path),s.current.target,t)};
    }
    return advance(g,s,speed>0f64);
}
record Walker {data:Storage,run:Run,}
fn planStep(g:f.Grid,pins:List<p.UV>,o:Options,path:List<p.UV>,data:Storage)->Walker {
    let local=window(g,pins,last(path),data);
    return Walker{data:local.storage,run:begin(local.view,path,o)};
}
fn tick(g:f.Grid,pins:List<p.UV>,o:Options,value:f64,w:Walker)->Walker {
    let result=observe(g,w.run,value);
    if result.status=="next" {return planStep(g,pins,o,result.path,w.data);}
    return Walker{data:w.data,run:result};
}
fn startRun(field:f.Field,q:p.UV,o:Options,value:f64)->Walker {
    let empty=Storage{values:Buffer.empty(),parents:Buffer.empty()};
    if !valid(field.grid,q,o) {return Walker{data:empty,run:stop([q],"arguments",256)};}
    if !travel.validRate(value) {return Walker{data:empty,run:stop([q],"invalid",256)};}
    if value<=0f64 {return Walker{data:empty,run:stop([q],"blocked",256)};}
    return planStep(field.grid,field.pins,o,[q],storeField(field));
}
fn finish(field:f.Field,s:Run,heights:List<f64>)->Result<Outcome,String> {
    if s.status=="arguments" {return Err("Travel-time tracing needs a bounded pin, positive step and height sampler");}
    if s.status=="invalid" {return Err(travel.issue());}
    let empty=Outcome{status:s.status,point:None,source:None,route:None,tracedTime:None};
    if s.status!="ok" && s.status!="at-source" {return Ok(empty);}
    if !foldl(heights,true,fn(y)=>fn(ok)=>ok && is_finite(y)) {return Err("Travel-time route heights must be finite");}
    let points=s.path.map_indexed(fn(i)=>fn(q)=>v.point(q.x,heights.at_or(i,0f64),q.y));
    if s.status=="at-source" {return Ok(Outcome{..empty,point:Some(points.at_or(0,v.zero())),source:Some(s.source)});}
    let route=r.polyline(points,r.upward());
    if route.error!=0 {return Err("Route segments need distinct points and finite length");}
    let pt=p.get(s.path,0);
    return Ok(Outcome{..empty,route:Some(route),source:Some(s.source),tracedTime:Some(f.time(field,pt.x,pt.y))});
}
fn successful(s:Run)->List<p.UV> {return if s.status=="ok" || s.status=="at-source" {s.path} else {[]};}
pub fn trace(field:f.Field,start:p.UV,o:Options,speed:fn(f64,f64)->f64,height:fn(f64,f64)->f64)->Result<Outcome,String> {
    let initial=startRun(field,start,o,speed(start.x,start.y));
    // Each step tries at most the direct pins, gradient, parent, and
    // nine neighboring cells. Each lies within two lattice intervals.
    let limit0=if o.maxSteps<=4095 {o.maxSteps*(length(field.pins)+11)*10} else {0};
    let g=field.grid;
    let pins=field.pins;
    let result=repeat_until(limit0,initial,fn(s)=>s.run.status!="",
        fn(i)=>fn(s)=>tick(g,pins,o,speed(s.run.pt.x,s.run.pt.y),s)).run;
    return finish(field,result,successful(result).map(fn(pt)=>height(pt.x,pt.y)));
}
