module Studio.RenderStageComposition;

import "render_color_stages.ink" as c;
import "render_stage_driver.ink" as driver;
import "render_stage_optics.ink" as optics;
import "render_stage_select.ink" as pick;
import "render_stage_material.ink" as mat;
import "render_stage_stack.ink" as look;
import "render_shadow_art.ink" as art;
import "render_field_query.ink" as fields;

// The GL upload has one stack-id namespace. Scene, per-surface and
// optical rules retain independent source order and selector scopes.
// SurfaceData's first lane is the one-based local rule-set owner.
record Plan {book:look.Book,materials:mat.Plan,}
record Added {
    rows:Buffer<driver.Layer>,sets:Buffer<List<mat.Rule>>,targets:Buffer<Option<art.Rule>>,size:u32,
}
record Bound {
    layers:List<driver.Layer>,rules:mat.Rules,targets:List<Option<art.Rule>>,
}
fn material(a:driver.Layer)->Bool {return a.rule.stage=="material" || a.rule.stage=="lit";}
fn shift(a:driver.Layer,index:u32)->mat.Rule {
    return mat.Rule{..a.rule,stack:c.Active{..a.rule.stack,id:index}};
}
fn append(previous:Added,p:driver.Plan)->Added {
    var rows:Buffer<driver.Layer>=previous.rows;
    var targets:Buffer<Option<art.Rule>>=previous.targets;
    var rules:Buffer<mat.Rule>=Buffer.empty();
    var size:u32=previous.size;
    for a in p.layers {
        if material(a) {rules=rules.push(shift(a,size));}
        rows=rows.push(a);
        targets=targets.push(a.selector);
        size=size+1;
    }
    return Added{rows:rows,targets:targets,sets:previous.sets.push(rules.freeze()),size:size};
}
fn collect(scene:driver.Plan,surfaces:List<driver.Plan>)->Bound {
    let start=Added{rows:Buffer.empty(),targets:Buffer.empty(),sets:Buffer.empty(),size:0};
    var combined:Added=append(start,scene);
    for local in surfaces {combined=append(combined,local);}
    let groups=combined.sets.freeze();
    let rules=mat.Rules{global:groups.at_or(0,[]),surfaces:groups.drop(1)};
    return Bound{layers:combined.rows.freeze(),rules:rules,targets:combined.targets.freeze()};
}
record Linked {book:look.Book,upload:c.Upload,}
fn link(layers:List<driver.Layer>,o:driver.Optics,media:optics.Media,base:c.Upload)->Linked {
    let slots=optics.slots(o,media,length(layers),base);
    let matched=length(slots.water)+length(slots.reflection)>0;
    let b=if matched {driver.tables(layers.concat(o.plan.layers),true)} else {driver.tables(layers,false)};
    let pool=c.Pool{..base.pool,reflection:slots.reflection};
    let upload=c.Upload{..base,pool:pool,planned:length(layers)>0};
    return Linked{book:look.Book{..b,medium:slots.water},upload:upload};
}
// Only the scene's global frame and palette rules go into the full
// screen pass. An optical reflection uses the last lit slot, even in
// a reflection-only world where no surface or post pass is active.
pub fn prepare(w:mat.World,meta:art.Metadata,media:List<pick.Medium>,
        scene:driver.Plan,surfaces:List<driver.Plan>,o:driver.Optics,names:optics.Media,base:c.Upload)->Result<Plan,String> {
    let bound=collect(scene,surfaces);
    let linked=link(bound.layers,o,names,driver.post(scene,base));
    let selection=pick.Selection{meta:meta,media:media,selectors:bound.targets};
    let materials=pick.prepare(w,linked.book,bound.rules,linked.upload,selection)?;
    return Ok(Plan{book:linked.book,materials:materials});
}
pub fn display(p:Plan,width:u32,height:u32)->Result<look.Source,String> {
    return look.prepare(p.book,mat.emit(p.materials),width,height);
}
pub fn displayWith(p:Plan,width:u32,height:u32,probe:fn(fields.Address)->fields.Reply)->Result<look.Source,String> {
    let upload=mat.emitWith(p.materials,probe);
    return look.prepare(p.book,upload,width,height);
}
