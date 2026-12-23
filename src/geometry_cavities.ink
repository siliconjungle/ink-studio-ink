module StudioGeometryCavities;
import "geometry_sites.ink" as s;
import "geometry_planes.ink" as order;

// An edge remembers when it became live. After deletion, reinsertion gets
// a new position. This order determines the cavity walk and flip agenda.
record Link { owners:List<u32>,born:u32, }
record Links { table:Map<u32,Link>,next:u32, }
record Mesh { faces:List<s.Triangle>,links:Links,locked:Map<u32,Bool>,work:s.Work, }
fn empty()->Link {return Link{owners:[],born:0};}
fn live(link:Link)->Bool {return length(link.owners)>0;}
record Ordered { links:Links,ids:List<u32>, }
fn ordered(links:Links)->Ordered {
    let ids=links.table.keys().filter(fn(k)=>live(links.table.get_or(k,empty())));
    let slots=order.order(ids.map(fn(k)=>f64_from_u32(links.table.get_or(k,empty()).born)));
    return Ordered{links:links,ids:slots.map(fn(i)=>s.at(ids,i))};
}
fn edit(links:Links,k:u32,owner:u32,adding:Bool)->Links {
    let prior=links.table.get_or(k,empty());
    let first=adding&&length(prior.owners)==0;
    let owners=if adding {prior.owners.concat([owner])} else {prior.owners.filter(fn(i)=>i!=owner)};
    let item=Link{owners:owners,born:if first {links.next} else {prior.born}};
    return Links{table:links.table.set(k,item),next:if first {links.next+1} else {links.next}};
}
fn update(links:Links,t:s.Triangle,i:u32,adding:Bool)->Links {
    return foldl(s.edges(t),links,fn(e)=>fn(l)=>edit(l,s.id(e),i,adding));
}
fn make(input:s.Initial)->Mesh {
    let empty=Links{table:Map.empty(),next:0};
    let links=repeat_until(length(input.triangles),empty,fn(z)=>false,
        fn(i)=>fn(z)=>update(z,input.triangles.at_or(i,s.blank()),i,true));
    return Mesh{faces:input.triangles,links:links,locked:Map.empty(),work:input.work};
}

record Portal { key:u32,next:u32, }
record Crossings { adjacent:List<List<Portal>>,first:u32,work:s.Work, }
record Found { mesh:Mesh,graph:Crossings, }
record Search { adjacent:Map<u32,List<Portal>>,first:u32,work:s.Work, }
fn collect(search:Search,faces:List<s.Triangle>,goal:s.Edge,k:u32,owners:List<u32>,locked:Bool)->Search {
    if locked||length(owners)!=2 {
        return Search{..search,work:s.fail(search.work,"Invalid crossing in a Delaunay constraint cavity")};
    }
    var first:u32=search.first;
    var adjacent:Map<u32,List<Portal>>=search.adjacent;
    for i in owners {
        if first==length(faces)&&s.member(faces.at_or(i,s.blank()),goal.a) {first=i;}
        let edges=adjacent.get_or(i,[]);
        let other=if s.at(owners,0)==i {s.at(owners,1)} else {s.at(owners,0)};
        adjacent=adjacent.set(i,edges.concat([Portal{key:k,next:other}]));
    }
    return Search{adjacent:adjacent,first:first,work:search.work};
}
fn crossings(d:s.Domain,mesh:Mesh,goal:s.Edge)->Found {
    let active=ordered(mesh.links);
    var search:Search=Search{adjacent:Map.empty(),first:length(mesh.faces),work:mesh.work};
    for k in active.ids {
        if search.work.error=="" {
            let result=s.crosses(d,goal,s.decode(k));
            search=Search{..search,work:s.charge(d,search.work,result.checks)};
            if result.yes {
                let owners=active.links.table.get_or(k,empty()).owners;
                search=collect(search,mesh.faces,goal,k,owners,mesh.locked.get_or(k,false));
            }
        }
    }
    let first=search.first;
    let work=if first==length(mesh.faces) {s.fail(search.work,"Delaunay could not enter a constraint cavity")} else {search.work};
    let rows=mesh.faces.map_indexed(fn(i)=>fn(t)=>search.adjacent.get_or(i,[]));
    return Found{mesh:Mesh{faces:mesh.faces,links:active.links,locked:mesh.locked,work:mesh.work},
        graph:Crossings{adjacent:rows,first:first,work:work}};
}
record Walk {
    left:Buffer<u32>,right:Buffer<u32>,lastLeft:u32,lastRight:u32,removed:Buffer<u32>,
    seen:Map<u32,Bool>,current:u32,previous:u32,done:Bool,work:s.Work,
}
fn advance(d:s.Domain,faces:List<s.Triangle>,goal:s.Edge,edges:Crossings,state:Walk)->Walk {
    let i=state.current;
    if state.seen.get_or(i,false) {
        return Walk{..state,work:s.fail(state.work,"Delaunay constraint walk did not reach its endpoint")};
    }
    if s.member(faces.at_or(i,s.blank()),goal.b) {
        return Walk{..state,removed:state.removed.push(i),done:true};
    }
    let available=edges.adjacent.at_or(i,[]);
    let missing=Portal{key:0,next:0};
    let first=available.at_or(0,missing);
    let portal=if first.key==state.previous {available.at_or(1,missing)} else {first};
    let key=portal.key;
    if key==0 {return Walk{..state,work:s.fail(state.work,"Delaunay could not cross a constraint cavity")};}
    return follow(d,state,goal,portal);
}
fn follow(d:s.Domain,state:Walk,goal:s.Edge,portal:Portal)->Walk {
    let e=s.decode(portal.key);
    let i=state.current;
    let leftFirst=s.facing(d,goal.a,goal.b,e.a)>0f64;
    let a=if leftFirst {e.a} else {e.b};
    let b=if leftFirst {e.b} else {e.a};
    let left=if state.lastLeft==a {state.left} else {state.left.push(a)};
    let right=if state.lastRight==b {state.right} else {state.right.push(b)};
    return Walk{left:left,right:right,lastLeft:a,lastRight:b,removed:state.removed.push(i),
        seen:state.seen.set(i,true),current:portal.next,previous:portal.key,done:false,work:s.charge(d,state.work,1)};
}
record Cavity { left:List<u32>,right:List<u32>,removed:List<u32>,work:s.Work, }
fn walk(d:s.Domain,faces:List<s.Triangle>,graph:Crossings,goal:s.Edge)->Cavity {
    let start=Walk{left:buffer([goal.a]),right:buffer([goal.a]),lastLeft:goal.a,lastRight:goal.a,
        removed:Buffer.empty(),seen:Map.empty(),current:graph.first,previous:0,done:false,work:graph.work};
    let end=repeat_until(length(faces)+1,start,fn(w)=>w.done||w.work.error!="",
        fn(i)=>fn(w)=>advance(d,faces,goal,graph,w));
    return Cavity{left:s.reversed(end.left.push(goal.b).freeze()),right:end.right.push(goal.b).freeze(),
        removed:end.removed.freeze(),work:end.work};
}

record Ear { found:Bool,index:u32,face:s.Triangle,work:s.Work, }
fn ear(d:s.Domain,ids:List<u32>,i:u32,w:s.Work)->Ear {
    let n=length(ids);
    let a=s.at(ids,rem_or(i+n-1,n,0));
    let b=s.at(ids,i);
    let c=s.at(ids,rem_or(i+1,n,0));
    let face=s.tri(a,b,c);
    var work:s.Work=s.charge(d,w,1);
    var valid:Bool=s.facing(d,a,b,c)>0f64;
    for p in ids {
        if valid && work.error=="" && !s.member(face,p) {
            let result=s.contains(d,face,p);
            work=s.charge(d,work,result.checks);
            valid=!result.yes;
        }
    }
    return Ear{found:valid,index:i,face:face,work:work};
}
record Ears { polygon:List<u32>,faces:Buffer<s.Triangle>,work:s.Work, }
fn removeEar(d:s.Domain,state:Ears)->Ears {
    let ids=state.polygon;
    let none=Ear{found:false,index:0,face:s.blank(),work:state.work};
    let result=repeat_until(length(ids),none,fn(e)=>e.found||e.work.error!="",fn(i)=>fn(e)=>ear(d,ids,i,e.work));
    if !result.found {
        return Ears{..state,work:s.fail(result.work,"Delaunay could not triangulate a constraint cavity")};
    }
    let next=ids.take(result.index).concat(ids.drop(result.index+1));
    return Ears{polygon:next,faces:state.faces.push(result.face),work:result.work};
}
record Patch { faces:List<s.Triangle>,work:s.Work, }
fn triangulate(d:s.Domain,ids:List<u32>,w:s.Work)->Patch {
    let first=Ears{polygon:ids,faces:Buffer.empty(),work:w};
    let last=repeat_until(length(ids),first,fn(e)=>length(e.polygon)<=3||e.work.error!="",
        fn(i)=>fn(e)=>removeEar(d,e));
    let row=last.polygon;
    if length(row)!=3 || last.work.error!="" {return Patch{faces:last.faces.freeze(),work:last.work};}
    let face=s.oriented(d,s.at(row,0),s.at(row,1),s.at(row,2));
    let result=if face.a==face.b {last.faces} else {last.faces.push(face)};
    return Patch{faces:result.freeze(),work:s.charge(d,last.work,1)};
}

fn replace(mesh:Mesh,ids:List<u32>,faces:List<s.Triangle>,w:s.Work)->Mesh {
    if length(ids)!=length(faces) {
        return Mesh{..mesh,work:s.fail(w,"Delaunay constraint cavity changed its triangle count")};
    }
    var links:Links=mesh.links;
    var data:Buffer<s.Triangle>=buffer(mesh.faces);
    var j:u32=0;
    for i in ids {
        links=update(links,mesh.faces.at_or(i,s.blank()),i,false);
        data=data.set(i,faces.at_or(j,s.blank()));
        j=j+1;
    }
    let next=data.freeze();
    for i in ids {links=update(links,next.at_or(i,s.blank()),i,true);}
    var work:s.Work=w;
    for k in mesh.locked.keys() {
        if !live(links.table.get_or(k,empty())) {work=s.fail(work,"Delaunay removed an earlier constraint");}
    }
    return Mesh{faces:next,links:links,locked:mesh.locked,work:work};
}
fn recover(d:s.Domain,mesh:Mesh,e:s.Edge)->Mesh {
    let found=crossings(d,mesh,e);
    let cavity=walk(d,found.mesh.faces,found.graph,e);
    if cavity.work.error!="" {return Mesh{..found.mesh,work:cavity.work};}
    let left=triangulate(d,cavity.left,cavity.work);
    let right=triangulate(d,cavity.right,left.work);
    return replace(found.mesh,cavity.removed,left.faces.concat(right.faces),right.work);
}
fn lock(d:s.Domain,mesh:Mesh,e:s.Edge)->Mesh {
    let k=s.id(e);
    let result=if live(mesh.links.table.get_or(k,empty())) {mesh} else {recover(d,mesh,e)};
    if !live(result.links.table.get_or(k,empty())) {
        return Mesh{..result,work:s.fail(result.work,"Delaunay failed to retain a constraint")};
    }
    return Mesh{..result,locked:result.locked.set(k,true)};
}
fn constrained(d:s.Domain,input:s.Initial)->Mesh {
    return repeat_until(length(input.fixed),make(input),fn(m)=>m.work.error!="",
        fn(i)=>fn(m)=>lock(d,m,input.fixed.at_or(i,s.emptyEdge())));
}
