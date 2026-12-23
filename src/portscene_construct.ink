module StudioSceneConstruction;
import "portscene_raised.ink" as gen;
import "geometry_profile.ink" as profile;
import "geometry_math.ink" as geo;
import "js_math.ink" as m;
import "rig.ink" as r;

// Difference constraints are directed upper bounds. Preserve edge order so
// infeasible systems report the same negative cycle as the authored graph.
record Edge {from:u32,to:u32,bound:f64,}
record Distances {values:Map<u32,f64>,parents:Map<u32,u32>,latest:u32,}
fn relax(s:Distances,edges:List<Edge>,n:u32,reverse:Bool,initial:f64)->Distances {
    var values:Map<u32,f64>=s.values;
    var parents:Map<u32,u32>=s.parents;
    var latest:u32=n;
    var index:u32=0;
    for edge in edges {
        let a=if reverse {edge.to} else {edge.from};
        let b=if reverse {edge.from} else {edge.to};
        let candidate=values.get_or(a,initial)+edge.bound;
        if candidate<values.get_or(b,initial)-1e-8f64 {
            values=values.set(b,candidate);
            parents=parents.set(b,index);
            latest=b;
        }
        index=index+1;
    }
    return Distances{values:values,parents:parents,latest:latest};
}
fn solve(edges:List<Edge>,n:u32,reverse:Bool,witness:Bool)->Distances {
    let map:Map<u32,f64>=Map.empty();
    let start=Distances{values:map.set(0,0f64),parents:Map.empty(),latest:0};
    let initial=if witness {0f64} else {m.infinity()};
    let passes=if witness {n} else {n-1};
    return repeat_until(passes,start,fn(s)=>s.latest==n,fn(i)=>fn(s)=>relax(s,edges,n,reverse,initial));
}
record Conflict {cycle:List<u32>,total:f64,}
fn emptyEdge()->Edge {return Edge{from:0,to:0,bound:0f64};}
pub fn conflict(edges:List<Edge>,n:u32)->Conflict {
    let state=solve(edges,n,false,true);
    if state.latest==n {return Conflict{cycle:[],total:0f64};}
    var current:u32=state.latest;
    for i in profile.indices(n) {
        current=edges.at_or(state.parents.get_or(current,0),emptyEdge()).from;
    }
    let first=current;
    var cycle:List<u32>=[];
    for i in profile.indices(n) {
        if i==0 || current!=first {
            let index=state.parents.get_or(current,0);
            cycle=[index].concat(cycle);
            current=edges.at_or(index,emptyEdge()).from;
        }
    }
    return Conflict{cycle:cycle,total:foldl(cycle,0f64,fn(i)=>fn(sum)=>sum+edges.at_or(i,emptyEdge()).bound)};
}
fn preferredPosition(edges:List<Edge>,n:u32,i:u32,wanted:f64)->f64 {
    let lo= -solve(edges,n,true,false).values.get_or(i,m.infinity());
    let hi=solve(edges,n,false,false).values.get_or(i,m.infinity());
    if lo>hi {return (lo+hi)*0.5f64;}
    return m.max(lo,m.min(hi,wanted));
}
pub fn place(edges:List<Edge>,preferred:List<f64>)->List<f64> {
    var current:List<Edge>=edges;
    var result:Buffer<f64>=Buffer.empty();
    let n=length(preferred)+1;
    for k in profile.indices(n-1) {
        let i=k+1;
        let v=preferredPosition(current,n,i,preferred.at_or(k,0f64));
        current=current.concat([Edge{from:0,to:i,bound:v},Edge{from:i,to:0,bound: -v}]);
        result=result.push(if v==0f64 {0f64} else {v});
    }
    return result.freeze();
}
pub fn difference(a:f64,b:f64,limit:f64,lower:Bool)->f64 {
    let delta=a-b;
    return if lower {-limit-delta} else {limit+delta};
}

// A breadth-first walk visits each grounded component exactly once.
record Queue {items:Buffer<u32>,seen:Map<u32,Bool>,count:u32,}
fn enqueue(q:Queue,i:u32)->Queue {
    if q.seen.get_or(i,false) {return q;}
    return Queue{items:q.items.push(i),seen:q.seen.set(i,true),count:q.count+1};
}
record Contact {child:u32,next:u32,}
pub fn supported(links:List<List<u32>>,grounded:List<Bool>)->List<Bool> {
    let ids=profile.indices(length(links));
    var heads:Map<u32,u32>=Map.empty();
    var rows:Buffer<Contact>=Buffer.empty();
    var count:u32=0;
    for child in ids {
        for parent in links.at_or(child,[]) {
            if parent<length(links) {
                rows=rows.push(Contact{child:child,next:heads.get_or(parent,0)});
                count=count+1;
                heads=heads.set(parent,count);
            }
        }
    }
    let contacts=rows.freeze();
    let start=Queue{items:Buffer.empty(),seen:Map.empty(),count:0};
    let sources=ids.filter(fn(i)=>grounded.at_or(i,false));
    let seeds=foldl(sources,start,fn(i)=>fn(q)=>enqueue(q,i));
    var q:Queue=seeds;
    var index:u32=0;
    var edge:u32=0;
    // Each step processes one bearing or one incoming contact.
    for i in profile.indices(count+length(ids)) {
        if edge!=0 {
            let item=contacts.at_or(edge-1,Contact{child:0,next:0});
            q=enqueue(q,item.child);
            edge=item.next;
        } else {
            if index<q.count {
                let bearing=q.items.at_or(index,0);
                index=index+1;
                edge=heads.get_or(bearing,0);
            }
        }
    }
    var output:Buffer<Bool>=Buffer.empty();
    for i in ids {output=output.push(q.seen.get_or(i,false));}
    return output.freeze();
}
pub fn limits(run:f64,load:f64,maxSpan:f64,nominal:f64,step:f64)->List<f64> {
    let limit=maxSpan*m.min(1f64,sqrt(nominal/load));
    return [limit,m.max(1f64,ceil(run/m.min(limit*0.65f64,step)))];
}
pub fn cost(current:f64,column:Bool,height:f64,drop:f64)->f64 {
    return current+(if column {1f64} else {0f64})+height/(drop*12f64)+0.01f64;
}
record Brace {a:r.Point,b:r.Point,}
pub fn brace(top:r.Point,other:r.Point,height:f64,span:f64,braceRun:f64)->Brace {
    let run=m.min(braceRun,span*0.43f64);
    let drop=m.min(height*0.58f64,run*1.22f64);
    return Brace{a:r.point(top.x,top.y-drop,top.z),b:geo.mad(top,r.sub(other,top),run/span)};
}
pub fn chooseRule(dice:f64,total:f64,weight:f64)->Bool {return dice*total<weight;}
pub fn allowRule(dice:f64,chance:f64,exposure:f64)->Bool {return dice<chance*exposure;}
pub fn sufficient(active:List<Bool>,required:u32)->Bool {
    let zero:u32=0;
    return foldl(active,zero,fn(a)=>fn(n)=>if a {n+1} else {n})>=required;
}

pub fn det(a:List<f64>,b:List<f64>)->f64 {return gen.planar_det(a,b);}
pub fn dot(a:List<f64>,b:List<f64>)->f64 {return gen.planar_dot(a,b);}
pub fn sub(a:List<f64>,b:List<f64>)->List<f64> {return gen.planar_sub(a,b);}
pub fn distance(a:List<f64>,b:List<f64>)->f64 {return gen.planar_distance(a,b);}
pub fn cross(a:List<f64>,b:List<f64>,p:List<f64>)->f64 {return gen.planar_cross(a,b,p);}
pub fn area(points:List<List<f64>>)->f64 {
    let n=length(points);
    let origin=points.at_or(0,[]);
    var sum:f64=0f64;
    for i in profile.indices(n) {
        sum=sum+cross(origin,points.at_or(i,[]),points.at_or(rem_or(i+1,n,0),[]));
    }
    return sum*0.5f64;
}
fn between(x:f64,a:f64,b:f64)->Bool {
    return x>=m.min(a,b)-1e-8f64 && x<=m.max(a,b)+1e-8f64;
}
fn contact(d:f64,a:List<f64>,b:List<f64>,p:List<f64>)->Bool {
    return m.abs(d)<=1e-8f64*distance(a,b) &&
        between(p.at_or(0,0f64),a.at_or(0,0f64),b.at_or(0,0f64)) &&
        between(p.at_or(1,0f64),a.at_or(1,0f64),b.at_or(1,0f64));
}
fn hits(a:List<f64>,b:List<f64>,c:List<f64>,d:List<f64>)->Bool {
    let u=cross(a,b,c);
    let v=cross(a,b,d);
    let s=cross(c,d,a);
    let t=cross(c,d,b);
    return (u*v<0f64 && s*t<0f64) || contact(u,a,b,c) || contact(v,a,b,d) || contact(s,c,d,a) || contact(t,c,d,b);
}
record Line {a:List<f64>,b:List<f64>,ring:u32,ordinal:u32,count:u32,}
pub fn intersects(edges:List<Line>)->Bool {
    var found:Bool=false;
    var i:u32=0;
    for a in edges {
        var j:u32=0;
        for b in edges {
            if !found && j>i {
                let adjacent=a.ring==b.ring && (b.ordinal==a.ordinal+1 || b.ordinal+1==a.ordinal+a.count);
                if !adjacent && hits(a.a,a.b,b.a,b.b) {found=true;}
            }
            j=j+1;
        }
        i=i+1;
    }
    return found;
}
record Ring {indices:List<u32>,sources:List<u32>,valid:Bool,}
pub fn oriented(points:List<List<f64>>,reverse:Bool)->Ring {
    let n=length(points);
    let ids=profile.indices(n);
    let order=ids.map(fn(i)=>if reverse {n-1-i} else {i});
    let source=ids.map(fn(i)=>if reverse {rem_or(2*n-i-2,n,0)} else {i});
    let ps=order.map(fn(i)=>points.at_or(i,[]));
    var valid:Bool=true;
    for i in ids {
        let a=ps.at_or(i,[]);
        let b=ps.at_or(rem_or(i+1,n,0),[]);
        let c=ps.at_or(rem_or(i+2,n,0),[]);
        if distance(a,b)<=1e-8f64 || (m.abs(cross(a,b,c))<1e-8f64*1e-8f64 && dot(sub(b,a),sub(c,b))<0f64) {valid=false;}
    }
    return Ring{indices:order,sources:source,valid:valid};
}
record Rect {min:List<f64>,max:List<f64>,}
pub fn bounds(points:List<List<f64>>)->Rect {
    var x0:f64=m.infinity();
    var y0:f64=m.infinity();
    var x1:f64= -m.infinity();
    var y1:f64= -m.infinity();
    for p in points {
        x0=m.min(x0,p.at_or(0,0f64));
        y0=m.min(y0,p.at_or(1,0f64));
        x1=m.max(x1,p.at_or(0,0f64));
        y1=m.max(y1,p.at_or(1,0f64));
    }
    return Rect{min:[x0,y0],max:[x1,y1]};
}
pub fn signed(distances:List<f64>)->f64 {
    var d:f64=distances.at_or(0,0f64);
    for i in profile.indices(length(distances)-1) {d=m.max(d,-distances.at_or(i+1,0f64));}
    return d;
}
pub fn pad(box:Rect,d:f64)->Rect {
    return Rect{min:box.min.map(fn(x)=>x-d),max:box.max.map(fn(x)=>x+d)};
}
pub fn offset(a:f64,d:f64)->f64 {return a-d;}
pub fn extrusion(a:f64,y:f64,lo:f64,hi:f64)->f64 {
    let b=m.max(lo-y,y-hi);
    return m.min(m.max(a,b),0f64)+m.hypot(m.max(0f64,a),m.max(0f64,b));
}
pub fn speed(angle:f64)->f64 {return 1f64/m.tan(angle);}
pub fn meet(a:List<f64>,b:List<f64>,u:f64,v:f64,d:f64)->List<f64> {
    return [(u*b.at_or(1,0f64)-a.at_or(1,0f64)*v)/d,(a.at_or(0,0f64)*v-u*b.at_or(0,0f64))/d];
}
pub fn roofHeight(n:List<f64>,p:List<f64>,c:f64,speed:f64)->f64 {return m.max(0f64,(dot(n,p)-c)/speed);}
pub fn roofDistance(sd:f64,y:f64,top:f64,thickness:f64)->f64 {return m.max(sd,m.max(y-top,top-y-thickness));}
