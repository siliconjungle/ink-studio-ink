module StudioGeometryMonotone;
import "geometry_profile.ink" as p;
import "geometry_plans.ink" as g;
import "geometry_planes.ink" as order;
import "js_math.ink" as math;

record Row {low:f64,high:f64,left:p.Edge,right:p.Edge,}
record Outline {levels:List<f64>,rows:List<Row>,error:String,}
fn fail(message:String)->Outline {return Outline{levels:[],rows:[],error:message};}
fn unique(values:List<f64>)->List<f64> {
    let ids=order.order(values);
    var out:Buffer<f64>=Buffer.empty();
    var before:f64=0f64;
    var first:Bool=true;
    for i in ids {
        let v=values.at_or(i,0f64);
        if first||v!=before {out=out.push(if v==0f64 {0f64} else {v});}
        before=v;
        first=false;
    }
    return out.freeze();
}
fn x(edge:p.Edge,y:f64)->f64 {return edge.a.x+edge.dx*(y-edge.a.y)/edge.dy;}
fn blank()->p.Edge {return p.edge(p.uv(0f64,0f64),p.uv(0f64,1f64));}
fn strip(edges:List<p.Edge>,low:f64,high:f64)->Row {
    let mid=(low+high)/2f64;
    let pair=edges.filter(fn(e)=>(e.a.y>mid)!=(e.b.y>mid));
    let a=pair.at_or(0,blank());
    let b=pair.at_or(1,blank());
    let swap=x(a,mid)>x(b,mid);
    let left=if swap {b} else {a};
    let right=if swap {a} else {b};
    let invalid=length(pair)!=2||x(left,mid)>=x(right,mid)-g.eps()||
        x(left,low)>x(right,low)+g.eps()||x(left,high)>x(right,high)+g.eps();
    return Row{low:low,high:if invalid {low} else {high},left:left,right:right};
}
fn compile(points:List<p.UV>)->Outline {
    if length(points)<3||length(points)>128 {return fail("A monotone outline needs 3 to 128 finite planar points");}
    let levels=unique(points.map(fn(q)=>q.y));
    let edges=p.ring(points);
    if length(levels)<2||length(edges.filter(fn(e)=>e.a.x==e.b.x && e.a.y==e.b.y))>0 {
        return fail("A monotone outline needs distinct edges and nonzero height");
    }
    let rows=levels.drop(1).map_indexed(fn(i)=>fn(high)=>strip(edges,levels.at_or(i,0f64),high));
    if length(rows.filter(fn(row)=>row.low==row.high))>0 {
        return fail("Outline must be horizontally monotone with a single open interval at each height");
    }
    var valid:Bool=true;
    var previous:Row=rows.at_or(0,Row{low:0f64,high:0f64,left:blank(),right:blank()});
    for row in rows.drop(1) {
        let y=row.low;
        if math.max(x(previous.left,y),x(row.left,y))>=math.min(x(previous.right,y),x(row.right,y))-g.eps() {
            valid=false;
        }
        previous=row;
    }
    if !valid {return fail("A monotone outline cannot touch itself at a ledge");}
    return Outline{levels:levels,rows:rows,error:""};
}
fn add(side:List<p.UV>,q:p.UV)->List<p.UV> {
    let n=length(side);
    if n==0 {return [q];}
    let last=p.get(side,n-1);
    if g.close(last,q) {return side;}
    if n>1 {
        let d=g.sub(last,p.get(side,n-2));
        let v=g.sub(q,last);
        if math.abs(g.cross(d,v))<=g.eps()*g.size(d) && g.dot(d,v)>=0f64 {return side.take(n-1).concat([q]);}
    }
    return side.concat([q]);
}
fn active(bands:Outline,y:f64)->Row {
    let empty=Row{low:0f64,high:0f64,left:blank(),right:blank()};
    return bands.rows.filter(fn(row)=>y>row.low&&y<row.high).at_or(0,empty);
}
fn append(side:List<p.UV>,base:p.Edge,guard:p.Edge,protect:Bool,low:f64,high:f64,left:Bool)->List<p.UV> {
    if !protect {return add(add(side,p.uv(x(base,low),low)),p.uv(x(base,high),high));}
    let a=x(base,low)-x(guard,low);
    let b=x(base,high)-x(guard,high);
    let levels=if a*b<0f64 {[low,low+(high-low)*a/(a-b),high]} else {[low,high]};
    var out:List<p.UV>=side;
    for y in levels {
        let a=x(base,y);
        let b=x(guard,y);
        out=add(out,p.uv(if left {math.min(a,b)} else {math.max(a,b)},y));
    }
    return out;
}
fn last(levels:List<f64>)->f64 {return levels.at_or(length(levels)-1,0f64);}
pub fn fit(points:List<p.UV>,required:List<p.UV>,guarded:Bool)->g.Ring {
    let base=compile(points);
    if base.error!="" {return g.reject(base.error);}
    let guard=if guarded {compile(required)} else {Outline{levels:[],rows:[],error:""}};
    if guard.error!="" {return g.reject(guard.error);}
    if guarded&&(guard.levels.at_or(0,0f64)<base.levels.at_or(0,0f64)||last(guard.levels)>last(base.levels)) {
        return g.reject("The required band must fit within the outline height");
    }
    let levels=unique(base.levels.concat(guard.levels));
    var left:List<p.UV>=[];
    var right:List<p.UV>=[];
    var low:f64=levels.at_or(0,0f64);
    for high in levels.drop(1) {
        let y=(low+high)/2f64;
        let a=active(base,y);
        let b=active(guard,y);
        let use=b.high>b.low;
        left=append(left,a.left,b.left,use,low,high,true);
        right=append(right,a.right,b.right,use,low,high,false);
        low=high;
    }
    let seed:List<p.UV>=[];
    let ring=foldl(right.concat(g.reverse(left)),seed,fn(q)=>fn(s)=>add(s,q));
    let end=length(ring)-1;
    let points=if g.close(p.get(ring,0),p.get(ring,end)) {ring.take(end)} else {ring};
    return g.Ring{points:points,error:""};
}
