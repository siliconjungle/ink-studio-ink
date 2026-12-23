module StudioCompetitive;
import "portcurve_paths.ink" as paths;
import "js_math.ink" as m;
import "js_number.ink" as js;

record Grid {width:u32,height:u32,dx:f64,dz:f64,ox:f64,oz:f64,}
record Material {speed:f64,angle:f64,stretch:f64,drift:f64,}
record Seed {cell:u32,time:f64,material:u32,}
record Step {u:f64,v:f64,cost:f64,}
record Claim {owner:f64,root:f64,time:f64,}
record Growth {cells:List<Claim>,endTime:f64,}
record Seam {a:List<f64>,b:List<f64>,cells:List<u32>,materials:List<f64>,seeds:List<f64>,time:f64,}

fn empty()->Claim {return Claim{owner:-1f64,root:-1f64,time:1f64/0f64};}
pub fn index(g:Grid,x:f64,z:f64)->u32 {
    let i=js.uint32(floor((x-g.ox)/g.dx));
    let j=js.uint32(floor((z-g.oz)/g.dz));
    return (if i>=g.width {g.width-1} else {i})+g.width*(if j>=g.height {g.height-1} else {j});
}
fn step(g:Grid,p:Material,u:f64,v:f64)->Step {
    let x=u*g.dx;
    let z=v*g.dz;
    let along=x*m.cos(p.angle)+z*m.sin(p.angle);
    let across=z*m.cos(p.angle)-x*m.sin(p.angle);
    let cost=m.hypot_all([along/p.stretch,across])/(p.speed*(1f64+p.drift*along/m.hypot_all([x,z])));
    return Step{u:u,v:v,cost:cost};
}
fn directions(g:Grid,p:Material,neighbors:u32)->List<Step> {
    let du=[1f64,0f64,-1f64,0f64,1f64,-1f64,-1f64,1f64];
    let dv=[0f64,1f64,0f64,-1f64,1f64,1f64,-1f64,-1f64];
    return paths.ids(neighbors).map(fn(i)=>step(g,p,du.at_or(i,0f64),dv.at_or(i,0f64)));
}
fn adjacent(g:Grid,i:u32,s:Step,slow:List<f64>)->u32 {
    let c=f64_from_u32(rem_or(i,g.width,0))+s.u;
    let r=f64_from_u32(quot_or(i,g.width,0))+s.v;
    if c<0f64 || r<0f64 || c>=f64_from_u32(g.width) || r>=f64_from_u32(g.height) {return length(slow);}
    let j=js.uint32(c)+js.uint32(r)*g.width;
    let x=js.uint32(f64_from_u32(i)+s.u);
    let z=js.uint32(f64_from_u32(i)+s.v*f64_from_u32(g.width));
    return if slow.at_or(j,0f64)==0f64 || slow.at_or(x,0f64)==0f64 || slow.at_or(z,0f64)==0f64 {length(slow)} else {j};
}
fn offer(queue:Buffer<paths.Entry>,size:u32,source:paths.Entry,j:u32,travel:f64,n:u32)->Buffer<paths.Entry> {
    let time=source.cost+m.max(travel,0.0000000000000002220446049250313f64*source.cost);
    let key=quot_or(source.vertex,n,0)*n+j;
    return paths.enqueue(queue,size,paths.Entry{cost:time,vertex:key});
}

fn init(seeds:List<Seed>,n:u32,limit:u32)->Buffer<paths.Entry> {
    var queue:Buffer<paths.Entry>=buffer_fill(limit+1,paths.emptyEntry());
    var k:u32=0;
    for seed in seeds {
        queue=paths.enqueue(queue,k,paths.Entry{vertex:k*n+seed.cell,cost:seed.time});
        k=k+1;
    }
    return queue;
}
fn travelCost(slow:List<f64>,s:Step,i:u32,j:u32)->f64 {
    return s.cost*(slow.at_or(i,0f64)+slow.at_or(j,0f64))/2f64;
}
fn claim(item:paths.Entry,n:u32,seeds:List<Seed>)->Claim {
    let root=quot_or(item.vertex,n,0);
    let owner=seeds.at_or(root,Seed{cell:0,time:0f64,material:0}).material;
    return Claim{owner:f64_from_u32(owner),root:f64_from_u32(root),time:item.cost};
}
record Race {g:Grid,seeds:List<Seed>,slow:List<f64>,costs:List<List<Step>>,limit:u32,n:u32,}
// Seed-major keys reproduce time, seed, cell ordering. Every undirected
// grid edge can offer at most once, from its first finalized endpoint.
pub fn compete(g:Grid,materials:List<Material>,seeds:List<Seed>,pace:List<f64>,neighbors:u32)->Growth {
    let slow=pace.map(fn(x)=>if x==0f64 {0f64} else {1f64/x});
    let n=length(slow);
    let costs=materials.map(fn(p)=>directions(g,p,neighbors));
    let limit=length(seeds)+n*quot_or(neighbors,2,0);
    return solve(Race{g:g,seeds:seeds,slow:slow,costs:costs,limit:limit,n:n});
}
fn outgoing(race:Race,item:paths.Entry,old:Claim)->List<paths.Entry> {
    let i=rem_or(item.vertex,race.n,0);
    let row=claim(item,race.n,race.seeds);
    let steps=if old.owner<0f64 {race.costs.at_or(js.uint32(row.owner),[])} else {[]};
    return steps.map(fn(s)=>target(race,s,i));
}
fn target(race:Race,s:Step,i:u32)->paths.Entry {
    let j=adjacent(race.g,i,s,race.slow);
    return paths.Entry{vertex:j,cost:travelCost(race.slow,s,i,j)};
}
fn free(edge:paths.Entry,n:u32,row:Claim)->Bool {return edge.vertex<n && row.owner<0f64;}
fn update(cells:Buffer<Claim>,race:Race,item:paths.Entry)->Buffer<Claim> {
    return cells.set(rem_or(item.vertex,race.n,0),claim(item,race.n,race.seeds));
}
fn solve(race:Race)->Growth {
    var queue:Buffer<paths.Entry>=init(race.seeds,race.n,race.limit);
    var cells:Buffer<Claim>=buffer_fill(race.n,empty());
    var size:u32=length(race.seeds);
    var endTime:f64=0f64;
    for tick in paths.ids(race.limit) {
        if size>0 {
            let item=queue.at_or(1,paths.emptyEntry());
            queue=paths.dequeue(queue,size);
            size=size-1;
            let steps=outgoing(race,item,cells.at_or(rem_or(item.vertex,race.n,0),empty()));
            if length(steps)>0 {
                cells=update(cells,race,item);
                endTime=item.cost;
            }
            for edge in steps {
                if free(edge,race.n,cells.at_or(edge.vertex,empty())) {
                    queue=offer(queue,size,item,edge.vertex,edge.cost,race.n);
                    size=size+1;
                }
            }
        }
    }
    return Growth{cells:cells.freeze(),endTime:endTime};
}

pub fn value(cell:Claim,clock:f64,channel:u32)->f64 {
    if cell.owner<0f64 || cell.time>clock {return if channel<2 {1f64/0f64} else {-1f64};}
    if channel==0 {return cell.time;}
    if channel==1 {return clock-cell.time;}
    return if channel==2 {cell.owner} else {cell.root};
}
pub fn data(cells:List<Claim>,clock:f64,channel:u32)->List<f64> {
    return cells.map(fn(row)=>value(row,clock,channel));
}
fn boundary(g:Grid,i:u32,j:u32,a:Claim,b:Claim,vertical:Bool)->Seam {
    let c=f64_from_u32(rem_or(i,g.width,0));
    let r=f64_from_u32(quot_or(i,g.width,0));
    let start=[g.ox+(if vertical {c+1f64} else {c})*g.dx,g.oz+(if vertical {r} else {r+1f64})*g.dz];
    let end=[g.ox+(c+1f64)*g.dx,g.oz+(r+1f64)*g.dz];
    return Seam{a:start,b:end,cells:[i,j],materials:[a.owner,b.owner],seeds:[a.root,b.root],time:m.max(a.time,b.time)};
}
pub fn seams(g:Grid,cells:List<Claim>,seed:Bool)->List<Seam> {
    var out:Buffer<Seam>=Buffer.empty();
    var i:u32=0;
    for a in cells {
        if a.owner>=0f64 {
            for vertical in [true,false] {
                let j=if vertical {i+1} else {i+g.width};
                let b=cells.at_or(j,empty());
                let valid=!vertical || rem_or(i,g.width,0)+1<g.width;
                if valid && b.owner>=0f64 && (if seed {a.root!=b.root} else {a.owner!=b.owner}) {
                    out=out.push(boundary(g,i,j,a,b,vertical));
                }
            }
        }
        i=i+1;
    }
    return out.freeze();
}
pub fn active(times:List<f64>,clock:f64)->List<u32> {
    var indices:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for t in times {
        if t<=clock {indices=indices.push(i);}
        i=i+1;
    }
    return indices.freeze();
}
