module Studio.RenderStageSelect;
import "render_stage_material.ink" as mat;
import "render_stage_stack.ink" as look;
import "render_color_stages.ink" as c;
import "render_shadow_art.ink" as art;
import "lighting_targets.ink" as targets;

// KIT.rendering.colorStages.create uses render-stages.js plan.at(i).
// Each stack id denotes one authored rule. The optional selector at
// that id is applied to both scene and surface rules. Target metadata
// shares the same object, material and part tables as the shadow pass.
// Media override entries are parallel to meta.targets, not to splats.
record Medium {name:String,kind:String,}
record Selection {meta:art.Metadata,media:List<Medium>,selectors:List<Option<art.Rule>>,}
record Name {target:art.Target,medium:Medium,}
record Key {index:art.Group,glass:Bool,}
record Entry {key:Key,slot:u32,}
record Index {cache:Map<u64,List<Entry>>,groups:Buffer<mat.Group>,slots:Buffer<u32>,}
record Plan {groups:List<mat.Group>,slots:List<u32>,}

pub fn selection(meta:art.Metadata)->Selection {return Selection{meta:meta,media:[],selectors:[]};}
// Unpack SurfaceLook.STRIDE without reading a slot from any of the
// seven auxiliary lanes. Slots are one based, with 0 for the scene.
pub fn bindSurfaces(w:mat.World,surfaceData:List<f32>)->mat.World {
    let start:Buffer<u32>=Buffer.empty();
    let slots=repeat_until(w.count,start,fn(s)=>false,fn(i)=>fn(s)=>
        s.push(u32_from_f64(f64_from_f32(surfaceData.at_or(i*8,0.0))).fold(fn(k)=>k,fn(e)=>0)));
    return mat.World{..w,owners:slots.freeze()};
}
fn unnamed()->Medium {return Medium{name:"",kind:""};}
fn validName(s:String)->Bool {return s=="" || art.named(s);}
fn valid(sel:Selection)->Bool {
    let media=foldl(sel.media,true,fn(m)=>fn(ok)=>ok && validName(m.name) && validName(m.kind));
    return media && foldl(sel.selectors,true,fn(q)=>fn(ok)=>
        ok && q.fold(fn(rule)=>art.targetRule(rule,true),fn(unit)=>true));
}
fn glassName(t:art.Target)->String {
    if t.surface!="" {return t.surface;}
    return match t.object {art.Label.Text(s)=>if art.named(s) {s} else {""},art.Label.Id(n)=>"",};
}
fn identify(sel:Selection,k:Key)->Name {
    let t=art.resolve(sel.meta,k.index);
    let m=sel.media.at_or(k.index.target,unnamed());
    if !k.glass {return Name{target:t,medium:m};}
    let name=if m.name=="" {glassName(t)} else {m.name};
    let kind=if m.kind=="" {"glass"} else {m.kind};
    return Name{target:t,medium:Medium{name:name,kind:kind}};
}
fn matches(n:Name,a:art.Clause)->Bool {
    if a.key=="medium" {return a.label==art.Label.Text(n.medium.name);}
    if a.key=="mediumKind" {return a.label==art.Label.Text(n.medium.kind);}
    return art.hit(n.target,a);
}
fn accept(n:Name,sel:Selection,id:u32)->Bool {
    let q=sel.selectors.at_or(id,None);
    return q.fold(fn(rule)=>foldl(rule.fields,true,fn(a)=>fn(ok)=>ok && matches(n,a)),fn(unit)=>true);
}
// Sorted scene and local rules keep their stable order on ties.
// An unmatched mask must not turn off the reusable material cache.
fn group(initial:List<mat.Group>,sel:Selection,k:Key)->mat.Group {
    let blank=mat.Group{paint:[],shade:[],masked:false};
    let base=initial.at_or(k.index.surface,initial.at_or(0,blank));
    let n=identify(sel,k);
    let paint=base.paint.filter(fn(q)=>accept(n,sel,q.stack.id));
    let shade=base.shade.filter(fn(q)=>accept(n,sel,q.stack.id));
    let masked=foldl(paint.concat(shade),false,fn(q)=>fn(active)=>active || q.mask!=None);
    return mat.Group{paint:paint,shade:shade,masked:masked};
}
fn fingerprint(k:Key)->u64 {
    let a=k.index;
    let id=art.pair(a.object,a.material)*1099511628211;
    return ((id^art.pair(a.target,a.surface))*1099511628211)^art.pair(0,choose(k.glass,1,0));
}
// A live glass bit is independent of the target id. Keep the full key
// in each bucket so no collision can evict a previously bound set.
fn find(entries:List<Entry>,k:Key)->u32 {
    let absent:u32=4294967295;
    return foldl(entries,absent,fn(e)=>fn(slot)=>if e.key==k {e.slot} else {slot});
}
fn append(s:Index,sel:Selection,initial:List<mat.Group>,k:Key)->Index {
    let id=fingerprint(k);
    let entries=s.cache.get_or(id,[]);
    let known=find(entries,k);
    if known!=4294967295 {
        return Index{cache:s.cache,groups:s.groups,slots:s.slots.push(known)};
    }
    let slot=s.groups.len();
    let cache=s.cache.set(id,entries.concat([Entry{key:k,slot:slot}]));
    return Index{cache:cache,slots:s.slots.push(slot),groups:s.groups.push(group(initial,sel,k))};
}
fn row(w:mat.World,sel:Selection,i:u32)->Key {
    let index=art.assignment(sel.meta,w.owners.at_or(i,0),i);
    // target-selectors.js reads the live glass flag even though paint
    // and mask position come from anim.base in the material pass.
    let flags=f64_from_f32(w.data.at_or(16*i+11,0.0));
    return Key{index:index,glass:targets.glass(flags)};
}
fn plan(w:mat.World,sel:Selection,initial:List<mat.Group>)->Plan {
    let start=Index{cache:Map.empty(),groups:Buffer.empty(),slots:Buffer.empty()};
    let s=repeat_until(w.count,start,fn(t)=>false,fn(i)=>fn(t)=>append(t,sel,initial,row(w,sel,i)));
    return Plan{groups:s.groups.freeze(),slots:s.slots.freeze()};
}
pub fn prepare(w:mat.World,b:look.Book,rules:mat.Rules,u:c.Upload,sel:Selection)->Result<mat.Plan,String> {
    let active=foldl(sel.selectors,false,fn(q)=>fn(yes)=>yes || q!=None);
    if !active || !mat.enabled(u) || !mat.hasRules(rules) {return mat.prepare(w,b,rules,u);}
    if !valid(sel) {return Err("Invalid target selector or medium name");}
    let initial=mat.batch(w,b,rules,u)?;
    let resolved=plan(w,sel,initial.groups);
    let selected=mat.World{..w,owners:resolved.slots};
    let batch=mat.Batch{..initial,groups:resolved.groups};
    return Ok(mat.Plan{world:selected,batch:Some(batch),upload:u});
}
pub fn upload(w:mat.World,b:look.Book,rules:mat.Rules,u:c.Upload,sel:Selection)->Result<c.Upload,String> {
    let configured=prepare(w,b,rules,u,sel)?;
    return Ok(mat.emit(configured));
}
