module Studio.GeometryRoutesTerrainTests;
import "../src/geometry_routes.ink" as r;
import "../src/geometry_routes_layout.ink" as rail;
import "../src/geometry_routes_sampler.ink" as s;
import "../src/geometry_routes_terrain.ink" as t;
import "../src/geometry_routes_search.ink" as graph;
import "../src/geometry_spatial.ink" as box;
import "../src/geometry_math.ink" as m;
import "../src/geometry_profile.ink" as poly;
import "../src/js_math.ink" as js;
import "../src/rig.ink" as v;

fn xz(x:f64,z:f64)->v.Point {return v.point(x,0f64,z);}
fn flat()->graph.Options {
    let bounds=box.Box{min:v.point(0f64,-3f64,-4f64),max:v.point(10f64,3f64,4f64)};
    let spec=t.defaults(bounds,0.5f64);
    return graph.Options{..spec,limits:s.Limits{..spec.limits,sampleStep:0.08f64}};
}
fn near(a:f64,b:f64)->Bool {return m.abs(a-b)<=1e-10f64;}
fn path(result:Result<t.Outcome,String>)->r.Route {
    return result.fold(fn(a)=>a.route,fn(err)=>None).fold(fn(route)=>route,fn(u)=>r.invalid(1));
}
fn stats(result:Result<t.Outcome,String>,visits:u32,samples:u32)->Bool {
    return result.map(fn(x)=>x.work)==Ok(t.Work{cells:357f64,visits:visits,samples:samples});
}
fn cost(result:Result<t.Outcome,String>)->f64 {
    return result.fold(fn(x)=>x.cost,fn(err)=>None).fold(fn(value)=>value,fn(err)=>js.infinity());
}
fn rock(point:v.Point)->s.Surface {
    let clearance=m.len(v.point(point.x-3f64,point.y,point.z-0.16f64))-0.8f64;
    let excluded=point.x>=5.8f64 && point.x<=7.5f64 && m.abs(point.z+0.2f64)<0.86f64;
    return s.Surface{..s.open(),clearance:clearance,keepOut:excluded};
}
fn first()->v.Point {return v.point(0.17f64,0.12f64,0.12f64);}
fn last()->v.Point {return v.point(9.81f64,0.18f64,-0.15f64);}
fn pinned()->graph.Options {
    let o=flat();
    let limits=s.Limits{..o.limits,minClearance:0.4f64,maxSlope:0.4f64,maxDeviation:0.2f64};
    return graph.Options{..o,limits:limits,turnCost:0.25f64};
}
fn clearRock(route:r.Route)->Bool {
    let count=ceil(route.length/0.02f64);
    var ok:Bool=true;
    for i in poly.indices(m.unsigned(count)+1) {
        let q=rock(r.sample(route,f64_from_u32(i)/count).point);
        ok=ok && q.clearance>=0.39f64 && !q.keepOut;
    }
    return ok;
}
fn test_off_grid_pins()->Bool {
    let trip=t.terrain(first(),last(),pinned(),fn(x,z)=>0f64,fn(q)=>rock(q));
    let route=path(trip);
    let pieces=rail.layout(route,rail.Options{..rail.defaults(0.55f64),gap:0.025f64}).fold(fn(rows)=>rows,fn(err)=>[]);
    let grid=trip.fold(fn(x)=>x.gridPoints,fn(err)=>None).fold(fn(n)=>n,fn(u)=>0);
    return grid>length(route.vertices) && route.vertices==[first(),xz(3.5f64,-1.5f64),xz(9f64,-1f64),last()] &&
        r.sample(route,0f64).point==first() && r.sample(route,1f64).point==last() &&
        trip.map(fn(x)=>x.status)==Ok("ok") && stats(trip,217,5688) && near(cost(trip),10.715532889984441f64) &&
        grid==21 && near(route.length,10.415626810623166f64) && clearRock(route) && length(pieces)>12 &&
        foldl(pieces,true,fn(piece)=>fn(ok)=>ok && piece.length>0f64 && r.finite(piece.frame.point));
}
fn hill(x:f64,z:f64)->f64 {return 0.99f64*js.max(0f64,1f64-js.hypot((x-3.8f64)*1.7f64,z));}
fn toll(p:v.Point)->s.Surface {
    let on=p.x>=6f64 && p.x<=9f64 && m.abs(p.z)<0.72f64;
    return s.Surface{..s.open(),cost:if on {30f64} else {0f64}};
}
fn test_cliff_and_cost()->Bool {
    let o=flat();
    let limits=s.Limits{..o.limits,maxSlope:0.28f64,maxDeviation:0.1f64};
    let result=t.terrain(xz(0.13f64,0f64),xz(9.9f64,0f64),graph.Options{..o,limits:limits},fn(x,z)=>hill(x,z),fn(q)=>toll(q));
    let route=path(result);
    let price=cost(result);
    let count=ceil(route.length/0.02f64);
    var safe:Bool=true;
    for i in poly.indices(m.unsigned(count)+1) {
        let q=r.sample(route,f64_from_u32(i)/count).point;
        safe=safe && m.abs(hill(q.x,q.z)-q.y)<=0.101f64 && toll(q).cost==0f64;
    }
    return price<15f64 && near(price,10.360600661212896f64) && stats(result,188,4686) && safe &&
        route.vertices==[xz(0.13f64,0f64),xz(3.5f64,-1f64),xz(9f64,-1f64),xz(9.9f64,0f64)];
}
fn walls(p:v.Point)->s.Surface {
    var block:Bool=false;
    for i in 0..4 {
        let x=f64_from_u32(i+1)*2f64;
        let z=if rem_or(i,2,0)==1 {0.65f64} else {-0.65f64};
        block=block || (m.abs(p.x-x)<=0.21f64 && m.abs(p.z-z)>0.55f64 && m.abs(p.z-2.65f64)>0.55f64);
    }
    return s.Surface{..s.open(),keepOut:block};
}
fn wallTrip(weight:f64)->Result<t.Outcome,String> {
    let o=graph.Options{..flat(),lookAhead:0,turnCost:weight};
    return t.terrain(xz(0.2f64,0f64),xz(9.8f64,0f64),o,fn(x,z)=>0f64,fn(q)=>walls(q));
}
fn turns(route:r.Route)->f64 {
    var total:f64=0f64;
    var prior:Option<f64>=None;
    for line in route.sections {
        let angle:Option<f64>=Some(js.atan2(line.delta.z,line.delta.x));
        total=total+graph.turn(prior,angle,1f64);
        prior=angle;
    }
    return total;
}
fn test_direction_cost()->Bool {
    let o=graph.Options{..flat(),lookAhead:0};
    let unweighted=t.terrain(xz(0.2f64,0f64),xz(9.8f64,0f64),o,fn(x,z)=>0f64,fn(q)=>walls(q));
    let weighted=wallTrip(5f64);
    let shortest=path(unweighted);
    let smoother=path(weighted);
    return shortest.length<smoother.length && turns(smoother)<turns(shortest) &&
        near(shortest.length,11.256854249492383f64) && near(smoother.length,12.202477511392381f64) &&
        near(cost(unweighted),shortest.length) && near(cost(weighted),29.812972664903167f64) && stats(unweighted,367,3959) && stats(weighted,796,8033);
}
fn attempt(o:graph.Options,mode:String)->Result<t.Outcome,String> {
    return t.terrain(xz(0.1f64,0f64),xz(9.9f64,0f64),o,fn(x,z)=>0f64,fn(q)=>control(q,mode));
}
fn control(p:v.Point,mode:String)->s.Surface {
    let blocked=(mode=="start" && p.x<1f64) || (mode=="wall" && m.abs(p.x-5f64)<0.5f64);
    return s.Surface{..s.open(),keepOut:blocked,cost:if mode=="negative" {-1f64} else {0f64}};
}
fn test_blocked_and_unreachable()->Bool {
    let result=t.terrain(xz(0.1f64,0f64),xz(9.9f64,0f64),flat(),fn(x,z)=>0f64,fn(q)=>control(q,"start"));
    let pin=result.map(fn(x)=>x.status);
    let wall=attempt(flat(),"wall");
    return pin==Ok("blocked-pin") && wall.map(fn(x)=>x.status)==Ok("unreachable") && stats(wall,1209,5575);
}
fn test_diagonal_pins()->Bool {
    let o=t.defaults(box.Box{min:v.point(0f64,-1f64,0f64),max:v.point(1f64,1f64,1f64)},1f64);
    let end=v.point(1f64,0.5f64,1f64);
    let trip=t.terrain(v.zero(),end,o,fn(x,z)=>x/2f64,fn(q)=>s.open());
    return trip.map(fn(x)=>x.work)==Ok(t.Work{cells:4f64,visits:4,samples:64}) &&
        near(cost(trip),1.4142135623730951f64) && path(trip).vertices==[v.zero(),end] && path(trip).length==1.5f64;
}
fn test_slope_limit()->Bool {
    let o=t.defaults(box.Box{min:v.point(0f64,-1f64,0f64),max:v.point(1f64,1f64,1f64)},1f64);
    let end=v.point(1f64,0.5f64,1f64);
    let steep=graph.Options{..o,limits:s.Limits{..o.limits,maxSlope:0.3f64}};
    let denied=t.terrain(v.zero(),end,steep,fn(x,z)=>x/2f64,fn(q)=>s.open());
    return denied.map(fn(x)=>x.work)==Ok(t.Work{cells:4f64,visits:5,samples:14}) &&
        denied.map(fn(x)=>x.status)==Ok("unreachable") && denied.map(fn(x)=>x.route)==Ok(None);
}
fn test_limits()->Bool {
    let o=flat();
    let cells=t.terrain(xz(0.1f64,0f64),xz(9.9f64,0f64),graph.Options{..o,maxCells:1},fn(x,z)=>0f64,fn(q)=>s.open());
    let visits=attempt(graph.Options{..o,maxVisits:1},"");
    let samples=attempt(graph.Options{..o,limits:s.Limits{..o.limits,maxSamples:1}},"");
    return cells.map(fn(r0)=>r0.reason)==Ok("cells") && visits.map(fn(r0)=>r0.reason)==Ok("visits") &&
        samples.map(fn(r0)=>r0.reason)==Ok("samples") && stats(cells,0,0) && stats(visits,1,93) && stats(samples,0,1) &&
        cells.map(fn(row)=>row.status)==Ok("budget") && visits.map(fn(row)=>row.status)==Ok("budget") &&
        samples.map(fn(row)=>row.status)==Ok("budget") &&
        attempt(o,"negative")==Err("Terrain route cost must be nonnegative") &&
        attempt(graph.Options{..o,cell:0f64},"").fold(fn(ok)=>false,fn(err)=>true);
}
