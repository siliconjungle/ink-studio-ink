module Studio.RenderMaterialStacks;

import "std:json" as j;
import "pixel_values.ink" as v;
import "portauthor_document.ink" as d;
import "render_material_controls.ink" as c;
import "render_stage_cube.ink" as table;
import "render_stage_recipe.ink" as recipe;
import "render_stage_space.ink" as space;
import "render_color_stages.ink" as color;

// SurfaceLook.merge normalizes color tables embedded in authored layers.
// Share the display-stage reader and leave the original red-fastest data
// array intact. A stack is portable source here, before palette binding.
fn label(key:String,value:String)->j.Member {return d.member(key,j.text(value));}
fn rgb(key:String,x:color.RGB)->j.Member {return c.vector(key,[x.r,x.g,x.b]);}
fn name(p:space.Profile)->String {
    if p.p3 {return if p.linear {"display-p3-linear"} else {"display-p3"};}
    return if p.linear {"srgb-linear"} else {"srgb"};
}
fn profile(p:space.Profile)->j.Json {
    let range=j.object([rgb("min",p.lo),rgb("max",p.hi)]);
    return j.object([label("space",name(p)),label("outOfRange",p.policy),d.member("range",range)]);
}
fn contract(p:space.Contract)->j.Member {
    return d.member("color",j.object([d.member("input",profile(p.input)),d.member("output",profile(p.output))]));
}
fn lut(raw:j.Json)->Result<j.Json,String> {
    let item=table.prepare(raw)?;
    let cube=item.cube;
    let header=[label("format","ink-studio/lut"),d.member("version",j.number("1")),d.member("size",d.get(raw,"size"))];
    let title=item.title.fold(fn(t)=>[label("title",t)],fn(unit)=>[]);
    let mode=if cube.trilinear {"trilinear"} else {"tetrahedral"};
    let domain=[label("interpolation",mode),rgb("domainMin",cube.lo),rgb("domainMax",cube.hi)];
    let policy:List<j.Member>=if d.has(raw,"domainPolicy") {[label("domainPolicy",cube.policy)]} else {[]};
    let transform=item.color.fold(fn(p)=>[contract(p)],fn(unit)=>[]);
    let base=header.concat(title).concat(domain).concat(policy).concat(transform);
    return Ok(j.object(base.concat([d.member("data",d.get(raw,"data"))])));
}

fn slotList(row:j.Json,n:u32)->Bool {
    let a=v.items(row);
    return length(a)>0 && length(a.filter(fn(q)=>v.word(q,47)>=n))==0;
}
fn roleTable(raw:j.Json,n:u32)->Bool {
    return d.object(raw) && length(v.fields(raw).filter(fn(row)=>!slotList(row.value,n)))==0;
}
// RGB display stages require one LUT when baked. The authoring layer
// also accepts a palette remap carrying up to 48 source swatches.
fn remap(raw:j.Json,rows:List<j.Json>)->Result<recipe.Recipe,String> {
    let base=j.object(v.fields(raw).filter(fn(m)=>m.key!="baked"));
    let body=recipe.readOne(base)?;
    let one=rows.at_or(0,j.null());
    let baked=d.get(raw,"baked");
    let palette=v.items(d.get(baked,"palette"));
    if length(rows)!=1 || d.get(one,"enabled")==j.boolean(false) || c.amount(v.fields(one),"amount",1f64,false)!=1f64 ||
        !v.only(v.fields(baked),["source","error","palette","roles"]) || !recipe.metrics(d.get(baked,"error")) {
        return Err("A baked palette needs an active remap and approximation metrics");
    }
    if length(palette)==0 || length(palette)>48 || length(palette.filter(fn(x)=>v.word(x,16777215)>16777215))>0 ||
        d.has(baked,"roles") && !roleTable(d.get(baked,"roles"),length(palette)) {return Err("Invalid baked palette");}
    return Ok(recipe.Recipe{..body,source:Some(d.get(baked,"source"))});
}
fn read(raw:j.Json)->Result<recipe.Recipe,String> {
    let rows=v.items(d.get(raw,"steps"));
    if d.has(raw,"baked") && d.get(rows.at_or(0,j.null()),"type")==j.text("paletteRemap") {return remap(raw,rows);}
    return recipe.readOne(raw);
}
fn append(before:Result<List<j.Json>,String>,step:j.Json)->Result<List<j.Json>,String> {
    let items=before?;
    if d.get(step,"type")!=j.text("lut") {return Ok(items.concat([step]));}
    let normalized=lut(d.get(step,"lut"))?;
    return Ok(items.concat([d.overlay(step,[d.member("lut",normalized)])]));
}
fn layer(doc:j.Json,child:Option<j.Json>)->Result<j.Json,String> {
    var rows:Result<List<j.Json>,String>=Ok([]);
    for item in v.items(d.get(doc,"steps")) {rows=append(rows,item);}
    let normalized=rows?;
    let items=d.member("steps",j.array(normalized));
    if child==None {return Ok(d.overlay(doc,[items]));}
    let source=child.fold(fn(x)=>x,fn(unit)=>j.null());
    let baked=d.overlay(d.get(doc,"baked"),[d.member("source",source)]);
    return Ok(d.overlay(doc,[items,d.member("baked",baked)]));
}
fn stack(raw:j.Json)->Result<j.Json,String> {
    if raw==j.boolean(false) {return Ok(raw);}
    var chain:List<j.Json>=[];
    var next:Option<j.Json>=Some(raw);
    var error:String="";
    for i in 0..9 {
        if next!=None {
            let item=next.fold(fn(x)=>x,fn(unit)=>j.null());
            let body=read(item);
            chain=[item].concat(chain);
            next=match body {Ok(value)=>value.source,Err(msg)=>None,};
            error=match body {Ok(value)=>"",Err(msg)=>msg,};
        }
    }
    if error!="" {return Err(error);}
    if next!=None {return Err("At most eight baked tables may wrap a stack");}
    var result:Result<j.Json,String>=Ok(j.null());
    for item in chain {
        if error=="" {
            result=layer(item,next);
            error=match result {Ok(value)=>"",Err(msg)=>msg,};
            next=match result {Ok(value)=>Some(value),Err(msg)=>None,};
        }
    }
    return result;
}
