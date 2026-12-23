module StudioGeometryExterior;
import "geometry_profile.ink" as p;
import "geometry_plans.ink" as g;
import "geometry_planes.ink" as order;
import "geometry_math.ink" as m;
import "js_math.ink" as math;

fn delta(e:p.Edge)->p.UV {return p.uv(e.dx,e.dy);}
fn size(e:p.Edge)->f64 {return math.hypot(e.dx,e.dy);}
fn on(q:p.UV,e:p.Edge,d:f64)->Bool {
    return m.abs(d)<=g.eps()&&q.x>=math.min(e.a.x,e.b.x)-g.eps()&&q.x<=math.max(e.a.x,e.b.x)+g.eps()&&
        q.y>=math.min(e.a.y,e.b.y)-g.eps()&&q.y<=math.max(e.a.y,e.b.y)+g.eps();
}
fn opposite(a:f64,b:f64)->Bool {return (a>g.eps()&&b< -g.eps())||(b>g.eps()&&a< -g.eps());}
fn touch(a:p.Edge,b:p.Edge)->Bool {
    let u=g.side(a.a,delta(a),size(a),b.a);
    let v=g.side(a.a,delta(a),size(a),b.b);
    let s=g.side(b.a,delta(b),size(b),a.a);
    let t=g.side(b.a,delta(b),size(b),a.b);
    return (opposite(u,v)&&opposite(s,t))||on(b.a,a,u)||on(b.b,a,v)||on(a.a,b,s)||on(a.b,b,t);
}
fn check(edges:List<p.Edge>,i:u32)->Bool {
    let n=length(edges);
    let a=edges.at_or(i,p.edge(p.uv(0f64,0f64),p.uv(0f64,0f64)));
    return repeat_until(n-i-2,false,fn(hit)=>hit,
        fn(k)=>fn(hit)=>!(i==0&&k+3==n)&&touch(a,edges.at_or(i+k+2,a)));
}
fn area(edges:List<p.Edge>)->f64 {return foldl(edges,0f64,fn(e)=>fn(sum)=>sum+g.cross(e.a,e.b));}
pub fn simple(points:List<p.UV>)->g.Ring {
    if length(points)<3||length(points)>1024 {
        return g.reject("A triangulated recessed profile needs 3 to 1024 finite points per ring");
    }
    let edges=p.ring(points);
    if length(edges.filter(fn(e)=>size(e)<=g.eps()))>0 {return g.reject("Recessed profile edges must be distinct");}
    let hit=repeat_until(length(edges)-2,false,fn(v)=>v,fn(i)=>fn(v)=>check(edges,i));
    if hit {return g.reject("Recessed profile cannot cross or touch itself");}
    let total=area(edges);
    if !is_finite(total)||m.abs(total)<=g.eps() {return g.reject("Recessed profile has no area");}
    return g.Ring{points:if total<0f64 {g.reverse(points)} else {points},error:""};
}

fn project(e:p.Edge,q:p.UV,values:Buffer<f64>)->Buffer<f64> {
    let t=g.dot(g.sub(q,e.a),delta(e))/(size(e)*size(e));
    return if t>0f64&&t<1f64 {values.push(t)} else {values};
}
fn meeting(a:p.Edge,b:p.Edge,first:Bool,values:Buffer<f64>)->Buffer<f64> {
    let d=g.sub(b.a,a.a);
    let direction=g.cross(delta(a),delta(b));
    let ar=g.eps()/size(a);
    let br=g.eps()/size(b);
    if m.abs(direction)>g.eps()*math.max(size(a),size(b)) {
        let t=g.cross(d,delta(b))/direction;
        let u=g.cross(d,delta(a))/direction;
        if t>= -ar&&t<=1f64+ar&&u>= -br&&u<=1f64+br {
            return values.push(math.max(0f64,math.min(1f64,if first {t} else {u})));
        }
        return values;
    }
    if m.abs(g.cross(d,delta(a)))>g.eps()*size(a) {return values;}
    if first {return project(a,b.b,project(a,b.a,values));}
    return project(b,a.b,project(b,a.a,values));
}
fn cuts(e:p.Edge,other:List<p.Edge>,first:Bool)->List<f64> {
    var values:Buffer<f64>=Buffer.empty();
    values=values.push(0f64).push(1f64);
    for f in other {
        if first {values=meeting(e,f,true,values);} else {values=meeting(f,e,false,values);}
    }
    let keys=values.freeze();
    return order.order(keys).map(fn(i)=>keys.at_or(i,0f64));
}
fn at(e:p.Edge,t:f64)->p.UV {
    if t==0f64 {return e.a;}
    if t==1f64 {return e.b;}
    return p.uv(e.a.x+t*e.dx,e.a.y+t*e.dy);
}

// Insertion order matters when the surviving boundary is walked. Keep a
// generation per undirected link so a cancelled seam can be inserted anew.
record Link {a:u32,b:u32,key:u32,}
record Network {points:List<p.UV>,links:Buffer<Link>,size:u32,live:Map<u32,u32>,}
fn blank()->Link {return Link{a:0,b:0,key:0};}
fn station(points:List<p.UV>,q:p.UV)->u32 {
    let n=length(points);
    return repeat_until(n,n,fn(id)=>id!=n,fn(i)=>fn(id)=>if g.close(p.get(points,i),q) {i} else {n});
}
fn link(s:Network,a:p.UV,b:p.UV)->Network {
    let u=station(s.points,a);
    let first=if u==length(s.points) {s.points.concat([a])} else {s.points};
    let v=station(first,b);
    let points=if v==length(first) {first.concat([b])} else {first};
    if u==v||length(points)>1024 {return Network{..s,points:points};}
    let key=if u<v {u*1024+v} else {v*1024+u};
    let id=s.live.get_or(key,0);
    if id>0 {
        let prior=s.links.at_or(id-1,blank());
        if prior.a==v {return Network{..s,points:points,live:s.live.set(key,0)};}
        return Network{..s,points:points};
    }
    let row=Link{a:u,b:v,key:key};
    return Network{points:points,links:s.links.push(row),size:s.size+1,live:s.live.set(key,s.size+1)};
}
fn expose(e:p.Edge,other:List<p.Edge>,first:Bool,s:Network)->Network {
    if length(s.points)>1024 {return s;}
    let knots=cuts(e,other,first);
    var a:f64=0f64;
    var result:Network=s;
    for b in knots.drop(1) {
        if (b-a)*size(e)>g.eps() && length(result.points)<=1024 {
            let mid=at(e,(a+b)/2f64);
            if p.distance(other,mid.x,mid.y,false)>= -g.eps() {result=link(result,at(e,a),at(e,b));}
        }
        a=b;
    }
    return result;
}
fn boundary(a:List<p.Edge>,b:List<p.Edge>)->Network {
    let empty=Network{points:[],links:Buffer.empty(),size:0,live:Map.empty()};
    let left=foldl(a,empty,fn(e)=>fn(s)=>expose(e,b,true,s));
    return foldl(b,left,fn(e)=>fn(s)=>expose(e,a,false,s));
}

record Path {next:Buffer<u32>,starts:List<u32>,invalid:Bool,}
fn paths(s:Network)->Path {
    var next:Buffer<u32>=buffer_fill(length(s.points),0);
    var incoming:Buffer<Bool>=buffer_fill(length(s.points),false);
    var starts:Buffer<u32>=Buffer.empty();
    var invalid:Bool=false;
    var id:u32=0;
    for e in s.links.freeze() {
        id=id+1;
        if s.live.get_or(e.key,0)==id {
            if next.at_or(e.a,0)!=0||incoming.at_or(e.b,false) {invalid=true;}
            next=next.set(e.a,e.b+1);
            incoming=incoming.set(e.b,true);
            starts=starts.push(e.a);
        }
    }
    return Path{next:next,starts:starts.freeze(),invalid:invalid};
}
record Walk {next:Buffer<u32>,vertex:u32,ring:Buffer<p.UV>,done:Bool,error:Bool,}
fn follow(start:u32,points:List<p.UV>,w:Walk)->Walk {
    let dest=w.next.at_or(w.vertex,0);
    if dest==0 {return Walk{..w,done:true,error:true};}
    return Walk{next:w.next.set(w.vertex,0),vertex:dest-1,ring:w.ring.push(p.get(points,w.vertex)),
        done:dest==start+1,error:false};
}
fn outside(points:List<p.UV>,path:Path)->g.Ring {
    if path.invalid {return g.reject("Fitted exterior outlines cannot pinch or touch at a point");}
    var next:Buffer<u32>=path.next;
    var exterior:List<p.UV>=[];
    var total:u32=0;
    var error:Bool=false;
    for start in path.starts {
        if !error && next.at_or(start,0)>0 {
            let seed=Walk{next:next,vertex:start,ring:Buffer.empty(),done:false,error:false};
            let end=repeat_until(length(points),seed,fn(w)=>w.done,fn(i)=>fn(w)=>follow(start,points,w));
            next=end.next;
            error=end.error||!end.done;
            let ring=end.ring.freeze();
            if area(p.ring(ring))>g.eps() {exterior=ring;total=total+1;}
        }
    }
    if error {return g.reject("Fitted exterior outline could not be closed");}
    if total!=1 {return g.reject("The required region and outline must form one connected exterior");}
    return simple(exterior);
}
fn badDistance(edges:List<p.Edge>)->Bool {return length(edges.filter(fn(e)=>!is_finite(e.squared)))>0;}
pub fn fit(outline:List<p.UV>,required:List<p.UV>,guarded:Bool)->g.Ring {
    let authored=simple(outline);
    if authored.error!=""||!guarded {return authored;}
    let band=simple(required);
    if band.error!="" {return band;}
    if length(authored.points)>128||length(band.points)>128 {
        return g.reject("Fitted outlines need at most 128 points per input");
    }
    let a=p.ring(authored.points);
    let b=p.ring(band.points);
    if badDistance(a)||badDistance(b) {return g.reject("Profile edges must have a finite length");}
    let state=boundary(a,b);
    if length(state.points)>1024 {return g.reject("Fitted outline exceeds its point budget");}
    let points=state.points;
    return outside(points,paths(state));
}
