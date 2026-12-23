module StudioPortfieldMosaic;
import "portfield_substitution.ink" as s;
import "geometry_profile.ink" as g;
import "js_math.ink" as m;

record Bucket {x:f64,y:f64,id:u32,}
record Points {buckets:Map<u64,List<Bucket>>,values:Buffer<List<f64>>,size:u32,last:u32,}
record Half {kind:u32,a:u32,b:u32,tip:u32,address:List<u32>,}
record Tile {kind:u32,addresses:List<List<u32>>,partial:Bool,ids:List<u32>,}
record State {points:Points,slots:Map<u64,u32>,pending:Buffer<Half>,size:u32,tiles:Buffer<Tile>,}
fn key(x:f64,y:f64)->u64 {
    let a=f64_bits(if x==0f64 {0f64} else {x});
    let b=f64_bits(if y==0f64 {0f64} else {y});
    return (a*1099511628211)^b;
}
fn intern(q:Points,p:List<f64>)->Points {
    let epsilon=1e-10f64;
    let x=floor(s.x(p)/epsilon);
    let y=floor(s.y(p)/epsilon);
    var found:u32=q.size;
    for i in g.indices(9) {
        let a=x+f64_from_u32(rem_or(i,3,0))-1f64;
        let b=y+f64_from_u32(quot_or(i,3,0))-1f64;
        for entry in q.buckets.get_or(key(a,b),[]) {
            let v=q.values.at_or(entry.id,[]);
            if found==q.size && a==entry.x && b==entry.y && m.abs(s.x(v)-s.x(p))<epsilon && m.abs(s.y(v)-s.y(p))<epsilon {
                found=entry.id;
            }
        }
    }
    if found<q.size {return Points{..q,last:found};}
    let k=key(x,y);
    let bucket=q.buckets.get_or(k,[]).concat([Bucket{x:x,y:y,id:q.size}]);
    return Points{buckets:q.buckets.set(k,bucket),values:q.values.push(p),size:q.size+1,last:q.size};
}
fn edge(h:Half)->u64 {
    let low=if h.a<h.b {h.a} else {h.b};
    let high=if h.a<h.b {h.b} else {h.a};
    return (word_widen_u32_to_u64(h.kind)*262144+word_widen_u32_to_u64(low))*262144+word_widen_u32_to_u64(high);
}
fn half(row:s.Piece,ids:List<u32>)->Half {
    return Half{kind:row.kind,tip:ids.at_or(if row.kind==2 {1} else {0},0),
        a:ids.at_or(if row.kind==2 {0} else {1},0),b:ids.at_or(2,0),address:row.address};
}
fn join(q:State,row:s.Piece,ids:List<u32>)->State {
    if row.kind==3 {
        let tile=Tile{kind:3,addresses:[row.address],partial:false,ids:ids};
        return State{..q,tiles:q.tiles.push(tile)};
    }
    let h=half(row,ids);
    let k=edge(h);
    let index=q.slots.get_or(k,0);
    if index==0 {
        return State{..q,slots:q.slots.set(k,q.size+1),pending:q.pending.push(h),size:q.size+1};
    }
    let previous=q.pending.at_or(index-1,h);
    let tile=Tile{kind:h.kind+4,addresses:[previous.address,h.address],partial:false,ids:[h.a,previous.tip,h.b,h.tip]};
    return State{..q,slots:q.slots.set(k,0),tiles:q.tiles.push(tile)};
}
fn assemble(q:State,row:s.Piece)->State {
    var ids:Buffer<u32>=Buffer.empty();
    var points:Points=q.points;
    for p in row.points {
        points=intern(points,p);
        ids=ids.push(points.last);
    }
    return join(State{..q,points:points},row,ids.freeze());
}
fn finish(q:State)->List<Tile> {
    var out:Buffer<Tile>=q.tiles;
    var i:u32=0;
    for h in q.pending.freeze() {
        i=i+1;
        if q.slots.get_or(edge(h),0)==i {
            out=out.push(Tile{kind:h.kind,addresses:[h.address],partial:true,ids:[h.a,h.tip,h.b]});
        }
    }
    return out.freeze();
}
record Polygon {kind:u32,addresses:List<List<u32>>,partial:Bool,polygon:List<List<f64>>,}
record Mosaic {pieces:u32,visited:u32,factor:f64,order:u32,tiles:List<Polygon>,}
fn polygon(t:Tile,world:List<List<f64>>)->Polygon {
    let points=t.ids.map(fn(i)=>world.at_or(i,s.zero()));
    return Polygon{kind:t.kind,addresses:t.addresses,partial:t.partial,polygon:s.ccw(points)};
}
pub fn mosaic(c:s.Config)->Mosaic {
    let result=s.generate(c);
    let info=Mosaic{pieces:length(result.leaves),visited:result.visited,order:if c.penrose {5} else {8},factor:s.factor(c.penrose),tiles:[]};
    if length(result.leaves)>c.budget {return info;}
    let points=Points{buckets:Map.empty(),values:Buffer.empty(),size:0,last:0};
    let init=State{points:points,slots:Map.empty(),pending:Buffer.empty(),tiles:Buffer.empty(),size:0};
    let q=foldl(result.leaves,init,fn(row)=>fn(state)=>assemble(state,row));
    let world=q.points.values.freeze().map(fn(v)=>s.world(v,c));
    let pending=State{..q,points:Points{buckets:Map.empty(),values:Buffer.empty(),size:0,last:0}};
    return Mosaic{..info,tiles:finish(pending).map(fn(t)=>polygon(t,world))};
}
