module Studio.RenderStageMaterial;

import "render_stage_stack.ink" as look;
import "render_field_query.ink" as queries;
import "render_stage_masks.ink" as masks;
import "render_color_stages.ink" as c;
import "portlens_stages.ink" as stages;
import "splats_effects.ink" as effects;
import "portsky_order.ink" as order;
import "geometry_math.ink" as geometry;
import "rig.ink" as r;

// rendering/color-stages.js prepareSurfaces with resolved per-surface
// rule sets. A stack id identifies the authored rule, even when another
// rule has identical steps. Owner 0 uses only global rules. Positive
// owners add the matching surface rules in their original order.
record Mask {
    axis:r.Point,offset:f64,lo:f64,hi:f64,mode:u32,invert:Bool,
    source:Option<masks.Source>,world:Bool,
}
record Rule {stage:String,stack:c.Active,order:f64,mask:Option<Mask>,}
record Rules {global:List<Rule>,surfaces:List<List<Rule>>,}
record World {
    count:u32,data:List<f32>,rest:Option<List<f32>>,pixels:List<f32>,albedo:List<u32>,owners:List<u32>,
}
record Group {paint:List<Rule>,shade:List<Rule>,masked:Bool,}
record Batch {raw:List<f32>,groups:List<Group>,book:look.Book,}
pub fn world(count:u32,data:List<f32>)->World {
    return World{count:count,data:data,rest:None,pixels:[],albedo:[],owners:[]};
}
pub fn rule(name:String,id:u32)->Rule {
    return Rule{stage:name,stack:c.Active{id:id,weight:1f64,stackAmount:1f64},order:0f64,mask:None};
}
// Mask interpolation codes agree with splats_effects.coverage:
// smooth 0, step 1, linear 2. Directions use the same normalization as
// contribution.axis and the offset is expressed in world units.
pub fn axis(direction:r.Point,origin:r.Point,lo:f64,hi:f64,mode:u32,invert:Bool)->Result<Mask,String> {
    let len=geometry.len(direction);
    if !(len>1e-8f64) || !is_finite(len) {return Err("Invalid surface mask axis");}
    let unit=geometry.divide(direction,len);
    let offset= -r.dot(unit,origin);
    if !(hi>lo) || !is_finite(hi-lo) || !is_finite(offset) || mode>2 {return Err("Invalid surface mask");}
    return Ok(Mask{axis:unit,offset:offset,lo:lo,hi:hi,mode:mode,invert:invert,source:None,world:true});
}
pub fn projected(source:masks.Source,worldSpace:Bool,lo:f64,hi:f64,mode:u32,invert:Bool)->Result<Mask,String> {
    if !(hi>lo) || !is_finite(hi-lo) || mode>2 {return Err("Invalid surface mask");}
    return Ok(Mask{axis:r.zero(),offset:0f64,lo:lo,hi:hi,mode:mode,invert:invert,source:Some(source),world:worldSpace});
}
fn sorted(rules:List<Rule>)->List<Rule> {
    if length(rules)<2 {return rules;}
    let keys=rules.map(fn(a)=>a.order);
    let ids=order.sortedIndices(keys,rules.map_indexed(fn(i)=>fn(v)=>i));
    return ids.map(fn(i)=>rules.at_or(i,rule("",0)));
}
fn group(rules:List<Rule>,u:c.Upload)->Group {
    let selected=rules.filter(fn(a)=>(u.stage=="" || u.stage==a.stage) && !(u.skipMasks && a.mask!=None));
    let paint=sorted(selected.filter(fn(a)=>a.stage=="material"));
    let shade=sorted(selected.filter(fn(a)=>a.stage=="lit"));
    let masked=foldl(selected,false,fn(a)=>fn(yes)=>yes || a.mask!=None);
    return Group{paint:paint,shade:shade,masked:masked};
}
fn valid(rules:Rules,count:u32)->Bool {
    let lists=[rules.global].concat(rules.surfaces);
    var seen:Map<u32,Rule>=Map.empty();
    var ok:Bool=true;
    for entries in lists {
        ok=ok && length(entries)<=64;
        for a in entries {
            let id=a.stack.id;
            ok=ok && (a.stage=="material" || a.stage=="lit") && is_finite(a.order) &&
                look.ruleOk(a.stack,count) && seen.get_or(id,a)==a;
            seen=seen.set(id,a);
        }
    }
    return ok;
}
fn batch(w:World,b:look.Book,rules:Rules,u:c.Upload)->Result<Batch,String> {
    if !foldl(w.albedo,true,fn(v)=>fn(ok)=>ok && v<=16777216) {return Err("Invalid albedo reference");}
    let source=w.rest.fold(fn(data)=>data,fn(unit)=>w.data);
    if w.count>quot_or(length(source),16,0) {return Err("Expected 16 floats per authored splat");}
    if !valid(rules,length(b.stacks)) || !look.validBook(b) {return Err("Invalid material or lit rule set");}
    let sets=rules.surfaces.map(fn(local)=>group(rules.global.concat(local),u));
    return Ok(Batch{raw:source,groups:[group(rules.global,u)].concat(sets),book:b});
}
fn point(v:c.Point)->r.Point {return r.point(v.x,v.y,v.z);}
fn firstSample(s:c.Source)->c.Sample {
    let zero=c.Point{x:0f64,y:0f64,z:0f64};
    return s.sample.at_or(0,c.Sample{position:zero,worldPosition:zero,normal:[],time:0f64});
}
fn samplePoint(mask:Mask,s:c.Source)->r.Point {
    let first=firstSample(s);
    return if mask.world {point(first.worldPosition)} else {point(first.position)};
}
fn amount(mask:Mask,reading:Option<f64>)->f64 {
    if reading==None {return 0f64;}
    let value=reading.fold(fn(v)=>v,fn(unit)=>0f64);
    if !is_finite(value) {return 0f64;}
    return effects.coverage(value,mask.lo,mask.hi,mask.mode,mask.invert);
}
fn coverage(mask:Mask,s:c.Source)->f64 {
    let p=samplePoint(mask,s);
    let reading:Option<f64>=match mask.source {
        Some(a)=>masks.sample(a,p,firstSample(s).time),
        None=>Some(effects.axis(p,mask.axis,mask.offset)),
    };
    return amount(mask,reading);
}
fn queryAt(m:Mask)->Option<queries.Query> {
    return m.source.fold(fn(kind)=>masks.request(kind),fn(unit)=>None);
}
pub fn coverageWith(mask:Mask,s:c.Source,probe:fn(queries.Address)->queries.Reply)->f64 {
    return match queryAt(mask) {
        None=>coverage(mask,s),
        Some(q)=>amount(mask,queries.answer(q,probe(askAt(q,mask,s)))),
    };
}
record Answer {id:u32,value:f64,}
fn weight(a:Rule,s:c.Source,answers:List<Answer>)->f64 {
    var found:Option<f64>=None;
    for reply in answers {if reply.id==a.stack.id {found=Some(reply.value);}}
    return found.fold(fn(v)=>v,fn(unit)=>a.mask.fold(fn(m)=>coverage(m,s),fn(empty)=>1f64));
}
fn lightRule(a:Rule,s:c.Source,answers:List<Answer>)->c.Rule {
    return c.Rule{id:a.stack.id,weight:a.stack.weight,stackAmount:a.stack.stackAmount,mask:weight(a,s,answers)};
}
fn rgb(v:r.Point)->c.RGB {return c.rgb(v.x,v.y,v.z);}
fn triple(v:c.RGB)->r.Point {return r.point(v.r,v.g,v.b);}
// Material operations use the unrounded mask at the authored center.
// Albedo references are one-based RGB24, unlike the packed splat color.
// The original linear transfer retains both dimming and highlights.
fn material(b:look.Book,rules:List<Rule>,s:c.Source,answers:List<Answer>)->c.RGB {
    let referenced=length(s.albedo)>0;
    let base=if referenced {rgb(stages.unpack(f64_from_u32(s.albedo.at_or(0,0))))} else {s.color};
    var changed:c.RGB=base;
    for a in rules {
        let strength=stages.amount(a.stack.weight,a.stack.stackAmount,weight(a,s,answers));
        if strength>0f64 {
            changed=c.applyWeight(changed,look.sample(b,a.stack.id,changed),strength);
        }
    }
    if !referenced {return changed;}
    if changed==base {return s.color;}
    return rgb(stages.repaint(triple(s.color),triple(base),triple(changed)));
}
record Cache {colors:Map<u64,c.RGB>,out:Buffer<c.Surface>,}
fn append(cache:Cache,b:look.Book,slot:u32,g:Group,s:c.Source,answers:List<Answer>)->Cache {
    // 25-bit reference (0 means absent) and 24-bit packed color. The
    // remaining 15 bits separate sets. Larger set indices bypass caching.
    let painted=length(g.paint)>0;
    let reusable=painted && !g.masked && slot<32768 && s.packed<=16777215;
    let key=wrapping_shl(word_widen_u32_to_u64(slot),49)|s.cacheKey;
    let known=reusable && cache.colors.contains(key);
    let color=if known {cache.colors.get_or(key,s.color)} else {
        if painted {material(b,g.paint,s,answers)} else {s.color}
    };
    let next=if reusable && !known {cache.colors.set(key,color)} else {cache.colors};
    let shade=g.shade.map(fn(a)=>lightRule(a,s,answers));
    let v=c.Surface{packed:s.packed,painted:painted,paint:color,shade:shade};
    return Cache{colors:next,out:cache.out.push(v)};
}
// Probe selected query rules only, once at each surface's unanimated
// center. Pass values, not callbacks, through the color stack and cache.
record Ask {id:u32,mask:Mask,field:queries.Query,}
fn add(items:List<Ask>,id:u32,m:Mask)->List<Ask> {
    return queryAt(m).fold(fn(q)=>items.concat([Ask{id:id,mask:m,field:q}]),fn(unit)=>items);
}
fn questions(group:Group)->List<Ask> {
    if !group.masked {return [];}
    var out:List<Ask>=[];
    for a in group.paint.concat(group.shade) {
        out=a.mask.fold(fn(m)=>add(out,a.stack.id,m),fn(unit)=>out);
    }
    return out;
}
fn askAt(field:queries.Query,m:Mask,s:c.Source)->queries.Address {
    let p=samplePoint(m,s);
    return queries.Address{field:field.field,target:queries.Target.Point(p),args:field.args};
}
fn answered(row:Ask,response:queries.Reply)->Answer {
    return Answer{id:row.id,value:amount(row.mask,queries.answer(row.field,response))};
}
record Location {slot:u32,group:Group,source:c.Source,}
fn locate(w:World,b:Batch,i:u32)->Location {
    let slot=w.owners.at_or(i,0);
    let none=Group{paint:[],shade:[],masked:false};
    let g=b.groups.at_or(slot,b.groups.at_or(0,none));
    let source=c.sourceAt(b.raw,w.pixels,i,w.albedo.at_or(i,0),g.masked);
    return Location{slot:slot,group:g,source:source};
}
fn resolve(cache:Cache,b:Batch,l:Location)->Cache {
    return append(cache,b.book,l.slot,l.group,l.source,[]);
}
fn resolveWith(cache:Cache,b:Batch,l:Location,ask:List<List<Ask>>,probe:fn(queries.Address)->queries.Reply)->Cache {
    let group=ask.at_or(l.slot,ask.at_or(0,[]));
    if length(group)==0 {return resolve(cache,b,l);}
    let replies=group.map(fn(a)=>answered(a,probe(askAt(a.field,a.mask,l.source))));
    return append(cache,b.book,l.slot,l.group,l.source,replies);
}
fn rows(w:World,b:Batch)->List<c.Surface> {
    let start=Cache{colors:Map.empty(),out:Buffer.empty()};
    let built=repeat_until(w.count,start,fn(state)=>false,fn(i)=>fn(state)=>resolve(state,b,locate(w,b,i)));
    return built.out.freeze();
}
fn hasRules(rules:Rules)->Bool {
    return length(rules.global)>0 || foldl(rules.surfaces,false,fn(groupRules)=>fn(ok)=>ok || length(groupRules)>0);
}
fn enabled(u:c.Upload)->Bool {return u.stage=="" || u.stage=="material" || u.stage=="lit";}
// Preparing the groups and sampling the fields are separate so the
// caller can reuse a target plan with different immutable snapshots.
record Plan {world:World,batch:Option<Batch>,upload:c.Upload,}
fn idle(w:World,rules:Rules,u:c.Upload)->Plan {
    let idleUpload=c.Upload{..u,planned:u.planned || hasRules(rules),surfaces:[]};
    return Plan{world:w,batch:None,upload:idleUpload};
}
pub fn prepare(w:World,b:look.Book,rules:Rules,u:c.Upload)->Result<Plan,String> {
    if !hasRules(rules) || !enabled(u) {return Ok(idle(w,rules,u));}
    let bakes=batch(w,b,rules,u)?;
    return Ok(Plan{world:w,batch:Some(bakes),upload:u});
}
pub fn emit(plan:Plan)->c.Upload {
    return match plan.batch {
        Some(b)=>c.Upload{..plan.upload,planned:true,surfaces:rows(plan.world,b)},
        None=>plan.upload,
    };
}
pub fn upload(w:World,b:look.Book,rules:Rules,u:c.Upload)->Result<c.Upload,String> {
    let plan=prepare(w,b,rules,u)?;
    return Ok(emit(plan));
}
pub fn emitWith(plan:Plan,probe:fn(queries.Address)->queries.Reply)->c.Upload {
    if plan.batch==None {return plan.upload;}
    let b=plan.batch.fold(fn(active)=>active,fn(unit)=>Batch{raw:[],groups:[],book:look.book([])});
    let ask=b.groups.map(fn(g)=>questions(g));
    let start=Cache{colors:Map.empty(),out:Buffer.empty()};
    let built=repeat_until(plan.world.count,start,fn(state)=>false,
        fn(i)=>fn(state)=>resolveWith(state,b,locate(plan.world,b,i),ask,probe));
    return c.Upload{..plan.upload,planned:true,surfaces:built.out.freeze()};
}
