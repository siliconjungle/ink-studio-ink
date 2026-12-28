module Studio.RenderStageStack;

import "render_color_stages.ink" as c;
import "render_stage_pixels.ink" as frames;
import "pixel_look.ink" as pixel;
import "rig.ink" as r;

// KIT.rendering.colorStages.create. Stable, zero-based stack IDs are
// shared by material, lit, pool and frame rules. The colors here are the
// display values used by render-stages.js, before RGBA8 or half rounding.
record Book {stacks:List<List<pixel.Step>>,medium:List<c.Active>,palettes:List<Option<c.Palette>>,}
record Source {stages:c.Stages,book:Book,}
record Display {post:frames.Look,lit:List<c.StagePage>,}
pub fn book(stacks:List<List<pixel.Step>>)->Book {
    return Book{stacks:stacks,medium:[],palettes:[]};
}
fn stepsOk(steps:List<pixel.Step>)->Bool {
    return foldl(steps,true,fn(s)=>fn(ok)=>ok && s.kind!="paletteRemap" && pixel.validStep(s));
}
fn ruleOk(a:c.Active,n:u32)->Bool {
    return a.id<n && a.weight>=0f64 && a.weight<=1f64 && a.stackAmount>=0f64 && a.stackAmount<=1f64;
}
fn valid(rules:List<c.Active>,n:u32)->Bool {
    return foldl(rules,true,fn(a)=>fn(ok)=>ok && ruleOk(a,n));
}
fn validBook(b:Book)->Bool {
    if length(b.palettes)>0 && length(b.palettes)!=length(b.stacks) {return false;}
    let ok=foldl(b.palettes,true,fn(item)=>fn(good)=>good && item.fold(fn(p)=>c.validPalette(p),fn(unit)=>true));
    return ok && valid(b.medium,length(b.stacks)) && foldl(b.stacks,true,fn(steps)=>fn(good)=>good && stepsOk(steps));
}
fn complete(s:c.Stages,n:u32)->Bool {
    let surface=foldl(s.surfaces.groups,true,fn(rules)=>fn(ok)=>ok && valid(rules,n));
    return surface && foldl(s.frame.rules,true,fn(rule)=>fn(ok)=>ok && ruleOk(rule.stack,n));
}
fn sample(b:Book,i:u32,v:c.RGB)->c.RGB {
    if !c.finite(v) {return v;}
    if length(b.palettes)>0 {
        let policy=b.palettes.at_or(i,None);
        if policy!=None {return policy.fold(fn(p)=>c.quantizeStage(p,v,0,0,false),fn(unit)=>v);}
    }
    return pixel.stackSample(b.stacks.at_or(i,[]),v,0,1f64);
}
fn paint(b:Book,id:u32,t:f64,v:c.RGB)->c.RGB {
    if t<=0f64 {return v;}
    if length(b.palettes)>0 && b.palettes.at_or(id,None)!=None {
        return if t>=0.5f64 {sample(b,id,v)} else {v};
    }
    return c.applyWeight(v,sample(b,id,v),t);
}
fn change(b:Book,rule:c.Active,v:c.RGB)->c.RGB {
    return paint(b,rule.id,rule.weight*rule.stackAmount,v);
}
fn apply(b:Book,rules:List<c.Active>,input:c.RGB)->c.RGB {
    return foldl(rules,input,fn(rule)=>fn(v)=>change(b,rule,v));
}
fn medium(b:Book,v:c.RGB)->c.RGB {
    if length(b.medium)==0 {return v;}
    return pixel.clamp(apply(b,b.medium,v));
}
fn combine(b:Book,u:c.Upload)->Result<c.Stages,String> {
    return c.upload(c.create(),u,fn(i,v)=>sample(b,i,v),fn(v)=>medium(b,v));
}
// Lit gates follow four-bit mask sampling and group assignment. In
// particular a nonzero sub-half palette still has its own identity
// table. Resolve once here rather than in every LUT texel callback.
fn gate(b:Book,a:c.Active)->c.Active {
    if b.palettes.at_or(a.id,None)==None {return a;}
    let active=a.weight*a.stackAmount>=0.5f64;
    return c.Active{id:a.id,weight:choose(active,1f64,0f64),stackAmount:1f64};
}
fn litGates(b:Book,s:c.Stages)->c.Stages {
    if length(b.palettes)==0 {return s;}
    let groups=s.surfaces.groups.map(fn(row)=>row.map(fn(a)=>gate(b,a)));
    return c.Stages{..s,surfaces:c.Plan{..s.surfaces,groups:groups}};
}
pub fn prepare(b:Book,u:c.Upload,w:u32,h:u32)->Result<Source,String> {
    if !validBook(b) {return Err("Expected display RGB color stacks");}
    let s=combine(b,u)?;
    if !complete(s,length(b.stacks)) {return Err("Invalid stage stack reference or weight");}
    return Ok(Source{stages:c.resize(litGates(b,s),w,h),book:b});
}
// Trace the authored transfer without lookup quantization.
pub fn trace(s:Source,p:r.Point,v:c.RGB)->c.Trace {
    return c.trace(s.stages,p,v,fn(id,input)=>sample(s.book,id,input));
}
// A picker can query the eight stored texels without allocating a full
// 25-cubed table. Round each corner before interpolation, as at display.
fn corner(b:Book,rules:List<c.Active>,index:u32,wide:Bool)->c.RGB {
    return c.lookupTexel(rules,index,wide,fn(id,v)=>sample(b,id,v));
}
fn filtered(b:Book,rules:List<c.Active>,v:c.RGB,wide:Bool)->c.RGB {
    return c.sampleWith(v,fn(i)=>corner(b,rules,i,wide));
}
fn frameLayer(s:Source,i:u32,v:c.RGB)->c.RGB {
    let empty=c.Layer{channel: -1f64,amount:0f64,rules:[]};
    let layer=s.stages.frame.layers.at_or(i,empty);
    return filtered(s.book,layer.rules,v,s.stages.frame.volume!=None);
}
pub fn preview(s:Source,p:c.Pixel,cam:c.Camera)->c.RGB {
    return c.present(s.stages,p,cam,fn(i,v)=>frameLayer(s,i,v));
}
pub fn previewLit(s:Source,slot:u32,input:c.RGB)->c.RGB {
    if slot==0 || slot>length(s.stages.surfaces.groups) {return input;}
    return filtered(s.book,s.stages.surfaces.groups.at_or(slot-1,[]),input,false);
}

// Reuse the native stage stream when presenting many pixels. Surface
// tables stay independent so a lit slot never selects a frame transfer.
pub fn page(b:Book,t:c.LookupTable,first:u32,count:u32)->c.StagePage {
    return c.tablePage(t,first,count,fn(i,v)=>sample(b,i,v));
}
pub fn checkedPage(b:Book,t:c.LookupTable,first:u32,count:u32)->Result<c.StagePage,String> {
    let output=page(b,t,first,count);
    if first<15625 && count>0 && length(output.words)==0 {
        return Err("Lookup color outside its declared range or table domain");
    }
    return Ok(output);
}
fn layers(b:Book,jobs:List<c.LookupTable>)->Result<List<c.StagePage>,String> {
    var output:Buffer<c.StagePage>=Buffer.empty();
    var problem:String="";
    for job in jobs {
        if problem=="" {
            let row=checkedPage(b,job,0,15625);
            output=match row {Ok(value)=>output.push(value),Err(e)=>output,};
            problem=match row {Ok(value)=>"",Err(e)=>e,};
        }
    }
    if problem!="" {return Err(problem);}
    return Ok(output.freeze());
}
pub fn bake(s:Source)->Result<Display,String> {
    let stream=c.stream(s.stages)?;
    let litPages=layers(s.book,stream.lit)?;
    let framePages=layers(s.book,stream.frame)?;
    let post=frames.checked(s.stages,stream,framePages)?;
    return Ok(Display{post:post,lit:litPages});
}
pub fn lit(s:Display,slot:u32,input:c.RGB)->c.RGB {
    if slot==0 || slot>length(s.lit) {return input;}
    let table=s.lit.at_or(slot-1,c.StagePage{offset:0,words:[]});
    return c.lit(input,1f64,table.words);
}
