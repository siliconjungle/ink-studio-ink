module Studio.DioramaValues;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_references.ink" as refs;
import "portauthor_data_text.ink" as text;
import "geometry_voxel_text.ink" as utf;
import "animation_events.ink" as names;
import "diorama_data.ink" as data;
import "diorama_schema.ink" as schema;

fn cat(parts:List<String>)->String {return foldl(parts,"",fn(s)=>fn(out)=>string_concat(out,s));}
fn join(parts:List<String>)->String {
    return foldl(parts,"",fn(s)=>fn(out)=>if out=="" {s} else {cat([out,", ",s])});
}
fn child(prefix:String,key:String)->String {return if prefix=="" {key} else {cat([prefix,".",key])};}
fn at(prefix:String,i:u32)->String {return cat([prefix,"[",d.token(f64_from_u32(i)),"]"]);}
fn keys(row:j.Json)->List<String> {return d.fields(row).map(fn(v)=>v.key);}
fn textOf(v:j.Json)->String {return j.as_text(v).fold(fn(s)=>s,fn(e)=>"");}
fn name(v:j.Json)->Bool {
    let s=textOf(v);
    return names.nonblank(s)&&length(utf.units(s))<=256;
}
fn bool(v:j.Json)->Bool {return v==j.boolean(false)||v==j.boolean(true);}
fn positive(v:j.Json)->Bool {let n=d.number(v);return is_finite(n)&&n>0f64;}
fn word(v:j.Json)->String {return d.display(j.object([d.member("value",v)]),"value");}
fn stringify(v:j.Json)->String {
    let stream=text.Stream{output:"",pending:[text.piece("",v)]};
    let end=repeat_until(4294967295,stream,fn(s)=>length(s.pending)==0,fn(i)=>fn(s)=>text.emit(s));
    return end.output;
}
fn min(a:u32,b:u32)->u32 {return if a<b {a} else {b};}
fn distance(a:List<u32>,b:List<u32>)->u32 {
    // Suggestions only use edit distances zero, one and two.
    if length(a)>length(b)+2||length(b)>length(a)+2 {return 3;}
    var row:List<u32>=buffer_fill(length(b)+1,0).freeze().map_indexed(fn(i)=>fn(v)=>i);
    var i:u32=0;
    for c in a {
        i=i+1;
        var cells:Buffer<u32>=Buffer.empty();
        var prev:u32=i;
        cells=cells.push(prev);
        var k:u32=0;
        for x in b {
            let replace=row.at_or(k,0)+(if x==c {0} else {1});
            prev=min(replace,1+min(prev,row.at_or(k+1,0)));
            cells=cells.push(prev);
            k=k+1;
        }
        row=cells.freeze();
    }
    return row.at_or(length(b),0);
}
fn suggest(value:String,options:List<String>,fallback:String)->String {
    let input=utf.units(value);
    var hint:String=fallback;
    var best:u32=3;
    for key in options {
        let width=distance(input,utf.units(key));
        if width<best {
            hint=cat(["did you mean \"",key,"\"?"]);
            best=width;
        }
    }
    return hint;
}
fn known(row:j.Json,path:String,allowed:List<String>)->List<data.Problem> {
    var out:Buffer<data.Problem>=Buffer.empty();
    for item in d.fields(row) {
        let key=item.key;
        if !schema.contains(allowed,key) {
            let hint=suggest(key,allowed,string_concat("what may be written: ",join(allowed)));
            out=out.push(data.error(child(path,key),cat(["nothing is called \"",key,"\" here"]),hint));
        }
    }
    return out.freeze();
}
fn vector(v:j.Json,count:u32)->Bool {
    let list=refs.items(v);
    return length(list)==count&&foldl(list,true,fn(a)=>fn(ok)=>ok&&is_finite(d.number(a)));
}
fn simple(v:j.Json,kind:String)->Bool {
    if kind=="num" {return is_finite(d.number(v));}
    if kind=="pos" {return positive(v);}
    if kind=="vec3" {return vector(v,3);}
    if kind=="vec2" {return vector(v,2);}
    if kind=="str" {return refs.string(v);}
    if kind=="bool" {return bool(v);}
    if kind=="list" {return refs.array(v);}
    if kind=="obj" {return d.object(v)||refs.array(v);}
    let list=refs.items(v);
    if kind=="profile" {return length(list)>=2&&foldl(list,true,fn(p)=>fn(ok)=>ok&&vector(p,2));}
    return length(list)>=2&&(kind!="box"||length(list)==2)&&foldl(list,true,fn(p)=>fn(ok)=>ok&&vector(p,3));
}
fn description(kind:String)->String {
    if kind=="num" {return "a number";}
    if kind=="pos" {return "a number above 0";}
    if kind=="vec3" {return "three numbers [x, y, z]";}
    if kind=="vec2" {return "two numbers";}
    if kind=="str" {return "text";}
    if kind=="bool" {return "true or false";}
    if kind=="list" {return "a list";}
    if kind=="obj" {return "an object";}
    if kind=="profile" {return "a list of [height 0..1, radius] pairs";}
    if kind=="box" {return "two corners [[x, y, z], [x, y, z]]";}
    return "a list of two or more [x, y, z] points";
}
fn alts(kind:String)->List<String> {
    if kind=="num|vec3" {return ["num","vec3"];}
    if kind=="num|vec2" {return ["num","vec2"];}
    if kind=="num|vec2|profile" {return ["num","vec2","profile"];}
    return [kind];
}
fn outline(v:j.Json,path:String)->List<data.Problem> {
    if !d.object(v)&&!refs.array(v) {
        return [data.error(path,"an outline is { \"svg\": path } or { \"ngon\": sides, \"r\": size } or { \"star\": points, \"r\": outer, \"inner\": inner } or { \"rect\": [w, h] } or { \"gear\": teeth, \"r\": size }","")];
    }
    var issues:List<data.Problem>=[];
    if length(["svg","ngon","star","rect","gear"].filter(fn(k)=>d.has(v,k)))!=1 {
        issues=[data.error(path,"an outline is one of svg, ngon, star, rect, gear","")];
    }
    if d.has(v,"svg")&&!refs.string(d.get(v,"svg")) {
        issues=issues.concat([data.error(child(path,"svg"),"the path is text, as in an SVG file (\"M0 0 L10 0 ...\")","")]);
    }
    return issues;
}
fn value(v:j.Json,kind:String,path:String)->List<data.Problem> {
    if kind=="" {return [];}
    let options=schema.choices(kind);
    if length(options)>0 {
        if schema.contains(options,textOf(v)) {return [];}
        return [data.error(path,cat(["\"",word(v),"\" is not one of the choices"]),string_concat("choices: ",join(options)))];
    }
    if kind=="join" {
        let ways=schema.joins();
        if schema.contains(ways,textOf(v)) {return [];}
        return [data.error(path,cat(["no way of joining called \"",word(v),"\""]),suggest(word(v),ways,string_concat("ways: ",join(ways))))];
    }
    if kind=="outline" {return outline(v,path);}
    let types=alts(kind);
    if foldl(types,false,fn(t)=>fn(ok)=>ok||simple(v,t)) {return [];}
    let msg=foldl(types,"",fn(t)=>fn(out)=>cat([out,if out=="" {"this should be "} else {" or "},description(t)]));
    return [data.error(path,msg,string_concat("it is ",stringify(v)))];
}
fn index(n:f64,size:u32)->Bool {return is_finite(n)&&n>=0f64&&n==floor(n)&&n<f64_from_u32(size);}
fn palette(pal:j.Json,roles:j.Json)->List<data.Problem> {
    let list=refs.items(pal);
    let n=length(list);
    var out:Buffer<data.Problem>=Buffer.empty();
    if n<2||!foldl(list,true,fn(v)=>fn(ok)=>ok&&is_finite(d.number(v))) {
        out=out.push(data.error("palette","a palette is a list of colours as numbers",
            "for example [460811, 1382172, ...] (or 0x07080b in a .js file)"));
    } else {
        if n>48 {out=out.push(data.error("palette",string_concat("a palette holds 48 colours at most; this has ",d.token(f64_from_u32(n))),
            "the picture is reduced to the palette by a shader that takes 48"));}
    }
    for role in d.fields(roles) {
        let path=child("roles",role.key);
        let ramp=refs.items(role.value);
        if length(ramp)==0 {out=out.push(data.error(path,"a role is a list of palette numbers, dark to light",""));}
        for v in ramp {
            if !index(d.number(v),n) {
                out=out.push(data.error(path,cat(["colour ",word(v)," is not in the palette (0 to ",d.token(f64_from_u32(n)-1f64),")"]),""));
            }
        }
    }
    return out.freeze();
}

fn asciiName(s:String,mask:Bool)->Bool {
    let n=string_byte_len(s);
    if n==0||(mask&&n>64) {return false;}
    return repeat_until(n,true,fn(ok)=>!ok,fn(i)=>fn(ok)=>letter(s,i,mask));
}
fn letter(s:String,i:u32,mask:Bool)->Bool {
    let c=string_byte_at(s,i).fold(fn(q)=>q,fn(u)=>0);
    return (c>=97&&c<=122)||(c>=48&&c<=57)||((!mask||i>0)&&(c==45||(mask&&c==95)));
}
fn unit(n:f64)->Bool {return n>=0f64&&n<=1f64;}
fn channel(key:String,v:j.Json)->Bool {
    if key=="color"||key=="emission" {
        return vector(v,3)&&foldl(refs.items(v),true,fn(x)=>fn(ok)=>ok&&d.number(x)>=0f64&&(key=="emission"||d.number(x)<=1f64));
    }
    if key=="normal" {return vector(v,3)&&length(refs.items(v).filter(fn(q)=>d.number(q)!=0f64))>0;}
    if key=="masks" {
        return d.object(v)&&foldl(d.fields(v),true,fn(m)=>fn(ok)=>ok&&asciiName(m.key,true)&&unit(d.number(m.value)));
    }
    return unit(d.number(v));
}
fn channels(v:j.Json,path:String)->List<data.Problem> {
    if !d.object(v) {return [data.error(path,"model material channels need an object","")];}
    let issues=known(v,path,["color","emission","roughness","metallic","normal","masks"]);
    let invalid=d.fields(v).filter(fn(m)=>!channel(m.key,m.value));
    return issues.concat(invalid.map(fn(m)=>data.error(child(path,m.key),"invalid model material channel","")));
}
fn role(raw:j.Json,path:String,roles:j.Json)->List<data.Problem> {
    let options=keys(roles);
    let value=textOf(raw);
    if !refs.string(raw) {
        return [data.error(path,"a material is a role name, or { \"role\": name, ... }",string_concat("roles: ",join(options)))];
    }
    if !d.has(roles,value) {
        let hint=suggest(value,options,string_concat("roles: ",join(options)));
        return [data.error(path,cat(["no role called \"",value,"\" in this style"]),hint)];
    }
    return [];
}
fn material(v:j.Json,path:String,roles:j.Json,size:u32)->List<data.Problem> {
    if !d.object(v)&&!refs.array(v) {return role(v,path,roles);}
    var out:List<data.Problem>=known(v,path,["role","ramp","noise","scale","glow","over","surface","model","lookAsset","albedo",
        "materialId","surfaceId","pixelStyle","glass","optical","controls","engraving"]);
    if d.has(v,"glass")&&!bool(d.get(v,"glass")) {out=out.concat([data.error(child(path,"glass"),"expected a boolean","")]);}
    for key in ["materialId","surfaceId"] {
        if d.has(v,key)&&!name(d.get(v,key)) {out=out.concat([data.error(child(path,key),string_concat(key," must be a name"),"")]);}
    }
    if d.has(v,"model") {out=out.concat(channels(d.get(v,"model"),child(path,"model")));}
    let ramp=d.get(v,"ramp");
    if ramp!=j.null()&&ramp!=j.boolean(false)&&ramp!=j.text("")&&d.number(ramp)!=0f64 {
        if !refs.array(ramp)||length(refs.items(ramp).filter(fn(q)=>!index(d.number(q),size)))>0 {
            let msg=cat(["a ramp is a list of palette numbers (0 to ",d.token(f64_from_u32(size)-1f64),")"]);
            out=out.concat([data.error(child(path,"ramp"),msg,"")]);
        }
        return out;
    }
    let over=d.get(v,"over");
    if d.has(over,"role") {out=out.concat(role(d.get(over,"role"),child(path,"over.role"),roles));}
    return out.concat(role(d.get(v,"role"),path,roles));
}
