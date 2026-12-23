module StudioPortPixelLayers;
import "pixel_frame.ink" as f;
import "pixel_mask.ink" as mask;
import "pixel_raster.ink" as paint;
import "js_number.ink" as n;
import "js_math.ink" as m;
import "pixel_brush_paint.ink" as brush;

record Job { layer:u32,close:Bool, }
record Tree { order:List<Job>,parent:List<u32>,locked:List<Bool>, }
pub fn valid_offset(x:f64,y:f64)->Bool {
    return floor(x)==x && floor(y)==y && m.abs(x)<=1000000f64 && m.abs(y)<=1000000f64;
}
fn parent(layers:List<f.Layer>,name:String)->u32 {
    if name=="" { return 0; }
    return f.clip_index(layers,name,length(layers))+1;
}
record Walk { todo:Buffer<f.Job>,jobs:Buffer<Job>, }
fn visit(layers:List<f.Layer>,state:Walk)->Walk {
    let job=state.todo.at_or(state.todo.len()-1,f.Job{ordinal:0,closing:false});
    let row=layers.at_or(job.ordinal,f.empty_layer());
    let todo=state.todo.pop();
    let jobs=state.jobs.push(Job{layer:job.ordinal,close:job.closing});
    if row.kind!="group" || job.closing { return Walk{todo:todo,jobs:jobs}; }
    let close=f.Job{ordinal:job.ordinal,closing:true};
    return Walk{todo:f.children(layers,row.id,todo.push(close)),jobs:jobs};
}
pub fn order(layers:List<f.Layer>,root:String)->List<Job> {
    let seed=Walk{todo:f.children(layers,root,Buffer.empty()),jobs:Buffer.empty()};
    return repeat_until(length(layers)*2,seed,fn(s)=>s.todo.len()==0,fn(i)=>fn(s)=>visit(layers,s)).jobs.freeze();
}
pub fn tree(layers:List<f.Layer>)->Tree {
    var locked:Buffer<Bool>=Buffer.empty();
    var parents:Buffer<u32>=Buffer.empty();
    for row in layers {
        let id=parent(layers,row.parent);
        let lock=row.locked || (id>0 && locked.at_or(id-1,false));
        locked=locked.push(lock);
        parents=parents.push(id);
    }
    return Tree{order:order(layers,""),parent:parents.freeze(),locked:locked.freeze()};
}
record Style { opacity:f64,visible:Bool,locked:Bool,alpha:Bool, }
pub fn style(layer:f.Layer,cel:f64,shown:Bool,references:Bool,alpha:Bool,masked:Bool)->Style {
    let value=layer.opacity*(cel/255f64);
    let visible=f.visible(layer,shown,value,references);
    return Style{opacity:value,visible:visible,locked:layer.locked || layer.kind=="reference",
        alpha:visible && (alpha || value!=1f64 || layer.blend!="normal" || (layer.kind!="group" && masked))};
}
record State { pixels:List<f.Pixel>,trace:List<u32>, }
pub fn blank(size:u32)->State {
    let trace:Buffer<u32>=buffer_fill(size,0);
    return State{pixels:buffer_fill(size,f.blank()).freeze(),trace:trace.freeze()};
}
record ResultLayer { state:State,coverage:List<u32>,issue:String, }
fn source(group:State,slots:List<i32>,alpha:List<u32>)->f.Source {
    let raw=paint.Raw{slots:slots,alpha:alpha,work:paint.untouched(),issue:""};
    return f.Source{raw:raw,group:group.pixels,trace:group.trace,uses_alpha:false};
}
pub fn overlay(width:u32,height:u32,layer:f.Layer,owner:u32,opacity:f64,colors:List<u32>,clip:List<u32>,
    base:State,group:State,slots:List<i32>,alpha:List<u32>)->ResultLayer {
    let style=f.Style{id:layer.id,opacity:opacity,kind:layer.kind,protect:layer.protect,owner:owner,blend:f.blend_mode(layer.blend)};
    let input=source(group,slots,alpha);
    let g=mask.Grid{width:width,height:height};
    let initial=f.Overlay{pixels:buffer(base.pixels),trace:buffer(base.trace),coverage:buffer_fill(width*height,0),issue:""};
    let out=repeat_until(width*height,initial,fn(o)=>o.issue!="",fn(i)=>fn(o)=>f.paint_cell(g,input,style,colors,clip,i,o));
    return ResultLayer{state:State{pixels:out.pixels.freeze(),trace:out.trace.freeze()},coverage:out.coverage.freeze(),issue:out.issue};
}
record Sample { slot:i32,color:u32,alpha:u32,status:String,effective:i32,before:f.Pixel,after:f.Pixel,written:Bool, }
pub fn observe(row:f.Layer,opacity:f64,shown:Bool,visible:Bool,colors:List<u32>,clip:List<u32>,
    before:State,after:State,group:State,slots:List<i32>,alpha:List<u32>)->Sample {
    let a=before.pixels.at_or(0,f.blank());
    let b=after.pixels.at_or(0,f.blank());
    let input=source(group,slots,alpha);
    let initial=f.observe(0,row,opacity,shown,visible,input,colors,clip,0,a,b,Buffer.empty());
    let first=initial.at_or(0,f.Observation{ordinal:0,opacity:0f64,visible:false,clip:0,slot: -1,rgb:0,alpha:0,
        state:"",effective:None,before:None,after:None});
    let out=repeat_until(length(before.pixels),first,fn(old)=>false,fn(i)=>fn(old)=>
        trace_write(row,opacity,shown,visible,input,colors,clip,i,before,after,old));
    let effective=out.effective.fold(fn(v)=>n.int32(f64_from_u32(v)),fn(unit)=> -1);
    return Sample{slot:first.slot,color:first.rgb,alpha:if first.slot<0 { 0 } else { first.alpha },status:out.state,
        effective:effective,before:out.before.fold(fn(v)=>v,fn(unit)=>a),after:out.after.fold(fn(v)=>v,fn(unit)=>b),
        written:out.after.fold(fn(v)=>true,fn(unit)=>false)};
}
fn trace_write(row:f.Layer,opacity:f64,shown:Bool,visible:Bool,input:f.Source,colors:List<u32>,clip:List<u32>,
    i:u32,before:State,after:State,old:f.Observation)->f.Observation {
    let current=f.observe(0,row,opacity,shown,visible,input,colors,clip,i,before.pixels.at_or(i,f.blank()),
        after.pixels.at_or(i,f.blank()),Buffer.empty()).at_or(0,old);
    if current.effective.fold(fn(v)=>false,fn(unit)=>true) { return old; }
    return f.Observation{..current,after:current.after.fold(fn(v)=>Some(v),fn(unit)=>old.after)};
}
// Each event advances to the next host read, preserving callback order
// and allowing the host to release a group's backing store at close.
record Event { layer:u32,owner:u32,base:u32,clip:u32,masked:Bool,read:Bool,open:Bool,
    close:Bool,capture:Bool,begin:Bool,trace:Bool,shown:Bool, }
record Program { jobs:List<Job>,events:List<Event>, }
pub fn program(layers:List<f.Layer>,references:Bool,trace:Bool,all:Bool,target:String)->Program {
    let jobs=order(layers,"");
    var events:Buffer<Event>=Buffer.empty();
    var visible:Buffer<Bool>=buffer_fill(length(layers)+1,true);
    for job in jobs {
        let layer=layers.at_or(job.layer,f.empty_layer());
        let base=parent(layers,layer.parent);
        let clip=parent(layers,layer.clip);
        let masked=clip>0 && layers.at_or(clip-1,f.empty_layer()).kind=="mask";
        let group=layer.kind=="group";
        let shown=visible.at_or(base,true);
        if group && !job.close {
            visible=visible.set(job.layer+1,f.visible(layer,shown,layer.opacity,references));
        }
        events=events.push(Event{layer:job.layer,owner:job.layer+1,base:base,clip:clip,masked:masked,
            read:!group,open:group && !job.close,close:job.close,capture:!group && (all || target==layer.id),
            begin:trace && !job.close,trace:trace,shown:shown});
    }
    return Program{jobs:jobs,events:events.freeze()};
}
record Branch { state:State,alpha:Bool, }
record EventResult { branch:Branch,coverage:List<u32>,issue:String,style:Style,samples:List<Sample>, }
pub fn execute(width:u32,height:u32,event:Event,row:f.Layer,references:Bool,colors:List<u32>,clip:List<u32>,
    base:Branch,child:Branch,slots:List<i32>,alpha:List<u32>,has_alpha:Bool,cel:f64)->EventResult {
    let attrs=style(row,cel,event.shown,references,if event.read { has_alpha } else { child.alpha },event.masked);
    let size=width*height;
    if event.open {
        return EventResult{branch:Branch{state:blank(size),alpha:false},coverage:[],issue:"",style:attrs,samples:[]};
    }
    let zero:u32=0;
    let result=if attrs.visible {
        overlay(width,height,row,event.owner,attrs.opacity,colors,clip,base.state,child.state,slots,alpha)
    } else { ResultLayer{state:base.state,coverage:buffer_fill(size,zero).freeze(),issue:""} };
    let samples=if event.trace && result.issue=="" {
        [observe(row,attrs.opacity,event.shown,attrs.visible,colors,clip,base.state,result.state,child.state,slots,alpha)]
    } else { [] };
    return EventResult{branch:Branch{state:result.state,alpha:base.alpha || attrs.alpha},
        coverage:result.coverage,issue:result.issue,style:attrs,samples:samples};
}
record Trace { owner:u32,underOwner:u32,underSlot:i32, }
pub fn owners(trace:List<u32>)->List<Trace> {
    return trace.map(fn(t)=>Trace{owner:f.owner(t),underOwner:f.under_owner(t),underSlot:n.int32(f64_from_u32(f.under_swatch(t)))-1});
}
record Step { status:String,alpha:u32, }
pub fn contributors(layers:List<f.Layer>,steps:List<Step>,jobs:List<Job>)->List<Bool> {
    let count=length(layers)+1;
    var shown:Buffer<Bool>=buffer_fill(count,false);
    shown=shown.set(0,true);
    var used:Buffer<Bool>=buffer_fill(count,false);
    var i:u32=length(jobs);
    for tick in jobs {
        i=i-1;
        let job=jobs.at_or(i,Job{layer:0,close:false});
        let row=layers.at_or(job.layer,f.empty_layer());
        if row.kind!="group" || job.close {
            let step=steps.at_or(job.layer,Step{status:"",alpha:0});
            let paints=step.status=="paint" || step.status=="knockout";
            let scope=parent(layers,row.parent);
            let selected=used.at_or(job.layer+1,false) || (shown.at_or(scope,false) && paints);
            used=used.set(job.layer+1,selected);
            if selected && row.clip!="" { used=used.set(parent(layers,row.clip),true); }
            if row.kind=="group" { shown=shown.set(job.layer+1,selected); }
            if selected && paints && step.alpha==255 && (step.status=="knockout" || row.blend=="normal") { shown=shown.set(scope,false); }
        }
    }
    return used.freeze();
}
record Merge { target:String,inputs:List<u32>,removed:List<u32>,next:List<u32>,issue:String, }
fn fail(message:String)->Merge { return Merge{target:"",inputs:[],removed:[],next:[],issue:message}; }
fn sibling(layers:List<f.Layer>,row:f.Layer,index:u32)->u32 {
    return repeat_until(index,index,fn(k)=>false,fn(i)=>fn(k)=>
        if layers.at_or(i,f.empty_layer()).parent==row.parent { i } else { k });
}
fn check_merge(layers:List<f.Layer>,row:f.Layer,plan:Merge,group:Bool)->Merge {
    var consumed:Map<u32,Bool>=Map.empty();
    var issue:String="";
    for i in plan.inputs {
        let input=layers.at_or(i,f.empty_layer());
        if issue=="" && (input.locked || input.protect || input.kind=="surface") {
            issue=string_concat("Merge cannot consume locked, protected or bound surface layer ",input.id);
        }
        consumed=consumed.set(i+1,true);
    }
    if issue!="" { return fail(issue); }
    if row.locked { return fail(string_concat("Layer ",string_concat(row.id," is locked"))); }
    if group { consumed=consumed.set(parent(layers,row.id),true); }
    var next:Buffer<u32>=Buffer.empty();
    var pos:u32=0;
    for layer in layers {
        if !consumed.get_or(pos+1,false) && consumed.get_or(parent(layers,layer.clip),false) && issue=="" {
            issue=string_concat("Merge would change the clipping source for ",layer.id);
        }
        if !consumed.get_or(pos+1,false) || layer.id==plan.target { next=next.push(pos); }
        pos=pos+1;
    }
    return Merge{..plan,next:next.freeze(),issue:issue};
}
fn down(layers:List<f.Layer>,row:f.Layer,i:u32)->Merge {
    let prior=sibling(layers,row,i);
    let lower=layers.at_or(prior,f.empty_layer());
    if i==prior || row.kind!="paint" || lower.kind!="paint" || !row.visible || !lower.visible ||
        lower.clip!="" || (row.clip!="" && row.clip!=lower.id) {
        return fail("Merge down needs two visible paint siblings with clipping contained in the pair");
    }
    return Merge{target:lower.id,inputs:[prior,i],removed:[i],next:[],issue:""};
}
pub fn merge(layers:List<f.Layer>,kind:String,id:String,valid:Bool)->Merge {
    let i=f.clip_index(layers,id,length(layers));
    let row=layers.at_or(i,f.empty_layer());
    if kind=="merge-down" {
        let plan=down(layers,row,if i<length(layers) { i } else { 0 });
        if plan.issue!="" { return plan; }
        return check_merge(layers,row,plan,false);
    }
    if kind=="flatten-group" && row.kind=="group" {
        let removed=order(layers,id).filter(fn(job)=>!job.close).map(fn(job)=>job.layer);
        if length(removed)==0 { return fail("Flatten needs a group with children"); }
        return check_merge(layers,row,Merge{target:id,inputs:removed.sort(),removed:removed,next:[],issue:""},true);
    }
    if kind=="flatten" && valid {
        if i<length(layers) { return fail("Flatten needs a new layer ID"); }
        let all=layers.map_indexed(fn(j)=>fn(layer)=>j);
        return check_merge(layers,row,Merge{target:id,inputs:all,removed:all,next:[],issue:""},false);
    }
    return fail("Choose a paint layer, group, or new ID for the requested merge");
}
pub fn colors(slots:List<i32>,mixed:List<u32>,palette:List<u32>)->List<i32> {
    return slots.map_indexed(fn(i)=>fn(slot)=>if slot<0 { -1 } else {
        n.int32(f64_from_u32(mixed.at_or(i,f.color_at(palette,slot)))) });
}
record Bake { color:String,knockout:Bool, }
pub fn bake(slot:i32,owner:u32,keep:Bool,rgb:u32)->Bake {
    return Bake{color:if slot>=0 { brush.color_text(rgb) } else { "" },knockout:slot<0 && keep && owner!=0};
}
// The pinned stack stops accumulating alpha after the first partial pixel.
pub fn opacity(values:List<u32>)->List<u32> {
    var alpha:Buffer<u32>=Buffer.empty();
    var partial:Bool=false;
    for v in values {
        alpha=alpha.push(if partial { 255 } else { v });
        partial=partial || v!=255;
    }
    return if partial { alpha.freeze() } else { [] };
}
pub fn inspection(slot:i32,alpha:List<u32>)->u32 {
    return alpha.at_or(0,if slot<0 { 0 } else { 255 });
}
