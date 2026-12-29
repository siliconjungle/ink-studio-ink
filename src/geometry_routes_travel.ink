module Studio.GeometryRoutesTravel;
import "geometry_routes_march.ink" as f;
import "geometry_profile.ink" as p;
import "geometry_plans.ink" as plan;
import "geometry_math.ink" as m;
import "js_math.ink" as js;

// A speed at a node alone is insufficient. Check each incident span
// at quarter-cell spacing, including exact, possibly off-grid pins.
fn validRate(value:f64)->Bool {
    return is_finite(value) && value<=1e8f64 && (value<=0f64 || value>=1e-8f64);
}
fn issue()->String {return "Fast marching speed must be finite and within its positive range";}
fn disconnected()->String {return "Fast marching source could not connect to a passable lattice point";}
fn outside()->String {return "Fast marching sources need passable positions within the grid";}
fn rate(pt:p.UV,speed:fn(f64,f64)->f64)->f64 {return speed(pt.x,pt.y);}
fn lerp(a:p.UV,b:p.UV,t:f64)->p.UV {return p.uv(a.x+(b.x-a.x)*t,a.y+(b.y-a.y)*t);}
fn segmentCount(g:f.Grid,a:p.UV,b:p.UV)->u32 {
    let dx=m.abs(b.x-a.x)/g.spacing.x;
    let dz=m.abs(b.y-a.y)/g.spacing.y;
    return m.unsigned(js.max(1f64,ceil(4f64*js.max(dx,dz))));
}
record Task {kind:String,id:u32,source:u32,a:p.UV,b:p.UV,}
fn connection(g:f.Grid,id:u32,from:p.UV,kind:String,source:u32)->Task {
    return Task{kind:kind,id:id,source:source,a:from,b:f.pointAt(g,id)};
}
fn corners(g:f.Grid,q:p.UV)->List<u32> {
    let at=f.around(g,q);
    let x0=floor(at.x);
    let z0=floor(at.y);
    let x1=ceil(at.x);
    let z1=ceil(at.y);
    var ids:Buffer<u32>=Buffer.empty();
    for z in [z0,z0+1f64] {
        for x in [x0,x0+1f64] {
            let id=f.indexAt(g,x,z);
            if x<=x1 && z<=z1 && id<g.count {ids=ids.push(id);}
        }
    }
    return ids.freeze();
}
record Schedule {work:f.Work,tasks:List<Task>,issue:String,}
fn schedule(g:f.Grid,pins:List<p.UV>,rates:List<f64>,uniform:Bool)->Schedule {
    var nodes:Buffer<f.Cell>=Buffer.empty();
    var ok:Bool=true;
    for value in rates {
        ok=ok && validRate(value);
        nodes=nodes.push(f.cell(value,uniform));
    }
    var todo:Buffer<Task>=Buffer.empty();
    if !uniform {
        for id in p.indices(g.count) {
            if nodes.at_or(id,f.cell(0f64,false)).rate>0f64 {
                let n=f.neighbors(g,id);
                let q=f.pointAt(g,id);
                if nodes.at_or(n.right,f.cell(0f64,false)).rate>0f64 {todo=todo.push(connection(g,n.right,q,"x",id));}
                if nodes.at_or(n.front,f.cell(0f64,false)).rate>0f64 {todo=todo.push(connection(g,n.front,q,"z",id));}
            }
        }
    }
    var index:u32=0;
    for pin in pins {
        todo=todo.push(Task{kind:"pin",id:0,source:index,a:pin,b:pin});
        for id in corners(g,pin) {
            if nodes.at_or(id,f.cell(0f64,false)).rate>0f64 {todo=todo.push(connection(g,id,pin,"seed",index));}
        }
        index=index+1;
    }
    return Schedule{work:f.initial(nodes),tasks:todo.freeze(),issue:if ok {""} else {issue()}};
}
record Survey {work:f.Work,exact:f64,connected:Bool,issue:String,}
fn open(w:f.Work,id:u32,x:Bool)->f.Work {
    let current=w.nodes.at_or(id,f.cell(0f64,false));
    let next=if x {f.Cell{..current,openX:true}} else {f.Cell{..current,openZ:true}};
    return f.Work{..w,nodes:w.nodes.set(id,next)};
}
fn seed(g:f.Grid,w:f.Work,task:Task,exact:f64)->f.Work {
    let rate0=w.nodes.at_or(task.id,f.cell(0f64,false)).rate;
    let cost=2f64*plan.size(plan.sub(task.b,task.a))/(exact+rate0);
    return f.offer(w,task.id,cost,task.source,g.count);
}
fn observe(g:f.Grid,task:Task,sample:f64,s:Survey)->Survey {
    if s.issue!="" {return s;}
    if task.kind=="pin" && !s.connected {return Survey{..s,issue:disconnected()};}
    if !validRate(sample) {return Survey{..s,issue:issue()};}
    if task.kind=="pin" {
        let error=if f.contained(g,task.a) && sample>0f64 {""} else {outside()};
        return Survey{..s,connected:false,exact:sample,issue:error};
    }
    if sample<=0f64 {return s;}
    if task.kind=="seed" {
        let w=seed(g,s.work,task,s.exact);
        return Survey{work:w,exact:s.exact,connected:true,issue:""};
    }
    let w=open(s.work,task.source,task.kind=="x");
    return Survey{work:w,exact:s.exact,connected:s.connected,issue:""};
}
// Keep the callback outside the march and stop probing an edge on
// its first nonpositive sample, including interior quarter-cell cuts.
record Scan {tasks:Buffer<Task>,current:Task,id:u32,tick:u32,last:u32,pt:p.UV,survey:Survey,done:Bool,}
fn begin(g:f.Grid,tasks:Buffer<Task>,id:u32,s:Survey,previous:Task)->Scan {
    let task=tasks.at_or(id,previous);
    let last=if task.kind=="pin" {0} else {segmentCount(g,task.a,task.b)};
    let done=id==tasks.len() || s.issue!="";
    return Scan{tasks:tasks,current:task,id:id,tick:0,last:last,pt:task.a,survey:s,done:done};
}
fn scanner(g:f.Grid,request:Schedule)->Scan {
    var tasks:Buffer<Task>=Buffer.empty();
    for q in request.tasks {tasks=tasks.push(q);}
    let initial=start(request.work,request.issue);
    let blank=Task{kind:"pin",id:0,source:0,a:g.origin,b:g.origin};
    return begin(g,tasks,0,initial,blank);
}
fn sample(g:f.Grid,value:f64,s:Scan)->Scan {
    if s.tick<s.last && value>0f64 && validRate(value) {
        let t=f64_from_u32(s.tick+1)/f64_from_u32(s.last);
        return Scan{..s,tick:s.tick+1,pt:lerp(s.current.a,s.current.b,t)};
    }
    let survey=observe(g,s.current,value,s.survey);
    return begin(g,s.tasks,s.id+1,survey,s.current);
}
fn start(w:f.Work,error:String)->Survey {return Survey{work:w,exact:0f64,connected:true,issue:error};}
fn finish(g:f.Grid,pins:List<p.UV>,s:Survey)->Result<f.Field,String> {
    if s.issue!="" {return Err(s.issue);}
    if !s.connected {return Err(disconnected());}
    return Ok(f.march(g,pins,s.work));
}
pub fn uniform(pins:List<p.UV>,o:f.Options)->Result<f.Field,String> {
    let grid=f.dimensions(pins,o)?;
    let request=schedule(grid,pins,buffer_fill(grid.count,1f64).freeze(),true);
    let initial=start(request.work,request.issue);
    return finish(grid,pins,foldl(request.tasks,initial,fn(q)=>fn(s)=>observe(grid,q,1f64,s)));
}
pub fn travelTime(pins:List<p.UV>,o:f.Options,speed:fn(f64,f64)->f64)->Result<f.Field,String> {
    let grid=f.dimensions(pins,o)?;
    let rates=p.indices(grid.count).map(fn(i)=>rate(f.pointAt(grid,i),speed));
    let request=schedule(grid,pins,rates,false);
    let scan=repeat_until(length(request.tasks)*10,scanner(grid,request),fn(s)=>s.done,
        fn(i)=>fn(s)=>sample(grid,speed(s.pt.x,s.pt.y),s));
    return finish(grid,pins,scan.survey);
}
