module StudioGeometrySites;
import "geometry_planes.ink" as order;
import "geometry_exact.ink" as exact;
import "js_math.ink" as math;

record Domain { points:List<List<f64>>,maxChecks:u32,maxFlips:u32, }
record Work { checks:u32,flips:u32,error:String, }
record Edge { a:u32,b:u32, }
record Triangle { a:u32,b:u32,c:u32, }
record Decision { yes:Bool,checks:u32, }
record Initial { triangles:List<Triangle>,edges:List<Edge>,fixed:List<Edge>,work:Work, }
record Constraints { fixed:List<Edge>,work:Work, }

fn start()->Work {return Work{checks:0,flips:0,error:""};}
fn fail(work:Work,message:String)->Work {
    if work.error!="" {return work;}
    return Work{..work,error:message};
}
fn charge(domain:Domain,work:Work,cost:u32)->Work {
    if work.error!="" {return work;}
    if work.checks+cost>domain.maxChecks {return fail(work,"Delaunay exceeds its predicate budget");}
    return Work{..work,checks:work.checks+cost};
}
fn point(d:Domain,i:u32)->List<f64> {return d.points.at_or(i,[]);}
fn axis(d:Domain,i:u32,k:u32)->f64 {return point(d,i).at_or(k,0f64);}
fn facing(d:Domain,a:u32,b:u32,c:u32)->f64 {
    if a==b || a==c || b==c {return 0f64;}
    return exact.facing2(point(d,a),point(d,b),point(d,c));
}
fn circle(d:Domain,tri:Triangle,i:u32)->f64 {
    return exact.incircle(point(d,tri.a),point(d,tri.b),point(d,tri.c),point(d,i));
}
fn directed(a:u32,b:u32)->Edge {return Edge{a:a,b:b};}
fn edge(a:u32,b:u32)->Edge {return if a<b {directed(a,b)} else {directed(b,a)};}
fn emptyEdge()->Edge {return directed(0,0);}
fn key(a:u32,b:u32)->u32 {
    let e=edge(a,b);
    return e.a*8192+e.b;
}
fn id(e:Edge)->u32 {return key(e.a,e.b);}
fn decode(k:u32)->Edge {return directed(quot_or(k,8192,0),rem_or(k,8192,0));}
fn tri(a:u32,b:u32,c:u32)->Triangle {return Triangle{a:a,b:b,c:c};}
fn blank()->Triangle {return tri(0,0,0);}
fn edges(t:Triangle)->List<Edge> {return [directed(t.a,t.b),directed(t.b,t.c),directed(t.c,t.a)];}
fn member(t:Triangle,i:u32)->Bool {return t.a==i||t.b==i||t.c==i;}
fn oriented(d:Domain,a:u32,b:u32,c:u32)->Triangle {
    let direction=facing(d,a,b,c);
    if direction>0f64 {return tri(a,b,c);}
    return if direction<0f64 {tri(b,a,c)} else {blank()};
}
fn test(yes:Bool,checks:u32)->Decision {return Decision{yes:yes,checks:checks};}
fn contains(d:Domain,t:Triangle,i:u32)->Decision {
    if facing(d,t.a,t.b,i)<0f64 {return test(false,1);}
    if facing(d,t.b,t.c,i)<0f64 {return test(false,2);}
    return test(facing(d,t.c,t.a,i)>=0f64,3);
}
fn crosses(d:Domain,e:Edge,f:Edge)->Decision {
    if e.a==f.a || e.a==f.b || e.b==f.a || e.b==f.b {return test(false,0);}
    if facing(d,e.a,e.b,f.a)*facing(d,e.a,e.b,f.b)>=0f64 {return test(false,2);}
    return test(facing(d,f.a,f.b,e.a)*facing(d,f.a,f.b,e.b)<0f64,4);
}
fn sortAxis(d:Domain,ids:List<u32>,k:u32)->List<u32> {
    let keys=ids.map(fn(i)=>axis(d,i,k));
    return order.order(keys).map(fn(i)=>ids.at_or(i,0));
}
fn reversed(ids:List<u32>)->List<u32> {
    return ids.map_indexed(fn(i)=>fn(v)=>ids.at_or(length(ids)-1-i,0));
}
fn at(ids:List<u32>,i:u32)->u32 {return ids.at_or(i,0);}
fn chain(ids:List<u32>)->List<Edge> {
    return ids.drop(1).map_indexed(fn(i)=>fn(j)=>edge(at(ids,i),j));
}
fn distinct(d:Domain,ids:List<u32>)->Bool {
    var prev:u32=at(ids,0);
    var valid:Bool=true;
    for i in ids.drop(1) {
        if axis(d,i,0)==axis(d,prev,0)&&axis(d,i,1)==axis(d,prev,1) {valid=false;}
        prev=i;
    }
    return valid;
}

// Split each requested edge at existing collinear sites before checking
// for forbidden crossings. Shared endpoints do not charge the predicate budget.
record Segments { links:Map<u32,Bool>,work:Work, }
fn addConstraint(d:Domain,ids:List<u32>,e:Edge,current:Segments)->Segments {
    if current.work.error!="" {return current;}
    let dx=math.abs(axis(d,e.b,0)-axis(d,e.a,0));
    let dy=math.abs(axis(d,e.b,1)-axis(d,e.a,1));
    let k:u32=if dx>=dy {0} else {1};
    let low=math.min(axis(d,e.a,k),axis(d,e.b,k));
    let high=math.max(axis(d,e.a,k),axis(d,e.b,k));
    let possible=ids.filter(fn(i)=>axis(d,i,k)>=low&&axis(d,i,k)<=high);
    let work=charge(d,current.work,length(possible));
    if work.error!="" {return Segments{..current,work:work};}
    let on=possible.filter(fn(i)=>facing(d,e.a,e.b,i)==0f64);
    let sorted=sortAxis(d,on,k);
    let links=foldl(chain(sorted),current.links,fn(piece)=>fn(table)=>table.set(id(piece),true));
    return Segments{links:links,work:work};
}
fn checkPair(d:Domain,e:Edge,f:Edge,w:Work)->Work {
    let result=crosses(d,e,f);
    let work=charge(d,w,result.checks);
    return if result.yes {fail(work,"Delaunay constraint segments cross away from a shared point")} else {work};
}
fn checkRow(d:Domain,fixed:List<Edge>,i:u32,w:Work)->Work {
    let e=fixed.at_or(i,emptyEdge());
    return repeat_until(length(fixed)-i-1,w,fn(v)=>v.error!="",
        fn(j)=>fn(v)=>checkPair(d,e,fixed.at_or(i+j+1,emptyEdge()),v));
}
fn constraints(d:Domain,ids:List<u32>,input:List<Edge>)->Constraints {
    let first=Segments{links:Map.empty(),work:start()};
    let segments=foldl(input,first,fn(e)=>fn(s)=>addConstraint(d,ids,e,s));
    let fixed=segments.links.keys().sort().map(fn(k)=>decode(k));
    let checks=repeat_until(length(fixed),segments.work,fn(w)=>w.error!="",fn(i)=>fn(w)=>checkRow(d,fixed,i,w));
    return Constraints{fixed:fixed,work:checks};
}
fn straight(d:Domain,ids:List<u32>)->Decision {
    let n=length(ids);
    if n<3 {return test(true,0);}
    let a=at(ids,0);
    let b=at(ids,n-1);
    return repeat_until(n,test(true,0),fn(s)=>!s.yes,fn(i)=>fn(s)=>test(facing(d,a,b,at(ids,i))==0f64,i+1));
}

// A monotone chain establishes a counterclockwise outer fan. Interior
// sites then split the one or two triangles containing their location.
record Hull { ids:Buffer<u32>,used:u32,work:Work,done:Bool, }
record Side { ids:List<u32>,work:Work, }
fn examine(d:Domain,h:Hull,i:u32)->Hull {
    let a=h.ids.at_or(h.used-2,0);
    let b=h.ids.at_or(h.used-1,0);
    let turn=facing(d,a,b,i)>0f64;
    return Hull{ids:h.ids,used:if turn {h.used} else {h.used-1},work:charge(d,h.work,1),done:turn};
}
fn append(d:Domain,h:Hull,i:u32)->Hull {
    let n=h.used;
    let top=repeat_until(n,h,fn(s)=>s.used<2||s.done||s.work.error!="",fn(j)=>fn(s)=>examine(d,s,i));
    let index=top.used;
    return Hull{ids:top.ids.set(index,i),used:index+1,work:top.work,done:false};
}
fn hullSide(d:Domain,ids:List<u32>,w:Work)->Side {
    let empty=Hull{ids:buffer_fill(length(ids),0),used:0,work:w,done:false};
    let result=foldl(ids,empty,fn(i)=>fn(h)=>append(d,h,i));
    return Side{ids:result.ids.freeze().take(result.used-1),work:result.work};
}
record Fan { triangles:List<Triangle>,work:Work, }
fn toggle(perimeter:List<Edge>,e:Edge)->List<Edge> {
    let kept=perimeter.filter(fn(q)=>id(q)!=id(e));
    return if length(kept)==length(perimeter) {kept.concat([e])} else {kept};
}
fn insert(d:Domain,i:u32,fan:Fan)->Fan {
    if fan.work.error!="" {return fan;}
    var kept:Buffer<Triangle>=Buffer.empty();
    var perimeter:List<Edge>=[];
    var work:Work=fan.work;
    for t in fan.triangles {
        if work.error=="" {
            let hit=contains(d,t,i);
            work=charge(d,work,hit.checks);
            if hit.yes {perimeter=foldl(edges(t),perimeter,fn(e)=>fn(row)=>toggle(row,e));}
            else {kept=kept.push(t);}
        }
    }
    if length(perimeter)==0 {work=fail(work,"Delaunay lost a site during insertion");}
    for e in perimeter {
        work=charge(d,work,1);
        let t=oriented(d,e.a,e.b,i);
        if t.a!=t.b {kept=kept.push(t);}
    }
    return Fan{triangles:kept.freeze(),work:work};
}
fn triangulate(d:Domain,ids:List<u32>,work:Work)->Fan {
    let left=hullSide(d,ids,work);
    let right=hullSide(d,reversed(ids),left.work);
    let hull=left.ids.concat(right.ids);
    let empty:Map<u32,Bool>=Map.empty();
    let used=foldl(hull,empty,fn(i)=>fn(table)=>table.set(i,true));
    let triangles=hull.drop(2).map_indexed(fn(i)=>fn(c)=>tri(at(hull,0),at(hull,i+1),c));
    let first=Fan{triangles:triangles,work:right.work};
    return foldl(ids.filter(fn(i)=>!used.get_or(i,false)),first,fn(i)=>fn(fan)=>insert(d,i,fan));
}
pub fn initial(d:Domain,input:List<Edge>)->Initial {
    let ids=sortAxis(d,sortAxis(d,order.indices(length(d.points)),1),0);
    let empty=Initial{triangles:[],edges:[],fixed:[],work:start()};
    if !distinct(d,ids) {return Initial{..empty,work:fail(start(),"Delaunay needs distinct planar points")};}
    let links=constraints(d,ids,input);
    if links.work.error!="" {return Initial{..empty,work:links.work};}
    let line=straight(d,ids);
    let w=charge(d,links.work,line.checks);
    if line.yes||w.error!="" {return Initial{..empty,edges:chain(ids),fixed:links.fixed,work:w};}
    let fan=triangulate(d,ids,w);
    return Initial{..empty,triangles:fan.triangles,fixed:links.fixed,work:fan.work};
}
