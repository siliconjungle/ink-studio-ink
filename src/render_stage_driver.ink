module Studio.RenderStageDriver;

import "std:json" as json;
import "render_color_stages.ink" as c;
import "render_stage_settings.ink" as settings;
import "render_stage_stack.ink" as look;
import "render_stage_material.ink" as mat;
import "render_stage_select.ink" as pick;
import "render_shadow_art.ink" as art;
import "render_driven_mask.ink" as masks;
import "render_spatial_grade.ink" as spatial;
import "render_look_inputs.ink" as inputs;
import "render_look_templates.ink" as templates;
import "pixel_look.ink" as pixel;
import "portsky_order.ink" as sorting;

// render-stages.js prepare, plan and optics. Resolve an ordered set of
// scene rules against one captured time and query snapshot. Stable ids
// are the original row numbers, independent of target and sort order.
record Entry {
    stage:String,binding:u32,layout:templates.Layout,selector:Option<art.Rule>,weight:f64,order:f64,
}
record Layer {
    rule:mat.Rule,selector:Option<art.Rule>,steps:List<pixel.Step>,palette:Option<c.Policy>,
    screen:Option<spatial.Mask>,values:inputs.ResultRow,
}
record Plan {layers:List<Layer>,book:look.Book,}
pub fn entry(stage:String,binding:u32,layout:templates.Layout)->Entry {
    return Entry{stage:stage,binding:binding,layout:layout,selector:None,weight:1f64,order:0f64};
}
fn valid(e:Entry,count:u32)->Bool {
    let stage=e.stage=="material" || e.stage=="lit" || e.stage=="frame" || e.stage=="palette";
    return stage && e.binding<count && art.safe(e.order) && settings.unit(e.weight) &&
        e.selector.fold(fn(rule)=>art.targetRule(rule,true),fn(unit)=>true);
}
fn raw(value:Option<json.Json>)->json.Json {return value.fold(fn(v)=>v,fn(unit)=>json.null());}
fn policy(e:Entry,id:u32,t:templates.Resolved,m:masks.Bound,assets:settings.Resources)->Result<Layer,String> {
    if t.palette==None || t.stack!=None {return Err("Expected one palette policy");}
    let palette=settings.paletteFrom(raw(t.palette),assets)?;
    // A strength driver gates a palette at half. A plain undriven
    // binding has already applied its authored palette weight.
    let gain=if t.inputs.controlled {t.inputs.strength} else {1f64};
    let weight=e.weight*gain;
    let active=c.Active{id:id,weight:weight,stackAmount:1f64};
    let rule=mat.Rule{stage:e.stage,stack:active,order:e.order,mask:m.surface};
    let p=c.Policy{palette:palette,weight:weight,masked:m.surface!=None};
    return Ok(Layer{rule:rule,selector:e.selector,steps:[],palette:Some(p),screen:m.screen,values:t.inputs});
}
fn resolve(e:Entry,s:inputs.Session)->Result<templates.Resolved,String> {
    if !valid(e,length(s.rows)) {return Err("Invalid binding, stage, target, order or weight");}
    let row=s.rows.at_or(e.binding,inputs.ResultRow{strength:0f64,params:[],controlled:false});
    return templates.resolve(e.layout,row);
}
fn layer(e:Entry,id:u32,t:templates.Resolved,m:masks.Bound,assets:settings.Resources,
        prepared:Result<settings.Stack,String>)->Result<Layer,String> {
    if e.stage=="palette" {return policy(e,id,t,m,assets);}
    if t.stack==None || t.palette!=None {return Err("Expected one display color stack");}
    let stack=prepared?;
    let active=c.Active{id:id,weight:e.weight,stackAmount:stack.amount};
    let rule=mat.Rule{stage:e.stage,stack:active,order:e.order,mask:m.surface};
    return Ok(Layer{rule:rule,selector:e.selector,steps:stack.steps,palette:None,screen:m.screen,values:t.inputs});
}
fn append(items:List<Layer>,e:Entry,t:Result<templates.Resolved,String>,grade:Option<spatial.Grade>,
        assets:settings.Resources,prepared:Result<settings.Stack,String>)->Result<List<Layer>,String> {
    let doc=t?;
    let m=masks.prepare(doc.mask,grade)?;
    let next=layer(e,length(items),doc,m,assets,prepared)?;
    return Ok(items.concat([next]));
}
pub fn prepare(entries:List<Entry>,s:inputs.Session,grade:Option<spatial.Grade>)->Result<Plan,String> {
    return prepareWith(entries,s,grade,settings.resources());
}
pub fn prepareWith(entries:List<Entry>,s:inputs.Session,grade:Option<spatial.Grade>,assets:settings.Resources)->Result<Plan,String> {
    if length(entries)>64 {return Err("Expected up to 64 driven stages");}
    var layers:Result<List<Layer>,String>=Ok([]);
    for e in entries {
        let resolved=resolve(e,s);
        let stack:Result<settings.Stack,String>=match resolved {
            Ok(doc)=>if doc.stack!=None {settings.stackFrom(raw(doc.stack),assets.paint)} else {Ok(settings.Stack{steps:[],amount:1f64})},
            Err(issue)=>Err(issue),
        };
        layers=match layers {Ok(rows)=>append(rows,e,resolved,grade,assets,stack),Err(err)=>Err(err),};
    }
    let ready=layers?;
    return Ok(Plan{layers:ready,book:look.book(ready.map(fn(step)=>step.steps))});
}
fn ordered(layers:List<Layer>)->List<u32> {
    return sorting.sortedIndices(layers.map(fn(a)=>a.rule.order),layers.map_indexed(fn(i)=>fn(a)=>i));
}
fn policies(p:Plan)->List<c.Policy> {
    var rows:Buffer<c.Policy>=Buffer.empty();
    let selected=p.layers.filter(fn(a)=>a.palette!=None && a.selector==None);
    let available=selected.map(fn(a)=>a.palette);
    for i in ordered(selected) {
        rows=match available.at_or(i,None) {None=>rows,Some(policy)=>rows.push(policy),};
    }
    return rows.freeze();
}
fn screen(a:Layer)->Bool {
    return a.rule.stage=="frame" && (a.rule.mask==None || a.screen!=None);
}
fn frame(a:Layer)->c.FrameRule {
    return c.FrameRule{stack:a.rule.stack,order:a.rule.order,selected:a.selector!=None,mask:a.screen};
}
fn post(p:Plan,base:c.Upload)->c.Upload {
    let frames=p.layers.filter(fn(a)=>screen(a)).map(fn(a)=>frame(a));
    return c.Upload{..base,planned:length(p.layers)>0,frames:frames,palettes:policies(p)};
}
// The returned material plan accepts the same per-point probe as static
// stages. Time and uniform query values were already sampled above.
pub fn surfaces(p:Plan,w:mat.World,meta:art.Metadata,media:List<pick.Medium>,base:c.Upload)->Result<mat.Plan,String> {
    let selected=pick.Selection{meta:meta,media:media,selectors:p.layers.map(fn(a)=>a.selector)};
    let rows=p.layers.filter(fn(a)=>a.rule.stage=="material" || a.rule.stage=="lit");
    let rules=mat.Rules{global:rows.map(fn(a)=>a.rule),surfaces:[]};
    return pick.prepare(w,p.book,rules,post(p,base),selected);
}
pub fn display(p:Plan,w:mat.World,meta:art.Metadata,base:c.Upload,width:u32,height:u32)->Result<look.Source,String> {
    let selected=surfaces(p,w,meta,[],base)?;
    return look.prepare(p.book,mat.emit(selected),width,height);
}

// Optical bindings require selectors and uniform masks. As in the
// original optics.transform, clamping occurs once after the last rule.
record Optics {plan:Plan,indices:List<u32>,}
fn optical(a:Layer)->Bool {
    return a.selector!=None && a.rule.mask==None && (a.rule.stage=="lit" || a.rule.stage=="palette");
}
pub fn optics(entries:List<Entry>,s:inputs.Session)->Result<Optics,String> {
    if length(entries)>32 {return Err("Expected up to 32 optical looks");}
    let p=prepare(entries,s,None)?;
    if !foldl(p.layers,true,fn(a)=>fn(ok)=>ok && optical(a)) {return Err("Expected selected uniform optical inputs");}
    return Ok(Optics{plan:p,indices:ordered(p.layers)});
}
fn ruleAt(layers:List<Layer>,i:u32)->Option<Layer> {
    var found:Option<Layer>=None;
    for row in layers {if row.rule.stack.id==i {found=Some(row);}}
    return found;
}
fn applies(a:Layer,scope:pick.Name)->Bool {
    return a.selector.fold(fn(rule)=>foldl(rule.fields,true,fn(clause)=>fn(ok)=>ok && pick.matches(scope,clause)),fn(unit)=>false);
}
fn tone(a:Layer,b:look.Book,input:c.RGB)->c.RGB {
    return match a.palette {
        None=>look.change(b,a.rule.stack,input),
        Some(p)=>if p.weight>=0.5f64 {c.quantizeStage(p.palette,input,0,0,false)} else {input},
    };
}
pub fn transform(o:Optics,scope:pick.Name,input:c.RGB)->c.RGB {
    var color:c.RGB=input;
    var matched:Bool=false;
    for id in o.indices {
        let row=ruleAt(o.plan.layers,id);
        let use=row.fold(fn(a)=>applies(a,scope),fn(unit)=>false);
        if use {
            color=row.fold(fn(a)=>tone(a,o.plan.book,color),fn(unit)=>color);
            matched=true;
        }
    }
    return if matched {pixel.clamp(color)} else {input};
}
pub fn water(o:Optics,medium:String,base:c.Upload)->c.Upload {
    if !base.optics || base.stage!="" || !base.pool.wet {return base;}
    let scope=pick.Name{target:art.target(),medium:pick.Medium{name:medium,kind:"water"}};
    let pool=base.pool;
    let changed=c.Pool{..pool,tint:transform(o,scope,pool.tint),deepTint:transform(o,scope,pool.deepTint),
        surface:transform(o,scope,pool.surface)};
    return c.Upload{..base,pool:changed};
}
