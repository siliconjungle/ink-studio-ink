module Studio.RenderStageProjection;

import "render_stage_material.ink" as mat;
import "render_stage_masks.ink" as masks;
import "render_field_query.ink" as queries;
import "render_color_stages.ink" as c;
import "render_stage_stack.ink" as look;
import "splats_effects.ink" as fx;
import "rig.ink" as r;

// splat-effects.js coordinates() can call mapping(point, sample). The
// named rule ids below choose those projections without putting host
// callbacks into serializable source masks. The same draw can use
// native projections and query masks, including per-point field reads.
record Site {id:u32,point:r.Point,sample:c.Sample,}
enum Request {Project(Site),Probe(queries.Address),}
enum Response {Mapped(fx.UV),Reading(queries.Reply),Missing,}
record Job {id:u32,mask:mat.Mask,source:masks.Source,}
record Plan {base:mat.Plan,groups:List<List<Job>>,}

fn contains(ids:List<u32>,id:u32)->Bool {
    return foldl(ids,false,fn(i)=>fn(yes)=>yes || i==id);
}
fn append(items:List<Job>,ids:List<u32>,id:u32,mask:mat.Mask,source:masks.Source)->List<Job> {
    let selected=contains(ids,id) && masks.projection(source)!=None;
    if !selected && masks.request(source)==None {return items;}
    return items.concat([Job{id:id,mask:mask,source:source}]);
}
fn jobs(g:mat.Group,ids:List<u32>)->List<Job> {
    if !g.masked {return [];}
    var items:List<Job>=[];
    for a in g.paint.concat(g.shade) {
        items=a.mask.fold(fn(m)=>m.source.fold(fn(kind)=>append(items,ids,a.stack.id,m,kind),
            fn(unit)=>items),fn(unit)=>items);
    }
    return items;
}
// Only the selected, enabled mask groups produce requests. This plan
// holds no per-splat positions or precomputed surface-size UV arrays.
pub fn prepare(base:mat.Plan,ids:List<u32>)->Plan {
    let groups=base.batch.fold(fn(b)=>b.groups.map(fn(g)=>jobs(g,ids)),fn(unit)=>[]);
    return Plan{base:base,groups:groups};
}
fn address(j:Job,s:c.Source)->Request {
    return match masks.request(j.source) {
        Some(q)=>Request.Probe(mat.askAt(q,j.mask,s)),
        None=>Request.Project(Site{id:j.id,point:mat.samplePoint(j.mask,s),sample:mat.firstSample(s)}),
    };
}
fn field(q:queries.Query,value:Response)->Option<f64> {
    return match value {
        Response.Reading(reply)=>queries.answer(q,reply),
        Response.Missing=>q.fallback,Response.Mapped(uv)=>q.fallback,
    };
}
fn mapped(j:Job,s:c.Source,value:Response)->Option<f64> {
    return match value {
        Response.Mapped(uv)=>masks.mapped(j.source,mat.samplePoint(j.mask,s),mat.firstSample(s).time,uv),
        Response.Missing=>None,Response.Reading(reply)=>None,
    };
}
fn answer(j:Job,s:c.Source,value:Response)->mat.Answer {
    let reading=masks.request(j.source).fold(fn(q)=>field(q,value),fn(unit)=>mapped(j,s,value));
    return mat.Answer{id:j.id,value:mat.amount(j.mask,reading)};
}
fn job(id:u32,m:mat.Mask)->Option<Job> {
    return match m.source {
        None=>None,
        Some(src)=>if masks.request(src)==None && masks.projection(src)==None {None}
            else {Some(Job{id:id,mask:m,source:src})},
    };
}
// Absent or nonfinite UVs suppress even an inverted mask. A valid
// coordinate outside a texture crop still reads transparent black.
pub fn coverage(id:u32,m:mat.Mask,s:c.Source,map:fn(Request)->Response)->f64 {
    return match job(id,m) {
        None=>mat.coverage(m,s),Some(j)=>answer(j,s,map(address(j,s))).value,
    };
}
fn resolve(cache:mat.Cache,b:mat.Batch,p:mat.Location,sets:List<List<Job>>,map:fn(Request)->Response)->mat.Cache {
    let group=sets.at_or(p.slot,sets.at_or(0,[]));
    if length(group)==0 {return mat.resolve(cache,b,p);}
    let responses=group.map(fn(j)=>answer(j,p.source,map(address(j,p.source))));
    return mat.append(cache,b.book,p.slot,p.group,p.source,responses);
}
pub fn emit(p:Plan,map:fn(Request)->Response)->c.Upload {
    if p.base.batch==None {return p.base.upload;}
    let b=p.base.batch.fold(fn(active)=>active,fn(unit)=>mat.Batch{raw:[],groups:[],book:look.book([])});
    let start=mat.Cache{colors:Map.empty(),out:Buffer.empty()};
    let built=repeat_until(p.base.world.count,start,fn(state)=>false,fn(i)=>fn(state)=>
        resolve(state,b,mat.locate(p.base.world,b,i),p.groups,map));
    return c.Upload{..p.base.upload,planned:true,surfaces:built.out.freeze()};
}
