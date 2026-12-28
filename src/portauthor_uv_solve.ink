module Studio.AuthorUVSolve;
import "portauthor_uv.ink" as u;
import "portauthor_topology.ink" as t;
import "portmesh_core.ink" as k;
import "geometry_profile.ink" as p;
import "geometry_math.ink" as g;
import "js_math.ink" as m;
import "rig.ink" as r;

record Rect {x:f64,y:f64,width:f64,height:f64,}
pub fn full()->Rect {return Rect{x:0f64,y:0f64,width:1f64,height:1f64};}
fn valid(rect:Rect)->Bool {
    return rect.x>=0f64&&rect.y>=0f64&&rect.width>0f64&&rect.height>0f64&&rect.x+rect.width<=1f64&&rect.y+rect.height<=1f64;
}
record Options {atlas:u.Atlas,rect:Option<Rect>,normal:Option<r.Point>,iterations:u32,strength:f64,protectFaces:List<String>,protectEdges:List<String>,}
pub fn defaults()->Options {
    return Options{atlas:u.atlas(1024,1024),rect:None,normal:None,iterations:64,strength:0.85f64,protectFaces:[],protectEdges:[]};
}
fn settings(o:Options,relax:Bool)->Bool {
    let a=o.atlas;
    return a.width>=8&&a.height>=8&&a.width<=4096&&a.height<=4096&&o.iterations>0&&o.iterations<=256&&o.strength>0f64&&o.strength<=1f64&&
        o.rect.fold(fn(x)=>!relax&&valid(x),fn(n)=>true)&&o.normal.fold(fn(x)=>!relax&&is_finite(g.len(x))&&g.len(x)>=1e-8f64,fn(n)=>true);
}
record Row {face:String,material:String,ids:List<String>,keys:List<u32>,positions:List<r.Point>,uv:List<k.UV>,}
record Region {rows:List<Row>,keys:List<String>,fixed:List<Bool>,original:List<k.UV>,positions:List<r.Point>,}
record Change {id:String,uv:k.UV,}
record Draft {points:List<Change>,fixed:u32,iterations:u32,delta:f64,conflicts:List<String>,}
fn xy(x:f64,y:f64)->k.UV {return k.UV{x:x,y:y};}
fn zero()->k.UV {return xy(0f64,0f64);}
fn sub(a:k.UV,b:k.UV)->k.UV {return xy(a.x-b.x,a.y-b.y);}
fn sum(a:k.UV,b:k.UV)->k.UV {return xy(a.x+b.x,a.y+b.y);}
fn mul(a:k.UV,s:f64)->k.UV {return xy(a.x*s,a.y*s);}
fn fallback()->u.Corner {return u.Corner{id:"",face:"",vertex:"",uv:zero(),weld:"",pinned:false,texel:None};}
fn row(a:u.Layout,ids:List<String>,keys:List<String>,tri:u.Triangle)->Row {
    let cs=tri.corners.map(fn(id)=>a.corners.at_or(t.slot(ids,id),fallback()));
    let materials=a.mesh.faces.map(fn(f)=>f.material);
    let material=materials.at_or(t.slot(t.faceIds(a.mesh.faces),tri.face),"");
    return Row{face:tri.face,material:material,ids:tri.corners,keys:cs.map(fn(c)=>t.slot(keys,c.weld)),
        positions:cs.map(fn(c)=>t.point(a.mesh.vertices,c.vertex)),uv:cs.map(fn(c)=>c.uv)};
}
fn fixed(a:u.Layout,faces:List<String>,o:Options,relax:Bool)->List<String> {
    var ids:List<String>=[];
    for e in a.edges {
        let rim=relax&&(e.kind!="continuous"||length(e.sides.filter(fn(s)=>t.contains(faces,s.face)))<2);
        if rim||t.contains(o.protectEdges,e.id) {
            for s in e.sides {ids=ids.concat(s.corners);}
        }
    }
    let held=a.corners.filter(fn(c)=>c.pinned||!t.contains(faces,c.face)||t.contains(o.protectFaces,c.face)||t.contains(ids,c.id));
    return held.map(fn(c)=>c.weld);
}
fn connected(a:u.Layout,fs:List<String>)->Bool {
    var links:Buffer<k.Join>=Buffer.empty();
    for e in a.edges {
        if e.kind=="continuous" {
            let ids=e.sides.map(fn(s)=>s.face);
            let x=t.slot(fs,ids.at_or(0,""));
            let y=t.slot(fs,ids.at_or(1,""));
            if x<length(fs)&&y<length(fs) {links=links.push(k.Join{a:x,b:y});}
        }
    }
    return length(fs)>0&&foldl(k.partition(length(fs),links.freeze()),true,fn(i)=>fn(ok)=>ok&&i==0);
}
fn region(a:u.Layout,fs:List<String>,o:Options,relax:Bool,tris:List<u.Triangle>)->Region {
    let keys=u.unique(a.corners.filter(fn(c)=>t.contains(fs,c.face)).map(fn(c)=>c.weld));
    let ids=a.corners.map(fn(c)=>c.id);
    let rows=tris.filter(fn(tri)=>t.contains(fs,tri.face)).map(fn(q)=>row(a,ids,keys,q));
    let held=fixed(a,fs,o,relax);
    let roots=keys.map(fn(id)=>a.corners.at_or(t.slot(ids,id),fallback()));
    let points=roots.map(fn(c)=>k.texel(c.uv,f64_from_u32(o.atlas.width),f64_from_u32(o.atlas.height)));
    return Region{rows:rows,keys:keys,fixed:keys.map(fn(id)=>t.contains(held,id)),original:points,positions:roots.map(fn(c)=>t.point(a.mesh.vertices,c.vertex))};
}
fn cross(ps:List<r.Point>)->r.Point {
    let a=ps.at_or(0,r.zero());
    return r.cross(r.sub(ps.at_or(1,r.zero()),a),r.sub(ps.at_or(2,r.zero()),a));
}
fn axis(rows:List<Row>)->r.Point {
    let normals=rows.map(fn(q)=>cross(q.positions));
    let ref=foldl(normals,r.zero(),fn(n)=>fn(best)=>if g.len(n)>g.len(best) {n} else {best});
    return foldl(normals,r.zero(),fn(n)=>fn(total)=>r.add(total,if r.dot(n,ref)<0f64 {r.scale(n,-1f64)} else {n}));
}
fn area(ps:List<k.UV>)->f64 {return k.area(k.uvAt(ps,0),k.uvAt(ps,1),k.uvAt(ps,2));}
fn mean(ps:List<k.UV>)->k.UV {
    let q=foldl(ps,zero(),fn(v)=>fn(total)=>sum(total,v));
    let n=f64_from_u32(length(ps));
    return xy(q.x/n,q.y/n);
}
fn orient(s:Region,plane:List<k.UV>)->List<k.UV> {
    let score=foldl(s.rows,0f64,fn(q)=>fn(v)=>v+area(q.keys.map(fn(i)=>k.uvAt(plane,i)))*area(q.uv));
    let ps=if score<0f64 {plane.map(fn(q)=>xy(q.x,-q.y))} else {plane};
    let center=mean(ps);
    let target=mean(s.original);
    var cosine:f64=0f64;
    var sine:f64=0f64;
    for i in p.indices(length(ps)) {
        let a=sub(k.uvAt(ps,i),center);
        let b=sub(k.uvAt(s.original,i),target);
        cosine=cosine+(a.x*b.x+a.y*b.y);
        sine=sine+(a.x*b.y-a.y*b.x);
    }
    let angle=m.atan2(sine,cosine);
    let c=m.cos(angle);
    let sn=m.sin(angle);
    return ps.map(fn(q)=>xy(q.x*c-q.y*sn,q.x*sn+q.y*c));
}
fn bounds(a:u.Atlas,q:Rect)->k.Box {
    let w=f64_from_u32(a.width);
    let h=f64_from_u32(a.height);
    return k.Box{l:q.x*w,t:q.y*h,h:(q.x+q.width)*w,b:(q.y+q.height)*h};
}
fn middle(b:k.Box)->k.UV {return xy((b.l+b.h)*0.5f64,(b.t+b.b)*0.5f64);}
fn fit(ps:List<k.UV>,target:k.Box)->List<k.UV> {
    let b=k.layoutBounds(ps);
    if b.l==b.h&&b.t==b.b {return [];}
    let sx=if b.h==b.l {1e100f64} else {(target.h-target.l)/(b.h-b.l)};
    let sy=if b.b==b.t {1e100f64} else {(target.b-target.t)/(b.b-b.t)};
    let scale=r.min(sx,sy);
    if !is_finite(scale)||scale<=1e-10f64 {return [];}
    return ps.map(fn(q)=>sum(middle(target),mul(sub(q,middle(b)),scale)));
}
fn project(s:Region,o:Options)->List<k.UV> {
    let n=g.unit(o.normal.fold(fn(v)=>v,fn(z)=>axis(s.rows)));
    let x=g.perp(n);
    let y=r.cross(n,x);
    let anchor=s.positions.at_or(0,r.zero());
    let local=s.positions.map(fn(v)=>r.sub(v,anchor));
    let plane=local.map(fn(v)=>xy(r.dot(v,x),r.dot(v,y)));
    let target=o.rect.fold(fn(q)=>bounds(o.atlas,q),fn(z)=>k.layoutBounds(s.original));
    return fit(orient(s,plane),target);
}

// Mean value coordinates from the original 3D triangles. Preserve insertion
// order when combining contributions from both sides of a shared edge.
record Link {index:u32,weight:f64,}
fn link(rows:List<Link>,i:u32,w:f64)->List<Link> {
    if length(rows.filter(fn(q)=>q.index==i))==0 {return rows.concat([Link{index:i,weight:w}]);}
    return rows.map(fn(q)=>if q.index==i {Link{index:i,weight:q.weight+w}} else {q});
}
fn adjacent(rows:List<Link>,tri:Row,i:u32)->List<Link> {
    let a=rem_or(i+1,3,0);
    let b=rem_or(i+2,3,0);
    let origin=tri.positions.at_or(i,r.zero());
    let x=r.sub(tri.positions.at_or(a,r.zero()),origin);
    let y=r.sub(tri.positions.at_or(b,r.zero()),origin);
    let lx=g.len(x);
    let ly=g.len(y);
    let product=lx*ly;
    if product==0f64 {return rows;}
    let half=g.len(r.cross(x,y))/r.max(product*1e-8f64,product+r.dot(x,y));
    return link(link(rows,tri.keys.at_or(a,0),half/lx),tri.keys.at_or(b,0),half/ly);
}
record Node {index:u32,links:List<Link>,}
fn nodes(s:Region)->List<Node> {
    let empty:List<Link>=[];
    var links:Buffer<List<Link>>=buffer_fill(length(s.keys),empty);
    for tri in s.rows {
        for i in p.indices(3) {
            let index=tri.keys.at_or(i,0);
            let prior=links.at_or(index,empty);
            links=links.set(index,adjacent(prior,tri,i));
        }
    }
    let rows=links.freeze();
    return p.indices(length(rows)).filter(fn(i)=>!s.fixed.at_or(i,true)&&length(rows.at_or(i,empty))>0)
        .map(fn(i)=>Node{index:i,links:rows.at_or(i,empty)});
}
record Solution {points:List<k.UV>,steps:u32,delta:f64,}
record Pass {points:Buffer<k.UV>,delta:f64,}
fn iterate(initial:Buffer<k.UV>,free:List<Node>,strength:f64)->Pass {
    var points:Buffer<k.UV>=initial;
    var delta:f64=0f64;
    for node in free {
        let old=points.at_or(node.index,zero());
        var total:k.UV=zero();
        var weight:f64=0f64;
        for item in node.links {
            total=sum(total,mul(points.at_or(item.index,zero()),item.weight));
            weight=weight+item.weight;
        }
        let next=sum(old,mul(sub(xy(total.x/weight,total.y/weight),old),strength));
        let shift=sub(next,old);
        points=points.set(node.index,next);
        delta=r.max(delta,m.hypot(shift.x,shift.y));
    }
    return Pass{points:points,delta:delta};
}
fn solve(s:Region,values:List<k.UV>,o:Options)->Result<Solution,String> {
    let free=nodes(s);
    let visits=foldl(free,0f64,fn(n)=>fn(total)=>total+f64_from_u32(length(n.links)));
    if visits*f64_from_u32(o.iterations)>8e6f64 {return Err("Local UV solve exceeds work budget");}
    var points:Buffer<k.UV>=Buffer.empty();
    for q in values {points=points.push(q);}
    var steps:u32=0;
    var delta:f64=0f64;
    for step in p.indices(o.iterations) {
        if length(free)>0&&(steps==0||delta>1e-5f64) {
            let pass=iterate(points,free,o.strength);
            points=pass.points;
            delta=pass.delta;
            steps=steps+1;
        }
    }
    return Ok(Solution{points:points.freeze(),steps:steps,delta:delta});
}
fn unwrap(s:Region,o:Options)->Result<Solution,String> {
    let plane=project(s,o);
    if length(plane)==0||length(s.fixed.filter(fn(v)=>v))==0 {return Ok(Solution{points:plane,steps:0,delta:0f64});}
    let offsets=plane.map_indexed(fn(i)=>fn(q)=>if s.fixed.at_or(i,true) {sub(k.uvAt(s.original,i),q)} else {zero()});
    let solved=solve(s,offsets,o)?;
    return Ok(Solution{..solved,points:plane.map_indexed(fn(i)=>fn(q)=>sum(q,k.uvAt(solved.points,i)))});
}
fn draft(a:u.Layout,s:Region,o:Options,result:Solution)->Draft {
    let n=length(s.fixed.filter(fn(x)=>x));
    var rows:Buffer<Change>=Buffer.empty();
    if length(result.points)>0 {
        for c in a.corners {
            let index=t.slot(s.keys,c.weld);
            if !s.fixed.at_or(index,true) {
                let uv=k.uvAt(result.points,index);
                rows=rows.push(Change{id:c.id,uv:xy(uv.x/f64_from_u32(o.atlas.width),uv.y/f64_from_u32(o.atlas.height))});
            }
        }
    }
    return Draft{points:rows.freeze(),fixed:n,iterations:result.steps,delta:result.delta,conflicts:if length(result.points)==0 {["degenerate-projection"]} else {[]}};
}
pub fn local(a:u.Layout,ids:List<String>,o:Options,relax:Bool)->Result<Draft,String> {
    let faces=u.select(a,"faces",ids)?;
    if !settings(o,relax)||!connected(a,faces.ids) {return Err("Expected one connected UV region and valid solver settings");}
    if !foldl(o.protectFaces,true,fn(id)=>fn(ok)=>ok&&t.contains(a.keys.faces,id))||
        !foldl(o.protectEdges,true,fn(id)=>fn(ok)=>ok&&t.contains(a.keys.edges,id)) {return Err("Unknown protected component");}
    let tris=u.triangles(a.mesh)?;
    let s=region(a,faces.ids,o,relax,tris);
    let result=(if relax {solve(s,s.original,o)} else {unwrap(s,o)})?;
    return Ok(draft(a,s,o,result));
}
