module Studio.RenderMaterialSurface;

import "std:json" as j;
import "pixel_values.ink" as v;
import "portauthor_document.ink" as d;
import "portauthor_mutations.ink" as objects;
import "render_material_stacks.ink" as tables;
import "render_material_controls.ink" as c;
import "render_material_optics.ink" as optics;
import "lighting_materials.ink" as light;

// Walk objects in an authored surface. Arrays are immutable data and do
// not recurse. Authored layers have the last word over generated lobes.
record Frame {fields:List<j.Member>,kind:String,index:u32,changes:List<j.Member>,}
record Work {node:Frame,path:List<Frame>,error:String,}
fn opened(raw:j.Json)->Frame {
    return Frame{fields:v.fields(raw),kind:v.text(d.get(raw,"type")),index:0,changes:[]};
}
fn pending(s:Frame)->j.Member {return s.fields.at_or(s.index,d.member("",j.null()));}
fn finished(s:Frame)->j.Json {
    let value=j.object(s.fields);
    return if length(s.changes)>0 {d.overlay(value,s.changes)} else {value};
}
fn advance(s:Frame)->Frame {return Frame{..s,index:s.index+1};}
fn changed(s:Frame,value:j.Json)->Frame {
    let update=d.member(pending(s).key,value);
    return Frame{..advance(s),changes:s.changes.concat([update])};
}
fn patch(s:Work,replacement:Result<j.Json,String>)->Work {
    return match replacement {
        Ok(value)=>Work{..s,node:changed(s.node,value)},
        Err(issue)=>Work{..s,error:issue},
    };
}
fn complete(f:Frame)->Bool {return f.index==length(f.fields);}
fn done(s:Work)->Bool {return s.error!="" || (length(s.path)==0 && complete(s.node));}
fn visit(s:Work)->Work {
    let f=s.node;
    if complete(f) {
        let i=length(s.path)-1;
        let parent=s.path.at_or(i,f);
        let next=if length(f.changes)==0 {advance(parent)} else {changed(parent,finished(f))};
        return Work{node:next,path:s.path.take(i),error:""};
    }
    let item=pending(f);
    if f.kind=="colorLut" && item.key=="lut" {return patch(s,tables.lut(item.value));}
    if f.kind=="colorStack" && item.key=="stack" {return patch(s,tables.stack(item.value));}
    if d.object(item.value) {return Work{node:opened(item.value),path:s.path.concat([f]),error:""};}
    return Work{..s,node:advance(f)};
}
fn normalize(raw:j.Json)->Result<j.Json,String> {
    let start=Work{node:opened(raw),path:[],error:""};
    let end=repeat_until(4294967295,start,fn(s)=>done(s),fn(i)=>fn(s)=>visit(s));
    if end.error!="" {return Err(end.error);}
    return Ok(finished(end.node));
}

fn diffuse(f:light.Finish)->j.Json {
    return j.object([tables.label("type","tint"),tables.label("blend","multiply"),c.vector("color",f.diffuse),
        d.member("strength",j.number("1"))]);
}
fn reflection(f:light.Finish)->j.Json {
    return j.object([tables.label("type","reflection"),c.numeric("f0",f.reflectionF0),d.member("power",j.number("5")),
        c.numeric("strength",f.reflectionStrength),c.vector("sky",f.sky),c.vector("horizon",f.horizon),c.vector("ground",f.ground)]);
}
fn specular(width:j.Member,pigment:List<f64>,gain:f64)->j.Json {
    return j.object([tables.label("type","specular"),width,c.vector("color",pigment),c.numeric("strength",gain)]);
}
fn settings(f:light.Finish,coat:c.Coating)->j.Json {
    let top=specular(c.numeric("roughness",f.coatRoughness),coat.color,f.coatStrength);
    let body=specular(c.vector("roughness",f.roughness),f.specular,f.strength);
    let layers=[d.member("control-diffuse",diffuse(f)),d.member("control-reflection",reflection(f)),
        d.member("control-specular",body),d.member("control-coating",top)];
    return j.object([d.member("layers",j.object(layers))]);
}
record Base {authored:j.Json,override:j.Json,tint:List<f64>,}
fn base(input:j.Json,tint:List<f64>)->Result<Base,String> {
    let previous=d.get(input,"surface");
    let compiled=optics.present(d.get(previous,"materialControls"));
    let authored=normalize(if compiled {d.get(previous,"materialOverrides")} else {previous})?;
    let override=if compiled {d.get(previous,"materialOpticalOverride")} else {d.get(input,"optical")};
    return Ok(Base{authored:authored,override:override,tint:tint});
}
fn resolve(b:Base,f:light.Finish,control:c.Controls)->j.Json {
    let stock=settings(f,control.coating);
    let merged=objects.combine(stock,b.authored);
    let info=[d.member("materialControls",c.descriptor(control)),d.member("materialOverrides",b.authored),
        c.vector("materialBaseColor",b.tint)];
    if optics.present(b.override) {return d.overlay(merged,info.concat([d.member("materialOpticalOverride",b.override)]));}
    return d.overlay(merged,info);
}
