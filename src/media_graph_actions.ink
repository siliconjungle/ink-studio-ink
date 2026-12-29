module Studio.MediaGraphActions;
import "std:json" as j;
import "media_graph_records.ink" as v;
import "media_graph_input.ink" as input;
import "portauthor_document.ink" as d;
import "portauthor_records.ink" as keyOrder;
import "animation_events.ink" as chars;
import "portmedia_core.ink" as kernel;

record Binding {action:String,input:String,chord:String,deadZone:f64,scale:f64,}
record Profile {name:String,actions:List<String>,bindings:List<Binding>,}
fn name(s:String,allowDigit:Bool)->Bool {
    let size=string_byte_len(s);
    let first=chars.byte(s,0);
    if size==0 || size>48 || !(v.alpha(first) || (allowDigit && v.digit(first))) {return false;}
    var ok:Bool=true;
    var i:u32=1;
    while ok && i<size limit 47 {
        let b=chars.byte(s,i);
        ok=v.alpha(b) || v.digit(b) || b==45 || b==95;
        i=i+1;
    }
    return ok;
}
fn control(s:String)->Bool {
    let n=string_byte_len(s);
    let colon=string_find(s,":",0).fold(fn(i)=>i,fn(u)=>n);
    return n<=97 && colon<n && string_slice(s,0,colon).fold(fn(x)=>name(x,false),fn(u)=>false) &&
        string_slice(s,colon+1,n).fold(fn(x)=>name(x,true),fn(u)=>false);
}
fn chord(raw:j.Json)->Result<String,String> {
    let modifiers=v.items(raw).map(fn(x)=>v.string(x));
    if !v.isArray(raw) || length(modifiers)>8 || !foldl(modifiers,true,fn(x)=>fn(ok)=>ok && name(x,false)) ||
        !v.distinct(modifiers) {return Err("Invalid input modifiers");}
    let bytes=modifiers.map(fn(s)=>buffer_fill(string_byte_len(s),0).freeze().map_indexed(fn(i)=>fn(x)=>chars.byte(s,i)));
    let order=keyOrder.orderedKeys(bytes);
    var key:String="";
    for i in order {
        let part=modifiers.at_or(i,"");
        key=if key=="" {part} else {string_concat(key,string_concat("+",part))};
    }
    return Ok(key);
}
fn binding(action:String,raw:j.Json)->Result<Binding,String> {
    let source=if v.isString(raw) {v.string(raw)} else {d.text(raw,"input")};
    let dead=v.read(raw,"deadZone",0f64);
    let scale=v.read(raw,"scale",1f64);
    if !control(source) || !kernel.binding(dead,scale) {return Err("Invalid action binding");}
    let modifiers=chord(v.field(raw,"modifiers",j.array([])))?;
    return Ok(Binding{action:action,input:source,chord:modifiers,deadZone:dead,scale:scale});
}
fn add(previous:Result<Profile,String>,key:String,raw:j.Json)->Result<Profile,String> {
    let profile=previous?;
    let b=binding(key,raw)?;
    if foldl(profile.bindings,false,fn(x)=>fn(hit)=>hit || (x.input==b.input && x.chord==b.chord)) {
        let extra=if b.chord=="" {""} else {string_concat(" + ",b.chord)};
        let label=string_concat(profile.name,string_concat(": ",string_concat(b.input,extra)));
        return Err(string_concat("A control already has an action in ",label));
    }
    return Ok(Profile{..profile,bindings:profile.bindings.concat([b])});
}
fn action(previous:Result<Profile,String>,pair:j.Member)->Result<Profile,String> {
    let profile=previous?;
    let values=v.items(pair.value);
    if !name(pair.key,false) || !v.isArray(pair.value) || length(values)>16 {return Err("Invalid input action");}
    let start:Result<Profile,String>=Ok(Profile{..profile,actions:profile.actions.concat([pair.key])});
    return foldl(values,start,fn(x)=>fn(before)=>add(before,pair.key,x));
}
fn compile(pair:j.Member)->Result<Profile,String> {
    let entries=d.fields(pair.value);
    if !name(pair.key,false) || length(entries)==0 || length(entries)>128 {return Err("Invalid input context");}
    let start:Result<Profile,String>=Ok(Profile{name:pair.key,actions:[],bindings:[]});
    return foldl(entries,start,fn(x)=>fn(before)=>action(before,x));
}
fn selectContext(contexts:j.Json,context:String)->Result<Profile,String> {
    let groups=d.fields(contexts);
    if length(groups)==0 || length(groups)>16 {return Err("Input needs 1..16 contexts");}
    let profiles=groups.map(fn(pair)=>compile(pair));
    let errors=profiles.map(fn(r)=>r.fold(fn(x)=>"",fn(e)=>e)).filter(fn(s)=>s!="");
    if length(errors)>0 {return Err(errors.at_or(0,"Invalid input context"));}
    let i=d.index(groups,context);
    return profiles.at_or(i,Err(string_concat("Unknown input context: ",context)));
}
fn level(profile:Profile,actionName:String,values:List<j.Member>)->Result<j.Member,String> {
    let bindings=profile.bindings.filter(fn(b)=>b.action==actionName && b.chord=="");
    var strongest:f64=0f64;
    var valid:Bool=true;
    // Device order resolves ties. The state sample has no held modifiers.
    for pair in values {
        let raw=if v.boolean(pair.value) {choose(pair.value==j.boolean(true),1f64,0f64)} else {d.number(pair.value)};
        if is_finite(raw) {
            for b in bindings {
                if pair.key==b.input {
                    valid=valid && raw>=-1f64 && raw<=1f64;
                    strongest=kernel.action(raw,b.deadZone,b.scale,strongest);
                }
            }
        }
    }
    if !valid {return Err("Input values must be in [-1, 1]");}
    return Ok(v.num(actionName,strongest));
}
pub fn actions(state:j.Json,contexts:j.Json,context:String)->Result<j.Json,String> {
    let profile=selectContext(contexts,context)?;
    let values=d.fields(state);
    let rows=profile.actions.map(fn(key)=>level(profile,key,values));
    let errors=rows.map(fn(x)=>x.fold(fn(m)=>"",fn(e)=>e)).filter(fn(s)=>s!="");
    if length(errors)>0 {return Err(errors.at_or(0,""));}
    return Ok(j.object(rows.map(fn(x)=>x.fold(fn(m)=>m,fn(e)=>d.member("",j.null())))));
}
pub fn inputActions(state:j.Json,contexts:j.Json,context:String)->Result<input.Output,String> {
    let value=actions(state,contexts,context)?;
    return Ok(input.Output{value:value});
}
