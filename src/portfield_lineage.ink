module StudioPortfieldLineage;
import "rig.ink" as r;
import "geometry_mesh.ink" as mesh;
import "portfield_attributes.ink" as a;
import "js_math.ink" as m;

record Candidate {face:u32,id:u32,exact:Bool,}
record Target {point:r.Point,faces:List<u32>,links:List<Candidate>,}
record Triangle {a:r.Point,b:r.Point,c:r.Point,ids:List<u32>,}
record Contributor {id:u32,weight:f64,}
record Projection {distance:f64,from:List<Contributor>,}
record Selection {reason:String,from:List<Contributor>,work:u32,}
record Limits {distance:f64,ambiguity:f64,checks:u32,}
fn failed(reason:String,work:u32)->Selection {return Selection{reason:reason,from:[],work:work};}
fn project(p:r.Point,tri:Triangle)->Projection {
    let hit=mesh.closest(p,tri.a,tri.b,tri.c,r.sub(tri.b,tri.a),r.sub(tri.c,tri.a));
    let w=hit.weights;
    var out:Buffer<Contributor>=Buffer.empty();
    for id in tri.ids.sort() {
        let weight=if id==tri.ids.at_or(0,0) {w.x} else {if id==tri.ids.at_or(1,0) {w.y} else {w.z}};
        if weight>1e-10f64 {out=out.push(Contributor{id:id,weight:weight});}
    }
    return Projection{distance:a.distance(p,hit.at),from:out.freeze()};
}
fn differs(a1:List<Contributor>,b:List<Contributor>)->Bool {
    var i:u32=0;
    var diff:Bool=length(a1)!=length(b);
    for row in a1 {
        let other=b.at_or(i,row);
        diff=diff || other.id!=row.id || m.abs(other.weight-row.weight)>1e-7f64;
        i=i+1;
    }
    return diff;
}
fn resolve(hits:List<Projection>,work:u32,ambiguity:f64)->Selection {
    if length(hits)==0 {return failed("unmapped-corner",work);}
    let blank=Projection{distance:f64_from_bits(9218868437227405312),from:[]};
    let best=foldl(hits,blank,fn(row)=>fn(prev)=>if row.distance<prev.distance {row} else {prev});
    var ambiguous:Bool=false;
    for row in hits {
        if row.distance<=best.distance+ambiguity && differs(row.from,best.from) {ambiguous=true;}
    }
    if ambiguous {return failed("ambiguous-corner-surface",work);}
    return Selection{from:best.from,reason:"",work:work};
}
fn matchCorner(target:Target,faces:List<List<Triangle>>,initial:u32,limits:Limits)->Selection {
    var exact:Buffer<Contributor>=Buffer.empty();
    for link in target.links {
        if link.exact && foldl(target.faces,false,fn(id)=>fn(found)=>found || id==link.face) {
            exact=exact.push(Contributor{id:link.id,weight:1f64});
        }
    }
    let candidates=exact.freeze();
    if length(candidates)==1 {return Selection{reason:"",from:candidates,work:initial};}
    if length(candidates)>1 {return failed("ambiguous-corner",initial);}
    if length(target.faces)==0 {return failed("unmapped-corner-face",initial);}
    var work:u32=initial;
    var hits:Buffer<Projection>=Buffer.empty();
    var last:u32=length(faces);
    for f in target.faces.sort() {
        if last!=f && work<=limits.checks {
            for tri in faces.at_or(f,[]) {
                if work<limits.checks {
                    let row=project(target.point,tri);
                    if row.distance<=limits.distance {hits=hits.push(row);}
                }
                if work<=limits.checks {work=work+1;}
            }
            last=f;
        }
    }
    if work>limits.checks {return failed("projection-budget",work);}
    return resolve(hits.freeze(),work,limits.ambiguity);
}
pub fn corners(targets:List<Target>,faces:List<List<Triangle>>,limits:Limits)->List<Selection> {
    var work:u32=0;
    var rows:Buffer<Selection>=Buffer.empty();
    for target in targets {
        let result=matchCorner(target,faces,work,limits);
        work=result.work;
        rows=rows.push(result);
    }
    return rows.freeze();
}
