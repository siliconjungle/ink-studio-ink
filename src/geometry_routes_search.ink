module Studio.GeometryRoutesSearch;
import "geometry_routes_sampler.ink" as s;
import "geometry_math.ink" as m;
import "geometry_spatial.ink" as box;
import "geometry_profile.ink" as poly;
import "portfield_graph.ink" as heap;
import "js_number.ink" as number;
import "js_math.ink" as js;
import "rig.ink" as v;

// p32-terrain-routes. Each grid point has eight distinct arrival
// bearings and a ninth state reached directly from the start pin.
record Options {bounds:box.Box,cell:f64,limits:s.Limits,turnCost:f64,lookAhead:u32,maxCells:u32,maxVisits:u32,}
record Grid {start:v.Point,end:v.Point,o:Options,nx:u32,nz:u32,dx:f64,dz:f64,count:f64,source:u32,target:u32,}
record World {grid:Grid,points:List<v.Point>,bearings:List<f64>,}
fn within(p:v.Point)->Bool {return m.abs(p.x)<=1e6f64 && m.abs(p.y)<=1e6f64 && m.abs(p.z)<=1e6f64;}
fn pin(p:v.Point,b:box.Box)->Bool {
    return within(p) && p.x>=b.min.x && p.x<=b.max.x && p.z>=b.min.z && p.z<=b.max.z;
}
fn allowed(o:Options)->Bool {
    return within(o.bounds.min) && within(o.bounds.max) && o.bounds.min.x<o.bounds.max.x && o.bounds.min.z<o.bounds.max.z &&
        is_finite(o.cell) && o.cell>1e-8f64 && s.valid(o.limits) && o.limits.maxSamples<=30000000 &&
        is_finite(o.turnCost) && o.turnCost>=0f64 && o.maxCells>=1 && o.maxCells<=250000 &&
        o.maxVisits>=1 && o.maxVisits<=2250000 && o.lookAhead<=128;
}
fn dimensions(start:v.Point,end:v.Point,o:Options)->Result<Grid,String> {
    if !allowed(o) || !pin(start,o.bounds) || !pin(end,o.bounds) || s.horizontal(start,end)<=1e-8f64 {
        return Err("Invalid terrain route pins, bounds, callbacks or search limits");
    }
    let x=o.bounds.max.x-o.bounds.min.x;
    let z=o.bounds.max.z-o.bounds.min.z;
    let nx=ceil(x/o.cell)+1f64;
    let nz=ceil(z/o.cell)+1f64;
    let count=nx*nz;
    let source=if count>f64_from_u32(o.maxCells) {0} else {9*m.unsigned(count)};
    return Ok(Grid{start:start,end:end,o:o,nx:m.unsigned(nx),nz:m.unsigned(nz),dx:x/(nx-1f64),dz:z/(nz-1f64),
        count:count,source:source,target:source+1});
}
fn coordinate(g:Grid,id:u32)->v.Point {
    let i=rem_or(id,g.nx,0);
    let j=quot_or(id,g.nx,0);
    let x=if i+1==g.nx {g.o.bounds.max.x} else {g.o.bounds.min.x+f64_from_u32(i)*g.dx};
    let z=if j+1==g.nz {g.o.bounds.max.z} else {g.o.bounds.min.z+f64_from_u32(j)*g.dz};
    return v.point(x,0f64,z);
}
fn bearing(i:u32,g:Grid)->f64 {
    let x=if i==2 || i==6 {0f64} else {if i>=3 && i<=5 {-g.dx} else {g.dx}};
    let z=if i==0 || i==4 {0f64} else {if i>=1 && i<=3 {g.dz} else {-g.dz}};
    return js.atan2(z,x);
}
fn world(g:Grid,heights:List<f64>)->World {
    var points:Buffer<v.Point>=Buffer.empty();
    var i:u32=0;
    for y in heights {
        let p=coordinate(g,i);
        points=points.push(v.point(p.x,y,p.z));
        i=i+1;
    }
    return World{grid:g,points:points.freeze(),bearings:poly.indices(8).map(fn(d)=>bearing(d,g))};
}
fn at(w:World,id:u32)->v.Point {
    if id==w.grid.source {return w.grid.start;}
    if id==w.grid.target {return w.grid.end;}
    return w.points.at_or(quot_or(id,9,0),v.zero());
}
fn heading(a:v.Point,b:v.Point)->Option<f64> {
    return if s.horizontal(a,b)>1e-8f64 {Some(js.atan2(b.z-a.z,b.x-a.x))} else {None};
}
fn turn(a:Option<f64>,b:Option<f64>,weight:f64)->f64 {
    if a==None || b==None || weight==0f64 {return 0f64;}
    let diff=m.abs(a.fold(fn(x)=>x,fn(e)=>0f64)-b.fold(fn(x)=>x,fn(e)=>0f64));
    return weight*js.min(diff,6.283185307179586f64-diff);
}
fn near(g:Grid,p:v.Point)->List<u32> {
    let x=m.unsigned(number.round((p.x-g.o.bounds.min.x)/g.dx));
    let z=m.unsigned(number.round((p.z-g.o.bounds.min.z)/g.dz));
    var cells:Buffer<u32>=Buffer.empty();
    for b in 0..3 {
        for a in 0..3 {
            if x+a>0 && x+a<=g.nx && z+b>0 && z+b<=g.nz {cells=cells.push((z+b-1)*g.nx+(x+a-1));}
        }
    }
    return cells.freeze();
}
// A cache entry addresses one directed grid edge. The reverse slot gets
// the same integral. Pin edges have no slot and are sampled independently.
record Link {a:v.Point,b:v.Point,id:u32,penalty:f64,slot:u32,back:u32,weight:f64,goal:Bool,}
fn link(a:v.Point,b:v.Point,id:u32)->Link {
    return Link{a:a,b:b,id:id,penalty:0f64,slot:0,back:0,weight:js.nan(),goal:false};
}
fn endpoints(w:World,start:Bool)->List<Link> {
    let g=w.grid;
    let point=if start {g.start} else {g.end};
    let cells=near(g,point);
    if !start {return cells.map(fn(i)=>Link{..link(w.points.at_or(i,v.zero()),g.end,i),goal:true});}
    let direct=if s.horizontal(g.start,g.end)<=2f64*js.hypot(g.dx,g.dz) {[link(g.start,g.end,g.target)]} else {[]};
    return direct.concat(cells.map(fn(i)=>link(g.start,w.points.at_or(i,v.zero()),i*9+8)));
}
fn neighbor(g:Grid,index:u32,dir:u32)->Option<u32> {
    let x=rem_or(index,g.nx,0)+1;
    let z=quot_or(index,g.nx,0)+1;
    let i=if dir==2 || dir==6 {x} else {if dir>=3 && dir<=5 {x-1} else {x+1}};
    let j=if dir==0 || dir==4 {z} else {if dir>=1 && dir<=3 {z+1} else {z-1}};
    if i==0 || j==0 || i>g.nx || j>g.nz {return None;}
    return Some((j-1)*g.nx+i-1);
}
record Source {point:v.Point,index:u32,angle:Option<f64>,}
fn outgoing(w:World,origin:Source,dir:u32,other:u32)->Link {
    let angle:Option<f64>=Some(w.bearings.at_or(dir,0f64));
    let penalty=turn(origin.angle,angle,w.grid.o.turnCost);
    let slot=1+origin.index*8+dir;
    let back=1+other*8+rem_or(dir+4,8,0);
    return Link{a:origin.point,b:w.points.at_or(other,v.zero()),id:other*9+dir,slot:slot,back:back,
        penalty:penalty,weight:js.nan(),goal:false};
}
fn finish(w:World,origin:Source,cost:f64)->List<Link> {
    if is_nan(cost) {return [];}
    let penalty=turn(origin.angle,heading(origin.point,w.grid.end),w.grid.o.turnCost);
    return [Link{..link(origin.point,w.grid.end,w.grid.target),weight:cost,penalty:penalty}];
}
fn neighbors(w:World,id:u32,goal:f64)->List<Link> {
    let g=w.grid;
    if id==g.source {return endpoints(w,true);}
    let origin=at(w,id);
    let prior=rem_or(id,9,0);
    let angle=if prior==8 {heading(g.start,origin)} else {Some(w.bearings.at_or(prior,0f64))};
    let from=Source{point:origin,index:quot_or(id,9,0),angle:angle};
    var rows:List<Link>=finish(w,from,goal);
    for d in 0..8 {
        let cell=neighbor(g,from.index,d);
        if cell!=None {rows=rows.concat([outgoing(w,from,d,cell.fold(fn(x)=>x,fn(e)=>0))]);}
    }
    return rows;
}
record Visit {cost:f64,priority:f64,parent:u32,closed:Bool,}
record Search {
    open:heap.Heap,visits:u32,nodes:Buffer<Visit>,cache:Map<u32,f64>,goals:Map<u32,f64>,
    parent:u32,base:f64,pending:List<Link>,status:String,
}
fn unknown()->Visit {return Visit{cost:js.infinity(),priority:js.infinity(),parent:0,closed:false};}
fn enqueue(w:World,q:Search,id:u32,cost:f64)->Search {
    if cost>=q.nodes.at_or(id,unknown()).cost {return q;}
    let priority=cost+s.horizontal(at(w,id),w.grid.end);
    let visit=Visit{cost:cost,priority:priority,parent:q.parent,closed:false};
    let open=heap.push(q.open,heap.Edge{cost:priority,cell:id});
    return Search{..q,open:open,nodes:q.nodes.set(id,visit)};
}
fn start(w:World)->Search {
    let state=Search{open:heap.Heap{items:Buffer.empty(),size:0,capacity:0},visits:0,nodes:buffer_fill(w.grid.target+1,unknown()),cache:Map.empty(),
        goals:Map.empty(),parent:w.grid.source,base:0f64,pending:endpoints(w,false),status:""};
    return enqueue(w,state,w.grid.source,0f64);
}
fn take(w:World,q:Search,edge:Link,cost:f64)->Search {
    let next=Search{..q,pending:q.pending.drop(1)};
    if edge.goal {return Search{..next,goals:next.goals.set(edge.id,cost)};}
    let cache=if edge.slot>0 && is_nan(edge.weight) {next.cache.set(edge.slot,cost).set(edge.back,cost)} else {next.cache};
    let value=next.base+cost+edge.penalty;
    return enqueue(w,Search{..next,cache:cache},edge.id,value);
}
fn visit(w:World,q:Search)->Search {
    if q.open.size==0 {return Search{..q,status:"unreachable"};}
    let head=q.open.items.at_or(0,heap.zero());
    let node=q.nodes.at_or(head.cell,unknown());
    let rest=Search{..q,open:heap.pop(q.open)};
    if head.cost!=node.priority || node.closed {return rest;}
    if head.cell==w.grid.target {return Search{..rest,status:"ok"};}
    if rest.visits>=w.grid.o.maxVisits {return Search{..rest,status:"visits"};}
    let links=neighbors(w,head.cell,rest.goals.get_or(quot_or(head.cell,9,0),js.nan()));
    return Search{..rest,visits:rest.visits+1,nodes:rest.nodes.set(head.cell,Visit{..node,closed:true}),
        parent:head.cell,base:node.cost,pending:links};
}
record Backtrack {id:u32,points:Buffer<v.Point>,done:Bool,}
fn previous(w:World,parents:List<Visit>,s0:Backtrack)->Backtrack {
    let p=at(w,s0.id);
    let last=s0.points.len();
    let done=s0.id==w.grid.source;
    var points:Buffer<v.Point>=s0.points;
    if last==0 || s.horizontal(points.at_or(last-1,v.zero()),p)>1e-8f64 {points=points.push(p);}
    else {if done {points=points.set(last-1,p);}}
    return Backtrack{id:parents.at_or(s0.id,unknown()).parent,points:points,done:done};
}
fn trace(w:World,parents:List<Visit>)->List<v.Point> {
    let start=Backtrack{id:w.grid.target,points:Buffer.empty(),done:false};
    let state=repeat_until(w.grid.target+1,start,fn(row)=>row.done,fn(i)=>fn(row)=>previous(w,parents,row));
    let n=state.points.len();
    let points=state.points.freeze();
    return poly.indices(n).map(fn(i)=>points.at_or(n-1-i,v.zero()));
}
fn noLink()->Link {return link(v.zero(),v.zero(),0);}
fn advance(w:World,q:Search)->Search {
    if length(q.pending)==0 {return visit(w,q);}
    let first=q.pending.at_or(0,noLink());
    let weight=if first.slot==0 {first.weight} else {q.cache.get_or(first.slot,js.nan())};
    if is_nan(weight) {return Search{..q,status:"edge"};}
    return take(w,q,Link{..first,weight:weight},weight);
}
fn request(w:World,q:Search)->Search {
    // Up to nine relaxations and one heap pop per accepted node, plus
    // a stale pop for each successful relaxation.
    return repeat_until(w.grid.o.maxVisits*20+40,q,fn(a)=>a.status!="",fn(i)=>fn(a)=>advance(w,a));
}
