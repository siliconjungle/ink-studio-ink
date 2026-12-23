module StudioLattice;
import "noise.ink" as noise;
import "js_number.ink" as js;
import "js_math.ink" as m;
import "portcurve_neural.ink" as hashes;

record Grid {width:u32,height:u32,walkers:u32,lifetime:u32,target:u32,launch:f64,escape:f64,stick:f64,maxChecks:u32,}
record Node {x:u32,z:u32,parent:f64,}
record Center {x:f64,z:f64,}
record State {roll:u32,i:u32,age:u32,walkers:u32,checks:u32,span:f64,total:u32,}
record Step {state:State,cell:u32,parent:u32,}
record Run {nodes:List<Node>,cells:List<u32>,status:u32,checks:u32,walkers:u32,}

fn bump(a:u32)->u32 {return a+1831565813;}
fn random(a:u32)->f64 {return noise.fraction(noise.random_word(a-1831565813,0));}
pub fn seed(units:List<u32>,value:f64)->u32 {
    let h=hashes.signature(units,js.uint32(value));
    return if h==0 {1} else {h};
}
fn location(i:u32,g:Grid,parent:f64)->Node {
    return Node{x:rem_or(i,g.width,0),z:quot_or(i,g.width,0),parent:parent};
}
fn center(seeds:List<u32>,g:Grid)->Center {
    let n=f64_from_u32(length(seeds));
    var x:f64=0f64;
    var z:f64=0f64;
    for i in seeds {
        let p=location(i,g,-1f64);
        x=x+f64_from_u32(p.x)/n;
        z=z+f64_from_u32(p.z)/n;
    }
    return Center{x:x,z:z};
}
fn distance(i:u32,g:Grid,c:Center)->f64 {
    let p=location(i,g,-1f64);
    return m.hypot_all([f64_from_u32(p.x)-c.x,f64_from_u32(p.z)-c.z]);
}
fn init(g:Grid,seeds:List<u32>,c:Center,roll:u32)->State {
    var span:f64=0f64;
    for i in seeds {span=m.max(span,distance(i,g,c));}
    return State{roll:roll,i:0,age:0,walkers:0,checks:0,span:span,total:length(seeds)};
}
fn clamp(value:f64,n:u32)->u32 {return js.uint32(m.max(0f64,m.min(f64_from_u32(n-1),js.round(value))));}
fn launch(s:State,g:Grid,c:Center)->State {
    if s.age>0 {return s;}
    let roll=bump(s.roll);
    let angle=random(roll)*3.141592653589793f64*2f64;
    let radius=s.span+g.launch;
    let x=clamp(c.x+radius*m.cos(angle),g.width);
    let z=clamp(c.z+radius*m.sin(angle),g.height);
    return State{roll:roll,i:z*g.width+x,age:0,walkers:s.walkers+1,checks:s.checks,span:s.span,total:s.total};
}
fn running(s:State,g:Grid)->Bool {return s.total<g.target && (s.age>0 || s.walkers<g.walkers);}
fn neighbor(i:u32,g:Grid,k:u32)->u32 {
    let end=g.width*g.height;
    if k==0 {return if rem_or(i,g.width,0)+1<g.width {i+1} else {end};}
    if k==1 {return if rem_or(i,g.width,0)>0 {i-1} else {end};}
    if k==2 {return if i+g.width<end {i+g.width} else {end};}
    return if i>=g.width {i-g.width} else {end};
}
fn first(a:u32,b:u32,c:u32,d:u32)->u32 {
    if a!=0 {return a;}
    if b!=0 {return b;}
    return if c!=0 {c} else {d};
}
fn attempt(s:State,g:Grid,c:Center,free:Bool,parent:u32)->Step {
    let d=distance(s.i,g,c);
    let valid=free && d<=s.span+g.escape;
    let roll=if valid && parent>0 {bump(s.roll)} else {s.roll};
    let stick=valid && parent>0 && random(roll)<g.stick;
    let move=valid && !stick;
    let next=State{roll:if move {bump(roll)} else {roll},i:s.i,age:if move && s.age+1<g.lifetime {s.age+1} else {0},
        walkers:s.walkers,checks:s.checks+1,span:if stick {m.max(s.span,d)} else {s.span},
        total:if stick {s.total+1} else {s.total}};
    return Step{state:next,cell:s.i,parent:if stick {parent} else {0}};
}
fn advance(s:State,next:u32)->State {
    return State{roll:s.roll,i:next,age:s.age,walkers:s.walkers,checks:s.checks,span:s.span,total:s.total};
}
fn initialCells(n:u32,seeds:List<u32>)->Buffer<u32> {
    var data:Buffer<u32>=buffer_fill(n,0);
    var id:u32=0;
    for i in seeds {id=id+1;data=data.set(i,id);}
    return data;
}
fn initialNodes(seeds:List<u32>,g:Grid)->Buffer<Node> {
    var data:Buffer<Node>=Buffer.empty();
    for i in seeds {data=data.push(location(i,g,-1f64));}
    return data;
}
fn result(s:State,g:Grid,nodes:List<Node>,cells:List<u32>)->Run {
    let budget=running(s,g);
    let walkers=if budget && s.age==0 {s.walkers+1} else {s.walkers};
    let status=js.uint32(if budget {1f64} else {if s.total<g.target {2f64} else {0f64}});
    return Run{nodes:nodes,cells:cells,status:status,checks:s.checks,walkers:walkers};
}
fn batches(limit:u32)->List<u32> {return buffer_fill(quot_or(limit+511,512,0),0).freeze().map_indexed(fn(i)=>fn(v)=>i);}
fn chunk(state:State,g:Grid)->List<u32> {
    if !running(state,g) {return [];}
    let size=if g.maxChecks-state.checks>512 {512} else {g.maxChecks-state.checks};
    return buffer_fill(size,0).freeze().map_indexed(fn(i)=>fn(x)=>i);
}
fn destination(s:State,g:Grid)->u32 {
    return if s.age==0 {s.i} else {neighbor(s.i,g,js.uint32(random(s.roll)*4f64))};
}
fn accepted(allowed:List<u32>,i:u32,value:u32)->Bool {return allowed.at_or(i,0)!=0 && value==0;}
fn append(nodes:Buffer<Node>,step:Step,g:Grid)->Buffer<Node> {
    return if step.parent>0 {nodes.push(location(step.cell,g,f64_from_u32(step.parent-1)))} else {nodes};
}
fn write(cells:Buffer<u32>,step:Step)->Buffer<u32> {
    return if step.parent>0 {cells.set(step.cell,step.state.total)} else {cells};
}
fn finish(s:State,allowed:List<u32>,next:u32,value:u32)->State {
    return if accepted(allowed,next,value) {advance(s,next)} else {s};
}
pub fn aggregate(g:Grid,seeds:List<u32>,allowed:List<u32>,roll:u32)->Run {
    let c=center(seeds,g);
    var cells:Buffer<u32>=initialCells(length(allowed),seeds);
    var nodes:Buffer<Node>=initialNodes(seeds,g);
    var state:State=init(g,seeds,c,roll);
    for batch in batches(g.maxChecks) {
        for tick in chunk(state,g) {
            if running(state,g) {
                let s=launch(state,g,c);
                let parent=first(cells.at_or(neighbor(s.i,g,0),0),cells.at_or(neighbor(s.i,g,1),0),cells.at_or(neighbor(s.i,g,2),0),cells.at_or(neighbor(s.i,g,3),0));
                let step=attempt(s,g,c,accepted(allowed,s.i,cells.at_or(s.i,0)),parent);
                cells=write(cells,step);
                nodes=append(nodes,step,g);
                let next=destination(step.state,g);
                state=finish(step.state,allowed,next,cells.at_or(next,0));
            }
        }
    }
    return result(state,g,nodes.freeze(),cells.freeze());
}
