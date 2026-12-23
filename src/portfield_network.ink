module StudioPortfieldNetwork;
import "portfield_drain.ink" as d;
import "portfield_hydro.ink" as u;
import "geometry_profile.ink" as g;
import "js_math.ink" as m;
import "js_number.ink" as n;
record Channel {degree:u32,largest:u32,ties:u32,stream:u32,}
record Reach {start:u32,first:u32,end:u32,order:u32,upstreamArea:f64,downstreamArea:f64,indices:List<u32>,}
record River {rows:Buffer<Reach>,path:Buffer<u32>,start:u32,first:u32,next:u32,count:u32,done:Bool,}
record Basin {flow:d.Flow,lakes:List<u32>,threshold:f64,}
record Network {terrain:List<f64>,wetness:List<f64>,catchments:List<u32>,stream:List<u32>,reaches:List<Reach>,}
fn empty()->Channel {return Channel{degree:0,largest:0,ties:0,stream:0};}
fn next(b:Basin,i:u32)->u32 {return b.flow.links.at_or(i,d.none(length(b.lakes))).target;}
fn edge(b:Basin,i:u32)->Bool {return next(b,i)<length(b.lakes) && d.at(b.flow.area,i)>=b.threshold;}
fn active(b:Basin,i:u32)->Bool {
    let lake=b.lakes.at_or(i,0);
    return edge(b,i) && (lake==0 || lake!=b.lakes.at_or(next(b,i),0));
}
fn update(old:Channel,order:u32,lane:Bool)->Channel {
    let degree=old.degree+(if lane {1} else {0});
    if order>old.largest {return Channel{..old,largest:order,ties:1,degree:degree};}
    return Channel{..old,degree:degree,ties:if order==old.largest {old.ties+1} else {old.ties}};
}
fn channels(b:Basin)->List<Channel> {
    let count=length(b.lakes);
    var result:Buffer<Channel>=buffer_fill(count,empty());
    for k in g.indices(count) {
        let i=b.flow.order.at_or(count-1-k,0);
        let old=result.at_or(i,empty());
        let order=if old.largest==0 {1} else {old.largest+(if old.ties>=2 {1} else {0})};
        if old.largest>0 || edge(b,i) {result=result.set(i,Channel{..old,stream:order});}
        if edge(b,i) {
            let j=next(b,i);
            let value=update(result.at_or(j,empty()),order,active(b,i));
            result=result.set(j,value);
        }
    }
    return result.freeze();
}
fn node(b:Basin,q:List<Channel>,i:u32)->Bool {return q.at_or(i,empty()).degree!=1 || b.lakes.at_or(i,0)!=0;}
fn trace(b:Basin,q:List<Channel>,v:River)->River {
    let j=next(b,v.next);
    let path=v.path.push(j);
    let end=node(b,q,j) || !active(b,j);
    if !end && v.count<4096 {return River{..v,path:path,next:j,count:v.count+1};}
    let reach=Reach{start:v.start,first:v.first,end:j,indices:path.freeze(),order:q.at_or(v.start,empty()).stream,
        upstreamArea:d.at(b.flow.area,v.start),downstreamArea:d.at(b.flow.area,j)};
    return River{rows:v.rows.push(reach),path:buffer_fill(1,j),start:j,first:next(b,j),next:j,count:1,done:end};
}
fn reaches(b:Basin,q:List<Channel>)->List<Reach> {
    var rows:Buffer<Reach>=Buffer.empty();
    for i in g.indices(length(q)) {
        if active(b,i) && node(b,q,i) {
            let start=River{rows:rows,path:buffer_fill(1,i),start:i,first:next(b,i),next:i,count:1,done:false};
            let result=repeat_until(length(q),start,fn(v)=>v.done,fn(k)=>fn(v)=>trace(b,q,v));
            rows=result.rows;
        }
    }
    return rows.freeze();
}
fn wet(b:Basin,i:u32,y:f64,cell:f64,unit:f64)->f64 {
    if b.lakes.at_or(i,0)!=0 {return 1f64;}
    let pool=m.max(0f64,d.at(b.flow.filled,i)-y)/cell;
    let supply=d.at(b.flow.area,i)/unit;
    let slope=b.flow.links.at_or(i,d.none(0)).slope;
    return u.unit(1f64-m.exp(-pool-supply/(1f64+4f64*slope)));
}
pub fn network(b:Basin,z:List<f64>,cell:f64,unit:f64)->Network {
    let q=channels(b);
    let terrain=z.map_indexed(fn(i)=>fn(y)=>if b.lakes.at_or(i,0)!=0 {y} else {d.at(b.flow.filled,i)});
    let water=z.map_indexed(fn(i)=>fn(y)=>wet(b,i,y,cell,unit));
    return Network{terrain:terrain,wetness:water,stream:q.map(fn(v)=>v.stream),reaches:reaches(b,q),
        catchments:g.indices(length(z)).filter(fn(i)=>next(b,i)>=length(z))};
}
record Query {indices:List<u32>,x:f64,z:f64,near:u32,}
pub fn sample(c:u.Grid,x:f64,z:f64)->Query {
    let a=(x-c.x)/c.cell;
    let b=(z-c.z)/c.cell;
    if !is_finite(a) || !is_finite(b) || a< -1e-9f64 || b< -1e-9f64 || a>d.f(c.w-1)+1e-9f64 || b>d.f(c.h-1)+1e-9f64 {
        return Query{indices:[],x:0f64,z:0f64,near:0};
    }
    let q=u.tap(c,x,z);
    let near=q.ids.at_or(0,0)+(if q.x>=0.5f64 {1} else {0})+(if q.z>=0.5f64 {c.w} else {0});
    return Query{indices:q.ids,x:q.x,z:q.z,near:near};
}
pub fn interpolate(q:Query,sets:List<List<f64>>)->List<f64> {
    return sets.map(fn(p)=>u.bilinear(u.Tap{ids:q.indices,x:q.x,z:q.z},p));
}
