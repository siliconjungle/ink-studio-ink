module Studio.GeometryRoutesMarch;
import "geometry_routes_hull.ink" as hull;
import "geometry_profile.ink" as p;
import "geometry_plans.ink" as plan;
import "geometry_math.ink" as m;
import "portcurve_transport.ink" as stencil;
import "portfield_graph.ink" as heap;
import "js_math.ink" as js;
import "rig.ink" as v;

// Fast marching on a rectangular lattice. Each accepted cell updates
// only its four neighbors. A blocked grid edge cannot enter the stencil.
record Options {bounds:p.Span,cell:f64,maxCells:u32,}
record Grid {origin:p.UV,end:p.UV,spacing:p.UV,columns:u32,rows:u32,count:u32,stride:f64,}
record Parent {source:u32,previous:u32,}
record Field {grid:Grid,pins:List<p.UV>,values:List<f64>,parents:List<Parent>,accepted:u32,}
pub fn defaults(bounds:p.Span)->Options {return Options{bounds:bounds,cell:0.5f64,maxCells:80000};}
fn dimensions(pins:List<p.UV>,o:Options)->Result<Grid,String> {
    let lo=o.bounds.lo;
    let hi=o.bounds.hi;
    let size=plan.sub(hi,lo);
    if !hull.valid(lo) || !hull.valid(hi) || size.x<=1e-8f64 || size.y<=1e-8f64 || !hull.ring(pins,1,256) ||
        !is_finite(o.cell) || o.cell<1e-5f64 || o.maxCells<1 || o.maxCells>250000 {
        return Err("Fast marching needs bounded XZ coordinates, seeds, speed, and a cell budget");
    }
    let nx=ceil(size.x/o.cell)+1f64;
    let nz=ceil(size.y/o.cell)+1f64;
    if nx*nz>f64_from_u32(o.maxCells) {return Err("Fast marching exceeds its cell budget");}
    let delta=p.uv(size.x/(nx-1f64),size.y/(nz-1f64));
    return Ok(Grid{origin:lo,end:hi,spacing:delta,columns:m.unsigned(nx),rows:m.unsigned(nz),
        count:m.unsigned(nx*nz),stride:js.min(delta.x,delta.y)});
}
fn pointAt(g:Grid,id:u32)->p.UV {
    let x=rem_or(id,g.columns,0);
    let z=quot_or(id,g.columns,0);
    return p.uv(if x+1==g.columns {g.end.x} else {g.origin.x+f64_from_u32(x)*g.spacing.x},
        if z+1==g.rows {g.end.y} else {g.origin.y+f64_from_u32(z)*g.spacing.y});
}
fn indexAt(g:Grid,x:f64,z:f64)->u32 {
    if x<0f64 || z<0f64 || x>=f64_from_u32(g.columns) || z>=f64_from_u32(g.rows) {return g.count;}
    return m.unsigned(z)*g.columns+m.unsigned(x);
}
fn contained(g:Grid,q:p.UV)->Bool {
    return q.x>=g.origin.x-1e-8f64 && q.x<=g.end.x+1e-8f64 && q.y>=g.origin.y-1e-8f64 && q.y<=g.end.y+1e-8f64;
}
fn around(g:Grid,q:p.UV)->p.UV {
    return p.uv((q.x-g.origin.x)/g.spacing.x,(q.y-g.origin.y)/g.spacing.y);
}
record Neighbors {left:u32,right:u32,back:u32,front:u32,}
fn neighbors(g:Grid,i:u32)->Neighbors {
    let x=rem_or(i,g.columns,0);
    return Neighbors{left:if x==0 {g.count} else {i-1},right:if x+1==g.columns {g.count} else {i+1},
        back:if i<g.columns {g.count} else {i-g.columns},front:if i+g.columns>=g.count {g.count} else {i+g.columns}};
}
record Cell {rate:f64,openX:Bool,openZ:Bool,fixed:Bool,value:f64,source:u32,previous:u32,}
fn cell(rate:f64,open:Bool)->Cell {
    return Cell{rate:rate,openX:open,openZ:open,fixed:false,value:js.infinity(),source:256,previous:4294967295};
}
record Work {nodes:Buffer<Cell>,open:heap.Heap,accepted:u32,}
fn initial(nodes:Buffer<Cell>)->Work {
    return Work{nodes:nodes,open:heap.Heap{items:Buffer.empty(),size:0,capacity:0},accepted:0};
}
fn offer(w:Work,i:u32,value:f64,source:u32,previous:u32)->Work {
    let node=w.nodes.at_or(i,cell(0f64,false));
    if value>=node.value {return w;}
    let next=Cell{..node,value:value,source:source,previous:previous};
    return Work{..w,nodes:w.nodes.set(i,next),open:heap.push(w.open,heap.Edge{cell:i,cost:value})};
}
record Choice {i:u32,value:f64,source:u32,}
fn partner(lo:u32,hi:u32,a:Cell,b:Cell,lower:Bool,upper:Bool)->Choice {
    if lower && a.fixed && (!upper || !b.fixed || a.value<=b.value) {return Choice{i:lo,value:a.value,source:a.source};}
    if upper && b.fixed {return Choice{i:hi,value:b.value,source:b.source};}
    return Choice{i:0,value:js.infinity(),source:256};
}
fn relax(g:Grid,w:Work,i:u32)->Work {
    if i>=g.count {return w;}
    let blank=cell(0f64,false);
    let current=w.nodes.at_or(i,blank);
    if current.fixed || current.rate<=0f64 {return w;}
    let ids=neighbors(g,i);
    let left=w.nodes.at_or(ids.left,blank);
    let back=w.nodes.at_or(ids.back,blank);
    let a=partner(ids.left,ids.right,left,w.nodes.at_or(ids.right,blank),left.openX,current.openX);
    let b=partner(ids.back,ids.front,back,w.nodes.at_or(ids.front,blank),back.openZ,current.openZ);
    if a.source==256 && b.source==256 {return w;}
    let trial=stencil.update(a.value,b.value,g.spacing.x,g.spacing.y,current.rate,a.source!=256 && b.source!=256);
    let prior=if trial.useX {a} else {b};
    return offer(w,i,trial.value,prior.source,prior.i);
}
fn visit(g:Grid,w:Work)->Work {
    let entry=w.open.items.at_or(0,heap.zero());
    let node=w.nodes.at_or(entry.cell,cell(0f64,false));
    let rest=Work{..w,open:heap.pop(w.open)};
    if node.fixed || entry.cost!=node.value {return rest;}
    let start=Work{..rest,nodes:rest.nodes.set(entry.cell,Cell{..node,fixed:true}),accepted:rest.accepted+1};
    let n=neighbors(g,entry.cell);
    let horizontal=relax(g,relax(g,start,n.left),n.right);
    return relax(g,relax(g,horizontal,n.back),n.front);
}
fn march(g:Grid,pins:List<p.UV>,w:Work)->Field {
    let limit0=4*g.count+4*length(pins);
    let result=repeat_until(limit0,w,fn(q)=>q.open.size==0,fn(i)=>fn(q)=>visit(g,q));
    let cells=result.nodes.freeze();
    let parents=cells.map(fn(c)=>Parent{source:c.source,previous:c.previous});
    return Field{grid:g,pins:pins,values:cells.map(fn(c)=>c.value),parents:parents,accepted:result.accepted};
}

fn corner(t:f64,n:u32)->f64 {return js.max(0f64,js.min(f64_from_u32(n-2),floor(t)));}
fn weighted(value:f64,weight:f64)->f64 {
    if weight<=1e-8f64 {return 0f64;}
    return weight*value;
}
record Window {x:f64,z:f64,stride:u32,}
fn local(w:Window,x:f64,z:f64)->u32 {
    return m.unsigned(z-w.z)*w.stride+m.unsigned(x-w.x);
}
fn at(g:Grid,pins:List<p.UV>,values:List<f64>,q:p.UV,w:Window)->f64 {
    if !contained(g,q) {return js.infinity();}
    if foldl(pins,false,fn(pin)=>fn(found)=>found || (pin.x==q.x && pin.y==q.y)) {return 0f64;}
    let cell0=around(g,q);
    let i=corner(cell0.x,g.columns);
    let j=corner(cell0.y,g.rows);
    let s=v.sat(cell0.x-i);
    let t=v.sat(cell0.y-j);
    let k=local(w,i,j);
    let missing=js.infinity();
    return weighted(values.at_or(k,missing),(1f64-s)*(1f64-t))+weighted(values.at_or(k+1,missing),s*(1f64-t))+
        weighted(values.at_or(k+w.stride,missing),(1f64-s)*t)+weighted(values.at_or(k+w.stride+1,missing),s*t);
}
pub fn time(field:Field,x:f64,z:f64)->f64 {
    return at(field.grid,field.pins,field.values,p.uv(x,z),Window{x:0f64,z:0f64,stride:field.grid.columns});
}
