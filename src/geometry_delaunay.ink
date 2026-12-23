module StudioGeometryDelaunay;
import "geometry_sites.ink" as s;
import "geometry_cavities.ink" as c;

// Mutable storage belongs to a single edge-flip agenda. Each successful
// change revisits the new diagonal and its four neighboring edges in order.
record Agenda {
    faces:Buffer<s.Triangle>,links:c.Links,locked:Map<u32,Bool>,
    queue:Buffer<u32>,head:u32,end:u32,work:s.Work,
}
record Change { edge:s.Edge,i:u32,j:u32,x:u32,y:u32,first:s.Triangle,second:s.Triangle, }
fn opposite(t:s.Triangle,e:s.Edge)->u32 {
    if t.a!=e.a && t.a!=e.b {return t.a;}
    return if t.b!=e.a && t.b!=e.b {t.b} else {t.c};
}
fn enqueue(queue:Buffer<u32>,change:Change)->Buffer<u32> {
    let x=change.x;
    let y=change.y;
    let a=change.edge.a;
    let b=change.edge.b;
    return queue.push(s.key(x,y)).push(s.key(x,a)).push(s.key(x,b)).push(s.key(y,a)).push(s.key(y,b));
}
fn flip(d:s.Domain,state:Agenda,change:Change)->Agenda {
    if state.work.flips>=d.maxFlips {
        return Agenda{..state,work:s.fail(state.work,"Delaunay exceeds its edge-flip budget")};
    }
    let i=change.i;
    let j=change.j;
    let first=s.oriented(d,change.x,change.y,change.edge.a);
    let second=s.oriented(d,change.y,change.x,change.edge.b);
    let removed=c.update(c.update(state.links,change.first,i,false),change.second,j,false);
    let links=c.update(c.update(removed,first,i,true),second,j,true);
    let work=s.charge(d,s.Work{..state.work,flips:state.work.flips+1},2);
    return Agenda{faces:state.faces.set(i,first).set(j,second),links:links,locked:state.locked,
        queue:enqueue(state.queue,change),head:state.head,end:state.end+5,work:work};
}
fn legalize(d:s.Domain,state:Agenda,change:Change)->Agenda {
    let x=change.x;
    let y=change.y;
    if c.live(state.links.table.get_or(s.key(x,y),c.empty())) {return state;}
    let w=s.charge(d,state.work,2);
    if w.error!="" || s.facing(d,x,y,change.edge.a)*s.facing(d,x,y,change.edge.b)>=0f64 {
        return Agenda{..state,work:w};
    }
    let next=Agenda{..state,work:s.charge(d,w,1)};
    if next.work.error!="" || s.circle(d,change.first,y)<=0f64 {return next;}
    return flip(d,next,change);
}
fn visit(d:s.Domain,state:Agenda)->Agenda {
    let key=state.queue.at_or(state.head,0);
    let next=Agenda{..state,head:state.head+1};
    let owners=next.links.table.get_or(key,c.empty()).owners;
    if length(owners)!=2 || next.locked.get_or(key,false) {return next;}
    let e=s.decode(key);
    let i=s.at(owners,0);
    let j=s.at(owners,1);
    let first=next.faces.at_or(i,s.blank());
    let second=next.faces.at_or(j,s.blank());
    let change=Change{edge:e,i:i,j:j,x:opposite(first,e),y:opposite(second,e),first:first,second:second};
    return legalize(d,next,change);
}
fn optimize(d:s.Domain,mesh:c.Mesh,fixed:List<s.Edge>)->s.Initial {
    let ordered=c.ordered(mesh.links);
    let n=length(ordered.ids);
    let start=Agenda{faces:buffer(mesh.faces),links:ordered.links,locked:mesh.locked,
        queue:buffer(ordered.ids),head:0,end:n,work:mesh.work};
    let end=repeat_until(n+5*d.maxFlips,start,fn(a)=>a.head>=a.end||a.work.error!="",fn(i)=>fn(a)=>visit(d,a));
    let keys=end.links.table.keys().filter(fn(k)=>c.live(end.links.table.get_or(k,c.empty())));
    return s.Initial{triangles:end.faces.freeze(),edges:keys.sort().map(fn(k)=>s.decode(k)),fixed:fixed,work:end.work};
}
pub fn delaunay(d:s.Domain,links:List<s.Edge>)->s.Initial {
    let input=s.initial(d,links);
    if input.work.error!="" || length(input.triangles)==0 {return input;}
    return optimize(d,c.constrained(d,input),input.fixed);
}

// Hole boundaries are independent of ring orientation. Test each triangle
// centroid against the original ring edges, before collinear edge splitting.
fn boundary(sizes:List<u32>)->List<s.Edge> {
    var out:Buffer<s.Edge>=Buffer.empty();
    var start:u32=0;
    for n in sizes {
        var i:u32=0;
        for unused in buffer_fill(n,0).freeze() {
            out=out.push(s.directed(start+i,start+rem_or(i+1,n,0)));
            i=i+1;
        }
        start=start+n;
    }
    return out.freeze();
}
fn centroid(d:s.Domain,t:s.Triangle,axis:u32)->f64 {
    return (s.axis(d,t.a,axis)+s.axis(d,t.b,axis)+s.axis(d,t.c,axis))/3f64;
}
fn crosses(d:s.Domain,edge:s.Edge,x:f64,y:f64)->Bool {
    let ay=s.axis(d,edge.b,1);
    let by=s.axis(d,edge.a,1);
    if (ay>y)==(by>y) {return false;}
    let ax=s.axis(d,edge.b,0);
    let bx=s.axis(d,edge.a,0);
    return x<(bx-ax)*(y-ay)/(by-ay)+ax;
}
fn interior(d:s.Domain,links:List<s.Edge>,t:s.Triangle)->Bool {
    let x=centroid(d,t,0);
    let y=centroid(d,t,1);
    return foldl(links,false,fn(e)=>fn(odd)=>odd!=crosses(d,e,x,y));
}
pub fn polygon(d:s.Domain,sizes:List<u32>)->s.Initial {
    let links=boundary(sizes);
    let result=delaunay(d,links);
    if result.work.error!="" {return result;}
    return s.Initial{..result,triangles:result.triangles.filter(fn(t)=>interior(d,links,t)),edges:[]};
}
