module StudioPortfieldFill;
import "geometry_profile.ink" as g;
import "portfield_vector.ink" as v;
import "portfield_affine.ink" as a;
import "js_math.ink" as m;
import "js_number.ink" as n;

record Edge {line:a.Shape_crossing_0,begin:u32,end:u32,}
record Grid {width:u32,height:u32,samples:u32,even:Bool,}
fn boundary(x:f64,extent:u32,c:Grid)->u32 {
    return n.uint32(v.boundary(x,f64_from_u32(extent*c.samples),f64_from_u32(c.samples)));
}
fn make(p:g.UV,q:g.UV,c:Grid)->Edge {
    let lo=if p.y<q.y {p} else {q};
    let hi=if p.y<q.y {q} else {p};
    let line=a.Shape_crossing_0{x:lo.x,y:lo.y,dx:hi.x-lo.x,dy:hi.y-lo.y,direction:if p.y<q.y {1f64} else {-1f64}};
    return Edge{line:line,begin:boundary(lo.y,c.height,c),end:boundary(hi.y,c.height,c)};
}
fn edges(rings:List<List<g.UV>>,c:Grid)->List<Edge> {
    var out:Buffer<Edge>=Buffer.empty();
    for ring in rings {
        var i:u32=0;
        for p in ring {
            i=i+1;
            let q=ring.at_or(i,ring.at_or(0,p));
            let e=make(p,q,c);
            if e.begin<e.end {out=out.push(e);}
        }
    }
    return out.freeze();
}
record Scan {active:List<Edge>,offset:u32,work:u32,data:Buffer<f64>,}
record Schedule {edges:List<Edge>,starts:List<u32>,}
fn schedule(rows:List<Edge>)->Schedule {
    var keys:Buffer<u32>=Buffer.empty();
    var index:u32=0;
    for row in rows {
        keys=keys.push(row.begin*65536+index);
        index=index+1;
    }
    return Schedule{edges:rows,starts:keys.freeze().sort()};
}
fn admit(q:Scan,t:Schedule,y:u32)->Scan {
    var live:Buffer<Edge>=Buffer.empty();
    var offset:u32=q.offset;
    for row in q.active {if row.end>y {live=live.push(row);}}
    let last=repeat_until(length(t.starts),offset,fn(i)=>i>=length(t.starts) || quot_or(t.starts.at_or(i,0),65536,0)>y,fn(k)=>fn(i)=>i+1);
    let empty=g.uv(0f64,0f64);
    let fallback=make(empty,empty,Grid{width:1,height:1,samples:1,even:false});
    for i in g.indices(last-offset) {
        let id=rem_or(t.starts.at_or(offset+i,0),65536,0);
        live=live.push(t.edges.at_or(id,fallback));
    }
    let active=live.freeze();
    let count=length(active);
    let cost=if count==0 {0} else {count*(1+n.uint32(ceil(m.log2(f64_from_u32(count)))))};
    return Scan{..q,active:active,offset:last,work:q.work+cost};
}
// Snapping intersections to subpixel boundaries before sorting is monotone.
// A tie has zero width and only its cumulative winding affects the next span.
fn event(edge:Edge,scan:f64,c:Grid)->u32 {
    let x=a.crossing(edge.line,scan).at_or(0,0f64);
    return boundary(x,c.width,c)*2+(if edge.line.direction<0f64 {1} else {0});
}
fn paint(q:Scan,c:Grid,y:u32)->Scan {
    let rate=f64_from_u32(c.samples);
    let scale=1f64/(rate*rate);
    let offset=quot_or(y,c.samples,0)*c.width;
    let at=(f64_from_u32(y)+0.5f64)/rate;
    let events=q.active.map(fn(e)=>event(e,at,c)).sort();
    var data:Buffer<f64>=q.data;
    var start:u32=0;
    var winding:f64=0f64;
    for code in events {
        let end=quot_or(code,2,0);
        if winding!=0f64 && (!c.even || n.remainder(winding,2f64)!=0f64) {
            for i in g.indices(end-start) {
                let pixel=offset+quot_or(start+i,c.samples,0);
                let previous=data.at_or(pixel,0f64);
                data=data.set(pixel,previous+scale);
            }
        }
        winding=winding+(if rem_or(code,2,0)==0 {1f64} else {-1f64});
        start=end;
    }
    return Scan{..q,data:data};
}
fn step(q:Scan,t:Schedule,c:Grid,y:u32)->Scan {
    if q.work>24000000 {return q;}
    let now=admit(q,t,y);
    if now.work>24000000 || length(now.active)==0 {return now;}
    return paint(now,c,y);
}
pub fn mask(rings:List<List<g.UV>>,c:Grid)->List<f64> {
    let table=schedule(edges(rings,c));
    let init=Scan{active:[],offset:0,work:0,data:buffer_fill(c.width*c.height,0f64)};
    let end=foldl(g.indices(c.height*c.samples),init,fn(y)=>fn(q)=>step(q,table,c,y));
    if end.work>24000000 {return [];}
    return end.data.freeze();
}
