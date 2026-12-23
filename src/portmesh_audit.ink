module StudioMeshAudit;
import "geometry_math.ink" as m;
import "geometry_profile.ink" as profile;
import "geometry_spatial.ink" as s;
import "portmesh_core.ink" as core;
import "rig.ink" as r;

// The order of visits is observable when a pair budget runs out. Build the
// same median tree as the static index, retaining original rank for ties.
record Node {ids:List<u32>,bounds:s.Box,left:u32,right:u32,}
record Build {nodes:Buffer<Node>,cursor:u32,size:u32,}
fn emptyBox()->s.Box {return s.Box{min:r.zero(),max:r.zero()};}
fn leaf(ids:List<u32>)->Node {return Node{ids:ids,bounds:emptyBox(),left:0,right:0};}
fn expandNode(state:Build,boxes:List<s.Box>)->Build {
    let ids=state.nodes.at_or(state.cursor,leaf([])).ids;
    let rows=ids.map(fn(i)=>s.Row{bounds:boxes.at_or(i,emptyBox()),rank:f64_from_u32(i)});
    let split=s.branch(rows,false);
    let internal=length(split.left)>0;
    let current=Node{ids:if internal {[]} else {ids},bounds:split.bounds,
        left:if internal {state.size} else {0},right:if internal {state.size+1} else {0}};
    var nodes:Buffer<Node>=state.nodes.set(state.cursor,current);
    if internal {
        nodes=nodes.push(leaf(split.left.map(fn(i)=>ids.at_or(i,0))));
        nodes=nodes.push(leaf(split.right.map(fn(i)=>ids.at_or(i,0))));
    }
    return Build{nodes:nodes,cursor:state.cursor+1,size:if internal {state.size+2} else {state.size}};
}
fn build(boxes:List<s.Box>)->List<Node> {
    let n=length(boxes);
    if n==0 {return [];}
    let start=Build{nodes:buffer([leaf(profile.indices(n))]),cursor:0,size:1};
    return repeat_until(n+n,start,fn(b)=>b.cursor==b.size,fn(i)=>fn(b)=>expandNode(b,boxes)).nodes.freeze();
}
record Part {ids:List<u32>,corners:List<u32>,face:u32,}
// A tessellation diagonal cannot exempt an adjacent polygon from contact.
fn sides(t:Part,rings:List<List<u32>>)->List<u32> {
    let ring=rings.at_or(t.face,[]);
    return t.corners.map_indexed(fn(i)=>fn(a)=>boundary(a,t.corners.at_or(if i==2 {0} else {i+1},0),ring));
}
fn boundary(i:u32,j:u32,ring:List<u32>)->u32 {
    if i+1==j || (i+1==length(ring) && j==0) {return ring.at_or(i,0);}
    if j+1==i || (j+1==length(ring) && i==0) {return ring.at_or(j,0);}
    return 0;
}
record Mesh {rings:List<List<u32>>,positions:List<r.Point>,triangles:List<Part>,vertices:List<Bool>,faces:List<Bool>,}
record Settings {duplicates:f64,intersections:f64,slivers:f64,cap:u32,limit:u32,}
record Hit {a:u32,b:u32,kind:u32,p:r.Point,distance:f64,}
record Collection {hits:Buffer<Hit>,total:u32,checked:u32,complete:Bool,}
record Findings {hits:List<Hit>,total:u32,checked:u32,complete:Bool,truncated:Bool,}
record Query {boxes:List<s.Box>,planes:List<core.HealthPlane>,scope:List<Bool>,owners:List<u32>,
    eps:f64,cap:u32,limit:u32,}
fn initial()->Collection {return Collection{hits:Buffer.empty(),total:0,checked:0,complete:true};}
fn finish(c:Collection,limit:u32)->Findings {
    return Findings{hits:c.hits.freeze(),total:c.total,checked:c.checked,complete:c.complete,truncated:c.total>limit};
}
fn collect(c:Collection,h:Hit,limit:u32)->Collection {
    let hits=if c.total<limit {c.hits.push(h)} else {c.hits};
    return Collection{..c,hits:hits,total:c.total+1};
}
fn testPair(q:Query,i:u32,j:u32,c:Collection)->Collection {
    let same=q.owners.at_or(i,i)==q.owners.at_or(j,j);
    let mode=core.pairState(i,j,q.scope.at_or(j,true),same,c.checked,q.cap);
    if mode==0 {return c;}
    if mode==2 {return Collection{..c,complete:false};}
    let next=Collection{..c,checked:c.checked+1};
    if length(q.planes)==0 {
        let d=core.duplicateDistance(q.boxes.at_or(i,emptyBox()).min,q.boxes.at_or(j,emptyBox()).min,q.eps);
        if d<0f64 {return next;}
        return collect(next,Hit{a:if i<j {i} else {j},b:if i<j {j} else {i},kind:0,p:r.zero(),distance:d},q.limit);
    }
    let empty=core.HealthPlane{points:[],ids:[],edges:[],normal:r.zero(),inward:[],area:0f64,quality:0f64};
    let contact=core.crossing(q.planes.at_or(i,empty),q.planes.at_or(j,empty),q.eps);
    if contact.kind==0 {return next;}
    return collect(next,Hit{a:i,b:j,kind:contact.kind,p:contact.point,distance:0f64},q.limit);
}
record Visit {stack:Buffer<u32>,top:u32,c:Collection,}
fn visit(v:Visit,tree:List<Node>,q:Query,box:s.Box,i:u32)->Visit {
    let pos=v.top-1;
    let node=tree.at_or(v.stack.at_or(pos,0),leaf([]));
    if !s.overlap(box,node.bounds) {return Visit{..v,top:pos};}
    if node.left!=0 {
        return Visit{..v,top:v.top+1,stack:v.stack.set(pos,node.right).set(v.top,node.left)};
    }
    var c:Collection=v.c;
    for j in node.ids {
        if c.complete && s.overlap(box,q.boxes.at_or(j,emptyBox())) {c=testPair(q,i,j,c);}
    }
    return Visit{..v,top:pos,c:c};
}
fn scan(q:Query)->Findings {
    let tree=build(q.boxes);
    var c:Collection=initial();
    for i in profile.indices(length(q.boxes)) {
        if c.complete && q.scope.at_or(i,true) {
            let box=s.expand(q.boxes.at_or(i,emptyBox()),q.eps);
            let start=Visit{stack:buffer_fill(32,0),top:1,c:c};
            c=repeat_until(length(tree),start,fn(v)=>v.top==0 || !v.c.complete,fn(k)=>fn(v)=>visit(v,tree,q,box,i)).c;
        }
    }
    return finish(c,q.limit);
}
fn slivers(planes:List<f64>,scope:List<Bool>,cfg:Settings)->Findings {
    var c:Collection=initial();
    var i:u32=0;
    for plane in planes {
        if scope.at_or(i,true) && plane<cfg.slivers {
            c=collect(c,Hit{a:i,b:0,kind:0,p:r.zero(),distance:plane},cfg.limit);
        }
        i=i+1;
    }
    return finish(c,cfg.limit);
}
fn edgeFindings(flags:List<u32>,code:u32,limit:u32)->Findings {
    var c:Collection=initial();
    var i:u32=0;
    for flag in flags {
        if flag==code {c=collect(c,Hit{a:i,b:0,kind:0,p:r.zero(),distance:0f64},limit);}
        i=i+1;
    }
    return finish(c,limit);
}
record Report {duplicates:Findings,slivers:Findings,contacts:Findings,winding:Findings,nonManifold:Findings,complete:Bool,}
record Analysis {flags:List<u32>,qualities:List<f64>,scope:List<Bool>,duplicates:Findings,contacts:Findings,}
pub fn analyze(mesh:Mesh,edges:List<core.EdgeCheck>,domain:u32,selected:List<Bool>,cfg:Settings)->Analysis {
    let flags=core.edgeIssues(edges,domain,selected);
    let points=mesh.positions.map(fn(p)=>s.Box{min:p,max:p});
    let duplicates=scan(Query{boxes:points,planes:[],scope:mesh.vertices,owners:[],eps:cfg.duplicates,cap:cfg.cap,limit:cfg.limit});
    let raster=mesh.positions.map(fn(p)=>r.point(f64_from_f32(f32_from_f64(p.x)),f64_from_f32(f32_from_f64(p.y)),f64_from_f32(f32_from_f64(p.z))));
    let planes=mesh.triangles.map(fn(t)=>core.healthPlane(t.ids.map(fn(i)=>raster.at_or(i,r.zero())),t.ids,sides(t,mesh.rings)));
    let owners=mesh.triangles.map(fn(t)=>t.face);
    let scope=owners.map(fn(f)=>mesh.faces.at_or(f,true));
    let contacts=scan(Query{boxes:planes.map(fn(t)=>s.boxOf(t.points)),planes:planes,scope:scope,owners:owners,
        eps:cfg.intersections,cap:cfg.cap,limit:cfg.limit});
    return Analysis{flags:flags,qualities:planes.map(fn(t)=>t.quality),scope:scope,duplicates:duplicates,contacts:contacts};
}
fn restrict(f:Findings,n:u32)->Findings {
    return Findings{..f,hits:if length(f.hits)>n {f.hits.take(n)} else {f.hits},truncated:f.total>n};
}
pub fn classify(a:Analysis,cfg:Settings)->Report {
    let duplicates=restrict(a.duplicates,cfg.limit);
    let contacts=restrict(a.contacts,cfg.limit);
    let flags=a.flags;
    return Report{duplicates:duplicates,slivers:slivers(a.qualities,a.scope,cfg),contacts:contacts,
        winding:edgeFindings(flags,2,cfg.limit),nonManifold:edgeFindings(flags,1,cfg.limit),complete:contacts.complete && duplicates.complete};
}

// Overlap candidates use the minimum corner only. A matching maximum is
// necessary too, but is checked after charging the candidate to the budget.
record Ring {points:List<r.Point>,triangles:List<List<u32>>,}
record Surface {ring:Ring,boundary:List<r.Point>,normal:r.Point,extent:s.Box,}
fn wrap(i:u32,n:u32)->u32 {return if i<n {i} else {i-n};}
fn surface(row:Ring)->Surface {
    let ps=row.points;
    let n=length(ps);
    let extent=s.boxOf(ps);
    let eps=m.dist(extent.min,extent.max)*2.220446049250313e-16f64*32f64;
    let origin=ps.at_or(0,r.zero());
    let normal=core.direction(core.polygon(ps,origin));
    var planar:Bool=true;
    var boundary:Buffer<r.Point>=Buffer.empty();
    for i in profile.indices(n) {
        let p=ps.at_or(i,r.zero());
        let d=r.dot(normal,r.sub(p,origin));
        if d>eps || d<0f64-eps {planar=false;}
        let prev=ps.at_or(if i==0 {n-1} else {i-1},r.zero());
        let span=r.sub(ps.at_or(wrap(i+1,n),r.zero()),prev);
        let delta=r.sub(p,prev);
        let along=r.dot(delta,span);
        if along<=0f64 || along>=r.dot(span,span) || m.len(r.cross(delta,span))>eps*m.len(span) {
            boundary=boundary.push(p);
        }
    }
    let reduced=boundary.freeze();
    return Surface{ring:row,boundary:if planar && length(reduced)>=3 {reduced} else {[]},normal:normal,extent:extent};
}
fn sameTriangle(t:List<u32>,u:List<u32>)->Bool {
    return foldl(t,true,fn(i)=>fn(ok)=>ok && (i==u.at_or(0,0) || i==u.at_or(1,0) || i==u.at_or(2,0)));
}
fn sameDiagonal(a:Ring,b:Ring,phase:u32)->Bool {
    var ok:Bool=true;
    for t in a.triangles {
        let shifted=t.map(fn(i)=>wrap(i+phase,length(a.points)));
        ok=ok && foldl(b.triangles,false,fn(u)=>fn(found)=>found || sameTriangle(shifted,u));
    }
    return ok;
}
fn separation(a:Surface,b:Surface,eps:f64)->f64 {
    let d=r.sub(a.extent.max,b.extent.max);
    if r.dot(a.normal,b.normal)<=0f64 || d.x>eps || d.x<0f64-eps || d.y>eps || d.y<0f64-eps ||
        d.z>eps || d.z<0f64-eps {return -1f64;}
    let flat=length(a.boundary)>0 && length(b.boundary)>0;
    let left=if flat {a.boundary} else {a.ring.points};
    let right=if flat {b.boundary} else {b.ring.points};
    let n=length(left);
    if n!=length(right) {return -1f64;}
    var result:f64= -1f64;
    let ids=profile.indices(n);
    for phase in ids {
        if result<0f64 {
            let far=repeat_until(n,0f64,fn(v)=>v>eps,fn(i)=>fn(v)=>r.max(v,
                m.dist(left.at_or(i,r.zero()),right.at_or(wrap(i+phase,n),r.zero()))));
            if far<=eps && (flat || sameDiagonal(a.ring,b.ring,phase)) {result=far;}
        }
    }
    return result;
}
record Review {rows:List<Surface>,tree:List<Node>,eps:f64,cap:f64,}
record Matches {parent:Buffer<u32>,distance:Buffer<f64>,checked:f64,complete:Bool,}
record Walk {stack:Buffer<u32>,top:u32,found:Matches,}
fn candidate(f:Matches,q:Review,a:Surface,box:s.Box,i:u32,j:u32)->Matches {
    if !f.complete || j<=i || f.parent.at_or(j,0)!=0 {return f;}
    let b=q.rows.at_or(j,a);
    let p=b.extent.min;
    if !s.overlap(box,s.Box{min:p,max:p}) {return f;}
    if f.checked>=q.cap {return Matches{..f,complete:false};}
    let gap=separation(a,b,q.eps);
    if gap<0f64 {return Matches{..f,checked:f.checked+1f64};}
    return Matches{complete:true,checked:f.checked+1f64,parent:f.parent.set(j,i+1),distance:f.distance.set(j,gap)};
}
fn reviewLeaf(w:Walk,q:Review,a:Surface,box:s.Box,i:u32)->Walk {
    let pos=w.top-1;
    let node=q.tree.at_or(w.stack.at_or(pos,0),leaf([]));
    if !s.overlap(box,node.bounds) {return Walk{..w,top:pos};}
    if node.left!=0 {return Walk{..w,top:w.top+1,stack:w.stack.set(pos,node.right).set(w.top,node.left)};}
    var f:Matches=w.found;
    for j in node.ids {f=candidate(f,q,a,box,i,j);}
    return Walk{..w,top:pos,found:f};
}
record Group {id:u32,matches:List<u32>,}
record ReviewResult {groups:List<Group>,distance:List<f64>,ids:List<u32>,checked:f64,complete:Bool,
    duplicates:u32,count:u32,truncated:Bool,}
pub fn review(rings:List<Ring>,eps:f64,cap:f64,limit:f64)->ReviewResult {
    let rows=rings.map(fn(row)=>surface(row));
    let tree=build(rows.map(fn(row)=>s.Box{min:row.extent.min,max:row.extent.min}));
    let q=Review{rows:rows,tree:tree,eps:eps,cap:cap};
    let n=length(rows);
    var f:Matches=Matches{parent:buffer_fill(n,0),distance:buffer_fill(n,0f64),checked:0f64,complete:true};
    var i:u32=0;
    for a in rows {
        if f.complete && f.parent.at_or(i,0)==0 {
            let box=s.expand(s.Box{min:a.extent.min,max:a.extent.min},eps);
            let start=Walk{stack:buffer_fill(32,0),top:1,found:f};
            let id=i;
            f=repeat_until(length(tree),start,fn(w)=>w.top==0 || !w.found.complete,fn(k)=>fn(w)=>reviewLeaf(w,q,a,box,id)).found;
        }
        i=i+1;
    }
    return groupReview(f,n,limit);
}
fn groupReview(f:Matches,n:u32,limit:f64)->ReviewResult {
    // Invert in authored ID order before applying the report limit.
    let owners=core.inverseLinks(f.parent.freeze().map(fn(v)=>if v==0 {[]} else {[v-1]}),n);
    var groups:Buffer<Group>=Buffer.empty();
    var ids:Buffer<u32>=Buffer.empty();
    var count:u32=0;
    var total:u32=0;
    for id in profile.indices(n) {
        let matches=owners.at_or(id,[]);
        if length(matches)>0 {
            count=count+1;
            var keep:u32=0;
            for j in matches {
                if f64_from_u32(total)<limit {ids=ids.push(j);keep=keep+1;}
                total=total+1;
            }
            if keep>0 {groups=groups.push(Group{id:id,matches:matches.take(keep)});}
        }
    }
    return ReviewResult{groups:groups.freeze(),distance:f.distance.freeze(),ids:ids.freeze(),checked:f.checked,
        complete:f.complete,duplicates:total,count:count,truncated:f64_from_u32(total)>limit};
}

// Both dissolve and tile merging check interpolation against a retained
// triangle. Preserve the separate arithmetic order for dissolve attributes.
record Channel {a:List<f64>,b:List<f64>,c:List<f64>,attribute:Bool,}
record ValueRow {point:r.Point,values:List<List<f64>>,normal:u32,}
record Mismatch {corner:u32,channel:u32,kind:u32,expected:List<f64>,distance:f64,}
fn checkChannels(channels:List<Channel>,row:ValueRow,q:core.Coordinate,tiles:Bool,i:u32,
        initial:Buffer<Mismatch>)->Buffer<Mismatch> {
    var errors:Buffer<Mismatch>=initial;
    let epsilon=if tiles {1e-9f64} else {1e-6f64};
    var j:u32=0;
    for channel in channels {
        let value=row.values.at_or(j,[]);
        let expected=core.chartBlend(channel.a,channel.b,channel.c,q.x,q.y);
        let differs=if !tiles && channel.attribute {
            core.deviates(channel.a,channel.b,channel.c,value,q.x,q.y)
        } else {core.deviation(value,expected)>epsilon};
        if differs {errors=errors.push(Mismatch{corner:i,channel:j,kind:1,expected:expected,distance:0f64});}
        j=j+1;
    }
    return errors;
}
pub fn registration(basis:core.ChartFrame,channels:List<Channel>,rows:List<ValueRow>,normals:List<u32>,
    tiles:Bool,tolerance:f64)->List<Mismatch> {
    let eps=if tiles {1e-7f64*core.chartSpan(basis,rows.map(fn(row)=>row.point))} else {tolerance};
    var errors:Buffer<Mismatch>=Buffer.empty();
    var i:u32=0;
    for row in rows {
        let q=core.coordinates(basis,row.point);
        if m.abs(q.distance)>eps {errors=errors.push(Mismatch{corner:i,channel:0,kind:0,expected:[],distance:q.distance});}
        errors=checkChannels(channels,row,q,tiles,i,errors);
        if tiles && foldl(normals,false,fn(n)=>fn(b)=>b || n!=row.normal) {
            errors=errors.push(Mismatch{corner:i,channel:0,kind:2,expected:[],distance:0f64});
        }
        i=i+1;
    }
    return errors.freeze();
}
