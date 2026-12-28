module StudioAuthorRepair;
import "portauthor_topology.ink" as t;
import "portmesh_core.ink" as k;
import "portauthor_properties.ink" as props;
import "portauthor_records.ink" as bytes;
import "portauthor_document.ink" as d;
import "rig.ink" as r;
import "geometry_math.ink" as math;

fn reversed(f:t.Face)->t.Face {
    let ring=k.reverseRing(length(f.corners)).map(fn(i)=>t.at(f,i));
    return t.Face{..f,corners:ring};
}
pub fn winding(m:t.Mesh,faces:List<String>)->Result<t.Mesh,String> {
    if length(faces)==0 {return Err("Select at least one face to reverse");}
    let ids=t.faceIds(m.faces);
    if length(faces.filter(fn(id)=>!t.contains(ids,id)))>0 {return Err("Unknown winding face");}
    let updates=m.faces.filter(fn(f)=>t.contains(faces,f.id)).map(fn(f)=>reversed(f));
    return t.edit(m,t.Patch{..t.patch(),faces:updates});
}
pub fn orient(m:t.Mesh,anchor:String)->Result<t.Mesh,String> {
    let ids=t.faceIds(m.faces);
    let seed=t.slot(ids,anchor);
    if seed==length(ids) {return Err("Unknown winding face");}
    let edges=m.edges.map(fn(e)=>k.EdgeCheck{vertices:[],faces:e.uses.map(fn(u)=>u.face),directions:e.uses.map(fn(u)=>u.first.vertex==e.a)});
    let plan=k.orientFrom(length(ids),edges,seed);
    if length(plan.conflicts)>0 {return Err("This face region has no consistent manifold winding");}
    if length(plan.flipped)==0 {return Ok(m);}
    return winding(m,plan.flipped.map(fn(i)=>ids.at_or(i,"")));
}
record Weld {keep:String,remove:List<String>,maxDistance:f64,removeCollapsed:Bool,}
fn merge(f:t.Face,ring:k.RingEdit,op:Weld)->t.Face {
    let kept=ring.keep.map(fn(i)=>t.at(f,i));
    let corners=kept.map(fn(c)=>if t.contains(op.remove,c.vertex) {t.Corner{..c,vertex:op.keep}} else {c});
    return t.Face{..f,corners:corners};
}
fn compact(m:t.Mesh,op:Weld,rings:List<k.RingEdit>)->Result<t.Mesh,String> {
    var changed:Buffer<t.Face>=Buffer.empty();
    var removed:Buffer<String>=Buffer.empty();
    var error:String="";
    var i:u32=0;
    for f in m.faces {
        let ring=rings.at_or(i,k.RingEdit{changed:false,collapsed:false,keep:[],merged:[]});
        if error=="" && ring.changed {
            if ring.collapsed {
                if !op.removeCollapsed {error=string_concat("Weld collapses face ",string_concat(f.id,". Set removeCollapsed to remove it"));}
                removed=removed.push(f.id);
            } else {
                for pair in ring.merged {
                    if !k.sameRepairUV(t.at(f,pair.a).uv,t.at(f,pair.b).uv) {
                        error=string_concat("Weld would collapse different corner UVs on ",f.id);
                    }
                }
                changed=changed.push(merge(f,ring,op));
            }
        }
        i=i+1;
    }
    if error!="" {return Err(error);}
    return t.edit(m,t.Patch{..t.patch(),removeVertices:op.remove,faces:changed.freeze(),removeFaces:removed.freeze()});
}
pub fn weld(m:t.Mesh,op:Weld)->Result<t.Mesh,String> {
    if !t.unique(op.remove) || length(op.remove)==0 || t.contains(op.remove,op.keep) || !is_finite(op.maxDistance) || op.maxDistance<0f64 {
        return Err("Weld needs a retained vertex, distinct removed vertices, and a nonnegative maximum distance");
    }
    let ids=t.vertexIds(m.vertices);
    let keep=t.slot(ids,op.keep);
    if keep==length(ids) || length(op.remove.filter(fn(id)=>!t.contains(ids,id)))>0 {return Err("Unknown weld vertex");}
    let removed=ids.map(fn(id)=>t.contains(op.remove,id));
    let graph=t.graph(m);
    let plan=k.planWeldEdit(m.vertices.map(fn(v)=>v.position),removed,keep,op.maxDistance,[],[],graph.ev);
    if !plan.distancesOk {return Err("Weld vertices exceed the maximum distance");}
    return compact(m,op,k.weldRings(graph.fv,removed,keep));
}

// Single-face extrusion. Allocate stable IDs in the same shared serial
// sequence for raised vertices, side faces and their individual corners.
record Serial {prefix:String,next:u32,occupied:List<String>,}
fn key(s:Serial,kind:String,n:u32)->String {
    return string_concat(s.prefix,string_concat(kind,string_concat("/",d.token(f64_from_u32(n)))));
}
fn fresh(s:Serial,kind:String)->u32 {
    return repeat_until(length(s.occupied),s.next,fn(n)=>!t.contains(s.occupied,key(s,kind,n)),fn(i)=>fn(n)=>n+1);
}
fn serial(m:t.Mesh,id:String)->Serial {
    var used:List<String>=t.vertexIds(m.vertices).concat(t.faceIds(m.faces)).concat(t.edgeIds(m.edges));
    for f in m.faces {used=used.concat(f.corners.map(fn(c)=>c.id));}
    return Serial{prefix:string_concat("region/",string_concat(id,"/")),next:1,occupied:used};
}
record Raised {vertices:List<t.Vertex>,face:t.Face,serial:Serial,}
fn lift(m:t.Mesh,f:t.Face,start:Serial,distance:f64)->Raised {
    let delta=r.scale(t.normal(m.vertices,f),distance);
    var s:Serial=start;
    var vs:Buffer<t.Vertex>=Buffer.empty();
    var cs:Buffer<t.Corner>=Buffer.empty();
    for c in f.corners {
        let n=fresh(s,"vertex");
        let id=key(s,"vertex",n);
        vs=vs.push(t.Vertex{id:id,position:r.add(t.point(m.vertices,c.vertex),delta)});
        cs=cs.push(t.Corner{..c,vertex:id});
        s=Serial{..s,next:n+1};
    }
    return Raised{vertices:vs.freeze(),face:t.Face{..f,corners:cs.freeze()},serial:s};
}
record Side {face:t.Face,serial:Serial,}
fn side(start:Serial,material:String,ids:List<String>,u:f64,v:f64)->Side {
    let index=fresh(start,"rim");
    var s:Serial=Serial{..start,next:index+1};
    var cs:Buffer<t.Corner>=Buffer.empty();
    var i:u32=0;
    for vertex in ids {
        let n=fresh(s,"corner");
        let uv=k.UV{x:if i==0 || i==3 {u} else {v},y:if i<2 {0f64} else {1f64}};
        cs=cs.push(t.Corner{id:key(s,"corner",n),vertex:vertex,uv:uv,pinned:false});
        s=Serial{..s,next:n+1};
        i=i+1;
    }
    return Side{face:t.Face{id:key(s,"rim",index),material:material,corners:cs.freeze()},serial:s};
}
fn rim(m:t.Mesh,f:t.Face,cap:Raised,strip:Bool)->List<t.Face> {
    let edges=t.sides(f,0);
    let lengths=edges.map(fn(e)=>math.len(r.sub(t.point(m.vertices,e.first.vertex),t.point(m.vertices,e.last.vertex))));
    let total=foldl(lengths,0f64,fn(v)=>fn(sum)=>sum+v);
    var offset:f64=0f64;
    var faces:Buffer<t.Face>=Buffer.empty();
    var s:Serial=cap.serial;
    var i:u32=0;
    for e in edges {
        let next=if i+1==length(edges) {0} else {i+1};
        let ids=[e.first.vertex,e.last.vertex,t.at(cap.face,next).vertex,t.at(cap.face,i).vertex];
        let end=offset+lengths.at_or(i,0f64);
        let row=side(s,f.material,ids,if strip {offset/total} else {0f64},if strip {end/total} else {1f64});
        faces=faces.push(row.face);
        s=row.serial;
        offset=end;
        i=i+1;
    }
    return faces.freeze();
}
fn legal(c:u32)->Bool {
    return (c>=48 && c<=57) || (c>=65 && c<=90) || (c>=97 && c<=122) || c==95 || c==45 || c==46;
}
pub fn extrude(m:t.Mesh,id:String,pick:t.Pick,distance:f64,strip:Bool)->Result<t.Mesh,String> {
    if props.blank(id) || string_byte_len(id)>96 || !repeat_until(string_byte_len(id),true,fn(ok)=>!ok,fn(i)=>fn(ok)=>legal(bytes.byteAt(id,i))) {
        return Err("Face-region edit needs an operation ID, revision, and saved face selection");
    }
    if pick.domain!="faces" || length(pick.ids)!=1 {return Err("Select one face for extrusion");}
    let selected=pick.ids.at_or(0,"");
    if !t.contains(t.faceIds(m.faces),selected) {return Err(string_concat("Unknown mesh component ",selected));}
    if !is_finite(distance) || math.abs(distance)<=0.000001f64 {
        return Err("Use a signed extrusion distance or a positive inset or shell distance, above tolerance");
    }
    let f=m.faces.at_or(t.slot(t.faceIds(m.faces),selected),t.Face{id:"",material:"",corners:[]});
    let cap=lift(m,f,serial(m,id),distance);
    let faces=[cap.face].concat(rim(m,f,cap,strip));
    return t.edit(m,t.Patch{..t.patch(),vertices:cap.vertices,faces:faces});
}
