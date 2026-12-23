module StudioPortPixelPresets;
import "js_math.ink" as m;

record Asset { id:String,label:String,width:u32,height:u32,durations:List<f64>,roles:List<String>, }
record Clip { id:String,label:String,width:u32,height:u32,duration:f64,swatchRoles:List<String>, }
pub fn catalog(art:List<Asset>)->List<Clip> {
    return art.map(fn(a)=>Clip{id:a.id,label:a.label,width:a.width,height:a.height,
        duration:foldl(a.durations,0f64,fn(d)=>fn(t)=>t+d),swatchRoles:a.roles});
}
fn lookup(names:List<String>,name:String)->u32 {
    var found:u32=length(names);
    var index:u32=0;
    for key in names {
        if key==name { found=index; }
        index=index+1;
    }
    return found;
}
pub fn swatches(roles:List<String>,keys:List<String>)->List<u32> {
    return roles.map(fn(role)=>lookup(keys,role));
}
record Part { id:String,delay:f64,keys:List<List<f64>>, }
record Cue { id:String,start:f64,offsets:List<List<f64>>, }
record Effect { cues:List<Cue>,period:f64,repeat:Bool,valid:Bool, }
fn shift(key:List<f64>,x:f64,y:f64)->List<f64> {
    return [key.at_or(0,0f64),key.at_or(1,0f64)+x,key.at_or(2,0f64)+y];
}
pub fn preset(name:String,variant:String,parts:List<Part>,clips:List<Clip>,start:f64,period:f64,custom:Bool,x:f64,y:f64)->Effect {
    var span:f64=0f64;
    var cues:Buffer<Cue>=Buffer.empty();
    for p in parts {
        for clip in clips {
            if clip.id==p.id { span=m.max(span,p.delay+clip.duration); }
        }
        let points=if length(p.keys)==0 { [[0f64,0f64,0f64]] } else { p.keys };
        cues=cues.push(Cue{id:p.id,start:start+p.delay,offsets:points.map(fn(k)=>shift(k,x,y))});
    }
    let auto=name=="star" || (name=="ember" && variant=="bed");
    return Effect{cues:cues.freeze(),period:if custom { period } else { span },repeat:custom || auto,
        valid:!custom || (period>0f64 && period>=span-1e-12f64)};
}
