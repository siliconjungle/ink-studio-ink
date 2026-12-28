module Studio.AuthorUVPack;
import "portauthor_uv.ink" as u;
import "portauthor_topology.ink" as t;
import "portauthor_uv_solve.ink" as s;
import "portauthor_uv_pages.ink" as pages;
import "portmesh_core.ink" as k;
import "geometry_math.ink" as g;
import "geometry_profile.ink" as p;
import "portsky_order.ink" as order;
import "rig.ink" as r;

record Options {atlas:u.Atlas,texelsPerUnit:f64,densityTolerance:f64,maxStretch:f64,seamAngle:f64,
    gutter:u32,maxTiles:u32,columns:u32,reserved:List<String>,protectFaces:List<String>,protectEdges:List<String>,
    lockedMaterials:List<String>,acceptHeldDensity:Bool,maxChecks:u32,}
pub fn defaults()->Options {
    return Options{atlas:u.atlas(64,64),texelsPerUnit:16f64,densityTolerance:0.16f64,maxStretch:1.8f64,seamAngle:58f64,
        gutter:2,maxTiles:16,columns:4,reserved:[],protectFaces:[],protectEdges:[],lockedMaterials:[],acceptHeldDensity:false,maxChecks:3000000};
}
fn valid(o:Options)->Bool {
    let a=o.atlas;
    return a.width>=8&&a.height>=8&&a.width<=4096&&a.height<=4096&&o.texelsPerUnit>=0.01f64&&o.texelsPerUnit<=4096f64&&
        o.maxStretch>=1f64&&o.maxStretch<=50f64&&o.densityTolerance>=0f64&&o.densityTolerance<=1f64&&
        o.maxChecks>=1&&o.maxChecks<=16000000;
}
fn placement(o:Options)->Bool {
    return o.seamAngle>=1f64&&o.seamAngle<=180f64&&o.gutter>=1&&o.gutter<=32&&o.maxTiles>=1&&o.maxTiles<=32&&
        o.columns>=1&&o.columns<=32&&o.atlas.width>2*o.gutter+1&&o.atlas.height>2*o.gutter+1;
}
record Measure {face:String,material:String,tri:k.Tri,metric:k.Metric,}
record Report {checks:u32,complete:Bool,overlapCount:u32,failedFaces:List<String>,measurements:List<Measure>,clean:Bool,}
record Plan {layout:u.Layout,canCommit:Bool,error:String,charts:List<pages.Chart>,tiles:List<pages.Tile>,heldFaces:List<String>,
    seams:List<String>,before:Report,after:Option<Report>,work:u32,}
fn tri(q:List<k.UV>)->k.Tri {return k.Tri{a:k.uvAt(q,0),b:k.uvAt(q,1),c:k.uvAt(q,2)};}
fn measure(row:s.Row,coords:List<k.UV>)->Measure {
    let v=row.positions;
    let metric=k.metrics(v.at_or(0,r.zero()),v.at_or(1,r.zero()),v.at_or(2,r.zero()),tri(coords),true);
    return Measure{face:row.face,material:row.material,tri:tri(row.uv),metric:metric};
}
fn rows(a:u.Layout)->Result<List<s.Row>,String> {
    let triangles=u.triangles(a.mesh)?;
    let ids=a.corners.map(fn(c)=>c.id);
    return Ok(triangles.map(fn(q)=>s.row(a,ids,[],q)));
}
fn pair(x:Measure,y:Measure)->u32 {
    if x.material!=y.material||x.metric.state!=3||y.metric.state!=3 {return 0;}
    let left=k.box(x.tri);
    let right=k.box(y.tri);
    if right.l>left.h||left.l>right.h {return 0;}
    return if right.t<=left.b&&left.t<=right.b&&k.overlaps(x.tri,y.tri,1e-12f64) {2} else {1};
}
fn crossing(data:List<Measure>,budget:u32)->Report {
    var checks:u32=0;
    var count:u32=0;
    var failed:List<String>=[];
    var i:u32=0;
    for x in data {
        var j:u32=0;
        for y in data {
            let state=if j>i&&checks<=budget {pair(x,y)} else {0};
            if state>0 {checks=checks+1;}
            if state==2&&checks<=budget {
                count=count+1;
                failed=u.unique(failed.concat([x.face,y.face]));
            }
            j=j+1;
        }
        i=i+1;
    }
    return Report{checks:checks,complete:checks<=budget,overlapCount:count,failedFaces:failed,measurements:data,clean:count==0&&checks<=budget};
}
fn acceptable(m:k.Metric,o:Options,scale:f64,held:Bool)->Bool {
    let density=g.abs(m.density*scale/o.texelsPerUnit-1f64)<=o.densityTolerance+1e-10f64;
    return m.state==3&&m.stretch<=o.maxStretch+1e-10f64&&(density||(held&&o.acceptHeldDensity));
}
fn report(data:List<s.Row>,o:Options,held:List<String>)->Report {
    let metrics=data.map(fn(q)=>measure(q,q.uv.map(fn(v)=>u.texel(v,o.atlas))));
    let check=crossing(metrics,o.maxChecks);
    let bad=metrics.filter(fn(q)=>!acceptable(q.metric,o,1f64,t.contains(held,q.face)));
    let failed=u.unique(check.failedFaces.concat(bad.map(fn(q)=>q.face)));
    return Report{..check,failedFaces:failed,clean:check.clean&&length(failed)==0};
}
fn protect(a:u.Layout,o:Options)->Result<List<String>,String> {
    let faces=u.select(a,"faces",o.protectFaces)?;
    let edges=u.select(a,"edges",o.protectEdges)?;
    let pinned=a.corners.filter(fn(c)=>c.pinned).map(fn(c)=>c.face);
    let locked=a.faces.filter(fn(f)=>t.contains(o.lockedMaterials,f.material)).map(fn(f)=>f.id);
    let ids=pinned.concat(locked).concat(faces.ids).concat(edges.faces);
    let islands=a.faces.filter(fn(f)=>t.contains(ids,f.id)).map(fn(f)=>f.island);
    return Ok(t.ordered(a.faces.filter(fn(f)=>t.contains(islands,f.island)).map(fn(f)=>f.id)));
}
pub fn validate(a:u.Layout,o:Options)->Result<Report,String> {
    if !valid(o)||length(a.faces)==0||length(a.faces)>12000 {return Err("Invalid UV measurement settings");}
    let held=protect(a,o)?;
    let data=rows(a)?;
    return Ok(report(data,o,held));
}
fn normal(data:List<s.Row>)->r.Point {
    return g.unit(foldl(data,r.zero(),fn(q)=>fn(n)=>r.add(n,s.cross(q.positions))));
}
fn crease(data:List<s.Row>,edge:u.Edge,held:List<String>,angle:f64)->Bool {
    let ids=edge.sides.map(fn(q)=>q.face);
    if edge.kind!="continuous"||length(ids.filter(fn(id)=>t.contains(held,id)))>0 {return false;}
    let a=normal(data.filter(fn(q)=>q.face==ids.at_or(0,"")));
    let b=normal(data.filter(fn(q)=>q.face==ids.at_or(1,"")));
    return g.acos(r.dot(a,b))*180f64/3.141592653589793f64>=angle;
}
record Group {faces:List<String>,ids:List<String>,positions:List<r.Point>,values:List<k.UV>,rows:List<s.Row>,material:String,}
fn group(a:u.Layout,faces:List<String>,data:List<s.Row>,o:Options)->Group {
    let keys=a.corners.map(fn(c)=>c.id);
    var corners:List<u.Corner>=[];
    for id in faces {corners=corners.concat(a.corners.filter(fn(q)=>q.face==id));}
    let coords=corners.map(fn(c)=>u.texel(a.corners.at_or(t.slot(keys,c.weld),s.fallback()).uv,o.atlas));
    let members=data.filter(fn(q)=>t.contains(faces,q.face));
    return Group{faces:faces,ids:corners.map(fn(q)=>q.id),positions:corners.map(fn(q)=>t.point(a.mesh.vertices,q.vertex)),
        values:coords,rows:members,material:members.map(fn(q)=>q.material).at_or(0,"")};
}
fn planar(a:u.Layout,q:Group)->List<k.UV> {
    let n=normal(q.rows);
    var axis:r.Point=r.zero();
    for id in q.faces {
        let points=a.corners.filter(fn(c)=>c.face==id).map(fn(c)=>t.point(a.mesh.vertices,c.vertex));
        for i in p.indices(length(points)) {
            let step=r.sub(points.at_or(rem_or(i+1,length(points),0),r.zero()),points.at_or(i,r.zero()));
            let v=g.mad(step,n,-r.dot(step,n));
            if r.dot(v,v)>r.dot(axis,axis) {axis=v;}
        }
    }
    let x=g.unit(axis);
    let y=r.cross(n,x);
    let origin=q.positions.at_or(0,r.zero());
    return q.positions.map(fn(v)=>r.sub(v,origin)).map(fn(v)=>s.xy(r.dot(v,x),r.dot(v,y)));
}
fn size(span:f64,scale:f64,o:Options)->f64 {return r.max(1f64,ceil(span*scale-1e-10f64))+2f64*f64_from_u32(o.gutter);}
fn projected(q:Group,points:List<k.UV>,row:s.Row)->Measure {
    let coords=row.ids.map(fn(id)=>k.uvAt(points,t.slot(q.ids,id)));
    return measure(s.Row{..row,uv:coords},coords);
}
fn candidate(q:Group,points:List<k.UV>,method:String,o:Options)->Option<pages.Chart> {
    let data=q.rows.map(fn(row)=>projected(q,points,row));
    let world=foldl(data,0f64,fn(row)=>fn(total)=>total+row.metric.worldArea);
    let area=foldl(data,0f64,fn(row)=>fn(total)=>total+row.metric.uvArea);
    if world<=0f64||area<=0f64 {return None;}
    let scale=o.texelsPerUnit/sqrt(area/world);
    let box=k.layoutBounds(points);
    let w=size(box.h-box.l,scale,o);
    let h=size(box.b-box.t,scale,o);
    if w>=f64_from_u32(o.atlas.width)||h>=f64_from_u32(o.atlas.height) {return None;}
    return fit(q,points,method,o,data,box,w,h,scale);
}
fn fit(q:Group,points:List<k.UV>,method:String,o:Options,data:List<Measure>,box:k.Box,w:f64,h:f64,scale:f64)->Option<pages.Chart> {
    let signs=data.map(fn(x)=>x.metric.mirrored);
    if length(signs.filter(fn(v)=>v!=signs.at_or(0,false)))>0||length(data.filter(fn(x)=>!acceptable(x.metric,o,scale,false)))>0 {return None;}
    let scan=crossing(data,o.maxChecks);
    if !scan.complete {return Some(pages.Chart{..pages.blank(),checks:scan.checks});}
    if !scan.clean {return None;}
    let moved=points.map_indexed(fn(i)=>fn(v)=>s.Change{id:q.ids.at_or(i,""),uv:s.mul(s.sub(v,s.xy(box.l,box.t)),scale)});
    return Some(pages.Chart{checks:scan.checks,id:q.faces.at_or(0,""),material:q.material,faces:q.faces,method:method,points:moved,width:w,height:h,bounds:box});
}
fn chart(a:u.Layout,q:Group,o:Options)->Option<pages.Chart> {
    let source=candidate(q,q.values,"scaled-authored",o);
    if source!=None {return source;}
    let flat=candidate(q,planar(a,q),"planar",o);
    if flat!=None||length(q.ids)!=3 {return flat;}
    let origin=q.positions.at_or(0,r.zero());
    let side=r.sub(q.positions.at_or(1,r.zero()),origin);
    let diagonal=r.sub(q.positions.at_or(2,r.zero()),origin);
    let along=g.unit(side);
    let end=s.xy(r.dot(diagonal,along),-g.len(r.cross(along,diagonal)));
    return candidate(q,[s.zero(),s.xy(g.len(side),0f64),end],"intrinsic-face",o);
}
fn center(a:u.Layout,id:String)->r.Point {
    let corners=a.corners.filter(fn(c)=>c.face==id);
    let count=f64_from_u32(length(corners));
    return foldl(corners,r.zero(),fn(c)=>fn(sum)=>r.add(sum,g.divide(t.point(a.mesh.vertices,c.vertex),count)));
}
fn span(v:List<f64>)->f64 {
    let high=foldl(v,-1e30f64,fn(x)=>fn(n)=>r.max(x,n));
    let low=foldl(v,1e30f64,fn(x)=>fn(n)=>r.min(x,n));
    return high-low;
}
fn components(a:u.Layout,ids:List<String>)->List<List<String>> {
    let fs=t.ordered(ids);
    var links:Buffer<List<u32>>=Buffer.empty();
    for edge in a.edges {
        if edge.kind=="continuous" {
            let pair=edge.sides.map(fn(q)=>t.slot(fs,q.face));
            if pair.at_or(0,length(fs))<length(fs)&&pair.at_or(1,length(fs))<length(fs) {links=links.push(pair);}
        }
    }
    let groups=k.motionGroups(fs.map(fn(f)=>true),[],links.freeze(),false);
    return groups.map(fn(row)=>row.map(fn(i)=>fs.at_or(i,"")));
}
fn bisect(a:u.Layout,ids:List<String>)->List<List<String>> {
    let centers=ids.map(fn(id)=>center(a,id));
    let x=centers.map(fn(q)=>q.x);
    let y=centers.map(fn(q)=>q.y);
    let z=centers.map(fn(q)=>q.z);
    let axis=if span(x)>=r.max(span(y),span(z)) {x} else {if span(y)>=span(z) {y} else {z}};
    let sorted=order.sortedIndices(axis,p.indices(length(ids))).map(fn(i)=>ids.at_or(i,""));
    let mid=quot_or(length(ids),2,0);
    return components(a,sorted.take(mid)).concat(components(a,sorted.drop(mid)));
}
fn patches(a:u.Layout,data:List<s.Row>,o:Options,faces:List<String>)->List<pages.Chart> {
    var todo:List<List<String>>=[faces];
    var out:Buffer<pages.Chart>=Buffer.empty();
    while length(todo)>0&&out.len()<=1024 limit 24000 {
        let ids=todo.at_or(0,[]);
        let q=group(a,ids,data,o);
        let planned=chart(a,q,o);
        todo=todo.drop(1);
        if planned==None&&length(ids)>1 {
            todo=bisect(a,ids).concat(todo);
        } else {out=out.push(planned.fold(fn(c)=>c,fn(n)=>pages.blank()));}
    }
    return out.freeze();
}
fn charts(a:u.Layout,data:List<s.Row>,held:List<String>,o:Options)->List<pages.Chart> {
    var out:List<pages.Chart>=[];
    for island in a.islands {
        if t.contains(held,island.id) {
            let q=group(a,island.faces,data,o);
            out=out.concat([pages.Chart{..pages.blank(),id:island.id,material:island.material,method:"held",faces:island.faces,bounds:k.layoutBounds(q.values)}]);
        } else {
            out=out.concat(patches(a,data,o,island.faces));
        }
    }
    return out;
}
fn mapPoint(q:k.UV,at:k.UV,a:u.Atlas)->k.UV {
    return s.xy(r.sat((q.x+at.x)/f64_from_u32(a.width-1)),r.sat((q.y+at.y)/f64_from_u32(a.height-1)));
}
fn update(f:t.Face,charts:List<pages.Chart>,all:List<pages.Page>)->t.Face {
    let q=charts.filter(fn(row)=>t.contains(row.faces,f.id)).at_or(0,pages.blank());
    if q.method=="held" {return f;}
    var result:t.Face=f;
    let ids=q.points.map(fn(v)=>v.id);
    for page in all {
        for place in page.placed {
            if place.id==q.id {
                let points=q.points.map(fn(v)=>mapPoint(v.uv,place.at,page.tile.size));
                let corners=f.corners.map(fn(c)=>t.Corner{..c,uv:k.uvAt(points,t.slot(ids,c.id))});
                result=t.Face{..f,material:page.tile.material,corners:corners};
            }
        }
    }
    return result;
}
fn split(e:u.Edge,held:List<String>,charts:List<pages.Chart>)->Bool {
    if e.authored {return false;}
    let ids=e.sides.map(fn(x)=>x.face);
    if e.kind=="seam" {return length(ids.filter(fn(id)=>!t.contains(held,id)))>0;}
    if e.kind!="continuous" {return false;}
    return length(charts.filter(fn(q)=>t.contains(q.faces,ids.at_or(0,""))&&t.contains(q.faces,ids.at_or(1,""))))==0;
}
fn reject(plan:Plan,error:String)->Plan {return Plan{..plan,error:error,canCommit:false,tiles:[]};}
fn commit(base:Plan,batch:pages.Batch,o:Options)->Result<Plan,String> {
    let a=base.layout;
    let faces=a.mesh.faces.map(fn(f)=>update(f,base.charts,batch.pages));
    let seams=a.edges.filter(fn(e)=>split(e,base.heldFaces,base.charts)).map(fn(e)=>t.Seam{id:e.id,enabled:true});
    let doc=t.edit(a.mesh,t.Patch{..t.patch(),faces:faces,seams:seams})?;
    let changed=Plan{..base,work:batch.work,seams:t.ordered(seams.map(fn(e)=>e.id))};
    return verify(changed,batch,o,doc);
}
fn verify(base:Plan,batch:pages.Batch,o:Options,doc:t.Mesh)->Result<Plan,String> {
    let tiles=batch.pages.map(fn(q)=>q.tile);
    let next=u.inspect(doc,tiles.map(fn(q)=>u.Atlas{..q.size,material:q.material}))?;
    let data=rows(next)?;
    let after=report(data,o,base.heldFaces);
    let result=Plan{..base,after:Some(after)};
    if !after.complete {return Ok(reject(result,"comparison-budget"));}
    if after.overlapCount>0 {return Ok(reject(result,"unresolved-overlap"));}
    if length(after.failedFaces.filter(fn(id)=>!t.contains(base.heldFaces,id)))>0 {return Ok(reject(result,"layout-validation"));}
    return Ok(Plan{..result,layout:u.Layout{..next,pivot:base.layout.pivot,set:base.layout.set,bindings:base.layout.bindings},canCommit:true,tiles:tiles});
}
fn arrange(plan:Plan,o:Options)->Result<Plan,String> {
    let spent=foldl(plan.charts,plan.before.checks,fn(q)=>fn(n)=>if n>o.maxChecks {n} else {n+q.checks});
    if spent>o.maxChecks {return Ok(reject(plan,"comparison-budget"));}
    if length(plan.charts)>1024 {return Ok(reject(plan,"chart-budget"));}
    if length(plan.charts.filter(fn(q)=>q.method==""))>0 {return Ok(reject(plan,"unpackable-chart"));}
    let batch=pages.pack(plan.charts,pages.Settings{atlas:o.atlas,columns:o.columns,maxTiles:o.maxTiles,gutter:o.gutter,reserved:o.reserved});
    if batch.error!="" {return Ok(reject(Plan{..plan,work:batch.work},batch.error));}
    return commit(plan,batch,Options{..o,maxChecks:o.maxChecks-spent});
}
fn creases(a:u.Layout,data:List<s.Row>,held:List<String>,o:Options)->Result<u.Layout,String> {
    let cuts=a.edges.filter(fn(e)=>crease(data,e,held,o.seamAngle)).map(fn(e)=>e.id);
    if length(cuts)==0 {return Ok(a);}
    let next=t.cut(a.mesh,cuts)?;
    return u.inspect(next,[]);
}
pub fn prepare(a:u.Layout,revision:String,o:Options)->Result<Plan,String> {
    if !valid(o)||!placement(o)||length(a.faces)==0||length(a.faces)>12000||revision!=a.revision {return Err("Invalid whole-asset UV request");}
    let held=protect(a,o)?;
    let data=rows(a)?;
    let before=report(data,o,held);
    let base=Plan{layout:a,canCommit:false,error:"",charts:[],tiles:[],heldFaces:held,seams:[],before:before,after:None,work:0};
    if !before.complete {return Ok(reject(base,"comparison-budget"));}
    let grouped=creases(a,data,held,o)?;
    return arrange(Plan{..base,charts:charts(grouped,data,held,o)},o);
}
