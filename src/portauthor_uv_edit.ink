module Studio.AuthorUVEdit;
import "portauthor_uv.ink" as u;
import "portauthor_uv_solve.ink" as s;
import "portauthor_topology.ink" as t;
import "portmesh_core.ink" as k;
import "portlens_core.ink" as lens;
import "geometry_math.ink" as g;
import "js_math.ink" as m;
import "rig.ink" as r;

record Camera {width:u32,height:u32,view:r.Transform,focal:f64,ortho:Bool,near:f64,far:f64,rect:s.Rect,positions:List<r.Point>,}
record Transform {translate:k.UV,scale:k.UV,rotation:f64,pivot:Option<k.UV>,}
pub fn transform()->Transform {return Transform{translate:s.zero(),scale:s.xy(1f64,1f64),rotation:0f64,pivot:None};}
enum Action {Pin(Bool),Cut,Unwrap(s.Options),Relax(s.Options),Project(Camera),Move(Transform),}
record Operation {domain:String,ids:List<String>,saved:Option<u.Selection>,action:Action,}
pub fn operation(domain:String,ids:List<String>,action:Action)->Operation {
    return Operation{domain:domain,ids:ids,saved:None,action:action};
}
pub fn retained(sel:u.Selection,action:Action)->Operation {
    return Operation{domain:sel.domain,ids:[],saved:Some(sel),action:action};
}
record Plan {layout:u.Layout,document:t.Mesh,revision:String,outputRevision:String,canCommit:Bool,reports:List<s.Draft>,}
record Step {document:t.Mesh,report:s.Draft,}
fn report(points:List<s.Change>,errors:List<String>)->s.Draft {
    return s.Draft{points:points,fixed:0,iterations:0,delta:0f64,conflicts:errors};
}
fn projectCamera(a:u.Layout,pick:u.Selection,v:Camera)->Result<s.Draft,String> {
    let axes=v.view.axes;
    if !(v.width>0&&v.height>0&&v.focal>0f64&&v.near>0f64&&v.far>v.near&&is_finite(v.focal)&&is_finite(v.far)&&
        is_finite(g.len(v.view.offset))&&lens.valid(axes.x,axes.y,axes.z)&&s.valid(v.rect)) {return Err("Invalid raster camera or UV rectangle");}
    let positions=if length(v.positions)==0 {a.mesh.vertices.map(fn(row)=>row.position)} else {v.positions};
    if length(positions)!=length(a.mesh.vertices)||!foldl(positions,true,fn(q)=>fn(ok)=>ok&&is_finite(g.len(q))) {return Err("Missing projection position");}
    return Ok(project(a,pick,v,positions));
}
fn project(a:u.Layout,pick:u.Selection,v:Camera,positions:List<r.Point>)->s.Draft {
    let w=f64_from_u32(v.width);
    let h=f64_from_u32(v.height);
    let ids=t.vertexIds(a.mesh.vertices);
    var points:Buffer<s.Change>=Buffer.empty();
    var issues:Buffer<String>=Buffer.empty();
    for c in a.corners {
        if t.contains(pick.corners,c.id) {
            let p=lens.viewPoint(v.view.axes,positions.at_or(t.slot(ids,c.vertex),r.zero()),v.view.offset);
            if p.z<v.near||p.z>v.far {issues=issues.push("camera-depth-clip");}
            else {
                let q=lens.project(p.x,p.y,if v.ortho {1f64} else {p.z},w,h,v.focal);
                let uv=s.xy(q.x/w,q.y/h);
                if !inside(uv) {issues=issues.push("outside-camera-frame");}
                else {
                    let dest=s.xy(v.rect.x+r.sat(uv.x)*v.rect.width,v.rect.y+r.sat(uv.y)*v.rect.height);
                    points=points.push(s.Change{id:c.id,uv:dest});
                }
            }
        }
    }
    return report(points.freeze(),issues.freeze());
}
fn inside(q:k.UV)->Bool {return q.x>= -1e-10f64&&q.x<=1.0000000001f64&&q.y>= -1e-10f64&&q.y<=1.0000000001f64;}
fn move(a:u.Layout,pick:u.Selection,o:Transform)->Result<s.Draft,String> {
    if !is_finite(o.translate.x)||!is_finite(o.translate.y)||!is_finite(o.rotation)||!is_finite(o.scale.x)||!is_finite(o.scale.y)||
        o.scale.x==0f64||o.scale.y==0f64||!o.pivot.fold(fn(v)=>t.validUV(v),fn(n)=>true) {return Err("Invalid UV transform");}
    let ids=a.corners.map(fn(c)=>c.id);
    let values=a.corners.map(fn(c)=>c.uv);
    let cs=m.cos(o.rotation);
    let sn=m.sin(o.rotation);
    var changes:Buffer<s.Change>=Buffer.empty();
    for chart in a.islands {
        if t.contains(pick.ids,chart.id) {
            let pivot=o.pivot.fold(fn(q)=>q,fn(n)=>a.pivot.fold(fn(v)=>v,fn(z)=>s.middle(chart.bounds)));
            for c in a.corners {
                if t.contains(chart.faces,c.face) {
                    let offset=s.sub(k.uvAt(values,t.slot(ids,c.weld)),pivot);
                    let x=offset.x*o.scale.x;
                    let y=offset.y*o.scale.y;
                    let q=s.xy(pivot.x+o.translate.x+x*cs-y*sn,pivot.y+o.translate.y+x*sn+y*cs);
                    changes=changes.push(s.Change{id:c.id,uv:q});
                }
            }
        }
    }
    return Ok(report(changes.freeze(),[]));
}
record Comparison {material:String,before:k.Tri,after:k.Tri,changed:Bool,}
fn triple(v:List<k.UV>)->k.Tri {return k.Tri{a:k.uvAt(v,0),b:k.uvAt(v,1),c:k.uvAt(v,2)};}
fn compare(a:u.Layout,tri:u.Triangle,ids:List<String>,points:List<s.Change>)->Comparison {
    let q=s.row(a,ids,[],tri);
    let keys=points.map(fn(x)=>x.id);
    let after=q.ids.map_indexed(fn(i)=>fn(id)=>points.at_or(t.slot(keys,id),s.Change{id:id,uv:k.uvAt(q.uv,i)}).uv);
    return Comparison{material:q.material,before:triple(q.uv),after:triple(after),changed:after!=q.uv};
}
fn overlaps(rows:List<Comparison>)->Bool {
    var conflict:Bool=false;
    for a in rows {
        if a.changed {
            for b in rows {
                if a.material==b.material&&k.overlaps(a.after,b.after,1e-12f64)&&!k.overlaps(a.before,b.before,1e-12f64) {conflict=true;}
            }
        }
    }
    return conflict;
}
fn geometryErrors(a:u.Layout,tris:List<u.Triangle>,points:List<s.Change>,local:Bool,camera:Bool)->List<String> {
    let ids=a.corners.map(fn(c)=>c.id);
    let rows=tris.map(fn(tri)=>compare(a,tri,ids,points));
    var errors:Buffer<String>=Buffer.empty();
    for x in rows {
        let before=k.area(x.before.a,x.before.b,x.before.c);
        let after=k.area(x.after.a,x.after.b,x.after.c);
        if (x.changed&&m.abs(before)>1e-12f64||camera&&x.changed)&&m.abs(after)<=1e-12f64 {errors=errors.push("collapsed-uv-triangle");}
        if local&&before*after<0f64 {errors=errors.push("flipped-uv-triangle");}
    }
    if local&&errors.len()==0&&overlaps(rows) {errors=errors.push("new-uv-overlap");}
    return errors.freeze();
}
fn check(a:u.Layout,d:s.Draft,tris:List<u.Triangle>,local:Bool,camera:Bool)->s.Draft {
    let ids=a.corners.map(fn(c)=>c.id);
    var points:Buffer<s.Change>=Buffer.empty();
    var errors:Buffer<String>=Buffer.empty();
    for x in d.points {
        let c=a.corners.at_or(t.slot(ids,x.id),s.fallback());
        let unchanged=if camera {x.uv==c.uv} else {k.same(x.uv,c.uv)};
        if !unchanged {
            if c.pinned {errors=errors.push("pinned-corner");}
            else {if !inside(x.uv) {errors=errors.push("outside-atlas");}}
            points=points.push(s.Change{id:x.id,uv:s.xy(r.sat(x.uv.x),r.sat(x.uv.y))});
        }
    }
    let rows=points.freeze();
    let issues=d.conflicts.concat(errors.freeze());
    let checked=if length(issues)==0&&length(rows)>0 {geometryErrors(a,tris,rows,local,camera)} else {issues};
    return s.Draft{..d,points:rows,conflicts:checked};
}
fn updated(c:t.Corner,ids:List<String>,rows:List<s.Change>)->t.Corner {
    let change=rows.at_or(t.slot(ids,c.id),s.Change{id:c.id,uv:c.uv});
    return t.Corner{..c,uv:change.uv};
}
fn commit(a:u.Layout,d:s.Draft,local:Bool,camera:Bool)->Result<Step,String> {
    let tris=u.triangles(a.mesh)?;
    let checked=check(a,d,tris,local,camera);
    if length(checked.conflicts)>0||length(checked.points)==0 {return Ok(Step{document:a.mesh,report:checked});}
    let ids=checked.points.map(fn(x)=>x.id);
    let faces=a.mesh.faces.map(fn(f)=>t.Face{..f,corners:f.corners.map(fn(c)=>updated(c,ids,checked.points))});
    let next=t.edit(a.mesh,t.Patch{..t.patch(),faces:faces})?;
    return Ok(Step{document:next,report:checked});
}
fn local(a:u.Layout,pick:u.Selection,o:s.Options,relax:Bool)->Result<Step,String> {
    if pick.domain!="faces" {return Err("Local UV edits need face IDs");}
    let result=s.local(a,pick.ids,o,relax)?;
    return commit(a,result,true,false);
}
fn camera(a:u.Layout,pick:u.Selection,v:Camera)->Result<Step,String> {
    if pick.domain!="faces"&&pick.domain!="islands" {return Err("Camera projection needs faces or islands");}
    let result=projectCamera(a,pick,v)?;
    return commit(a,result,false,true);
}
fn moved(a:u.Layout,pick:u.Selection,o:Transform)->Result<Step,String> {
    if pick.domain!="islands" {return Err("Transform needs island IDs");}
    let result=move(a,pick,o)?;
    return commit(a,result,false,false);
}
fn simple(a:u.Layout,pick:u.Selection,cut:Bool,pinned:Bool)->Result<Step,String> {
    if pick.domain!=(if cut {"edges"} else {"corners"}) {return Err("Wrong UV operation domain");}
    let next=(if cut {t.cut(a.mesh,pick.ids)} else {t.pin(a.mesh,pick.ids,pinned)})?;
    return Ok(Step{document:next,report:report([],[])});
}
fn step(a:u.Layout,op:Operation)->Result<Step,String> {
    let pick=op.saved.fold(fn(x)=>u.restore(a,x),fn(n)=>u.select(a,op.domain,op.ids))?;
    if pick.domain!=op.domain||length(pick.ids)==0||(op.saved!=None&&length(op.ids)!=0) {return Err("Choose a nonempty UV target");}
    return match op.action {
        Action.Pin(v)=>simple(a,pick,false,v),
        Action.Cut=>simple(a,pick,true,false),
        Action.Unwrap(o)=>local(a,pick,o,false),
        Action.Relax(o)=>local(a,pick,o,true),
        Action.Project(v)=>camera(a,pick,v),
        Action.Move(o)=>moved(a,pick,o),
    };
}
pub fn plan(a:u.Layout,revision:String,ops:List<Operation>)->Result<Plan,String> {
    if revision!=a.revision||length(ops)==0||length(ops)>32 {return Err("Expected 1 to 32 operations on the current UV revision");}
    var state:u.Layout=a;
    var reports:List<s.Draft>=[];
    var error:String="";
    var ok:Bool=true;
    for op in ops {
        if ok {
            let outcome=step(state,op);
            error=outcome.fold(fn(x)=>"",fn(e)=>e);
            let row=outcome.fold(fn(x)=>x,fn(e)=>Step{document:state.mesh,report:report([],[])});
            reports=reports.concat([row.report]);
            ok=error==""&&length(row.report.conflicts)==0;
            if ok {
                let next=u.inspect(row.document,[]);
                error=next.fold(fn(x)=>"",fn(e)=>e);
                state=next.fold(fn(x)=>u.Layout{..x,set:a.set,pivot:a.pivot,bindings:a.bindings},fn(e)=>state);
                ok=error=="";
            }
        }
    }
    if error!="" {return Err(error);}
    let layout=if ok {state} else {a};
    return Ok(Plan{layout:layout,document:layout.mesh,revision:revision,outputRevision:layout.revision,canCommit:ok,reports:reports});
}
