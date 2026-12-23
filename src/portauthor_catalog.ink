module StudioAuthorCatalog;
import "portauthor_schema.ink" as schema;

pub fn materials()->List<String> {return schema.materials();}
pub fn layers()->List<String> {return schema.layers();}
pub fn fields()->List<String> {return schema.fields();}
pub fn lookFields()->List<String> {return schema.lookFields();}
pub fn subfields(group:String)->List<String> {return schema.subfields(group);}
pub fn shape(group:String,keys:List<String>)->Bool {return schema.shape(group,keys);}
pub fn number(x:f64,lo:f64,hi:f64)->Bool {return schema.inRange(x,lo,hi);}
pub fn property(group:String,key:String,dry:f64,wet:f64,pair:Bool,allow:Bool)->Bool {
    return schema.property(group,key,schema.Coefficient{dry:dry,wet:wet,pair:pair},allow);
}
record Coating {constant:Bool,dry:f64,wet:f64,}
pub fn profile(rows:List<List<Coating>>,amount:f64)->List<List<f64>> {
    var result:Buffer<List<f64>>=Buffer.empty();
    for row in rows {
        var values:Buffer<f64>=Buffer.empty();
        for x in row {
            values=values.push(if x.constant {x.dry} else {schema.blend(x.dry,x.wet,amount)});
        }
        result=result.push(values.freeze());
    }
    return result.freeze();
}
pub fn effect(key:String,dry:f64,wet:f64,a:f64,b:f64,c:f64,color:Bool)->Bool {
    if key=="rut" {return number(dry,0f64,16f64) && number(wet,0f64,16f64);}
    if key=="spray" {return number(dry,0f64,32f64) && number(wet,0f64,32f64) && number(a,0.01f64,50f64) &&
        number(b,0.02f64,3f64) && number(c,0.001f64,1f64) && color;}
    if key=="sound" {return number(dry,0f64,4f64) && number(wet,0f64,4f64) && number(a,0f64,10f64);}
    return key=="shake" && number(dry,0f64,1f64) && number(wet,0f64,1f64) &&
        number(a,0.02f64,2f64) && number(b,1f64,60f64);
}
fn lower(c:u32)->Bool {return c>=97 && c<=122;}
fn digit(c:u32)->Bool {return c>=48 && c<=57;}
pub fn name(chars:List<u32>,namespace:Bool,cue:Bool)->Bool {
    var segment:u32=0;
    var count:u32=0;
    var valid:Bool=true;
    for c in chars {
        if namespace && c==47 {
            valid=valid && segment>0 && segment<=48;
            count=count+1;
            segment=0;
        } else {
            valid=valid && (lower(c) || (segment>0 && (digit(c) || c==45 || (cue && (c==46 || c==95 || c==47)))));
            segment=segment+1;
        }
    }
    return valid && segment>0 && ((cue && segment<=128) || segment<=48) && count==(if namespace {1} else {0});
}
pub fn color(chars:List<u32>)->Bool {
    var valid:Bool=length(chars)==7 && chars.at_or(0,0)==35;
    var i:u32=0;
    for c in chars {
        valid=valid && (i==0 || digit(c) || (c>=65 && c<=70) || (c>=97 && c<=102));
        i=i+1;
    }
    return valid;
}
pub fn dimensions(w:f64,h:f64,count:f64)->Bool {return schema.imageSize(w,h,count);}
pub fn pixels(values:List<f64>)->Bool {
    var valid:Bool=true;
    for x in values {valid=valid && number(x,0f64,255f64) && floor(x)==x;}
    return valid;
}
pub fn revision(x:f64)->Bool {return number(x,1f64,9007199254740991f64) && floor(x)==x;}
pub fn reference(has:Bool,valid:Bool,versioned:Bool,version:f64)->u32 {
    if !has {return 0;}
    if !valid || (versioned && !revision(version)) {return 2;}
    return 1;
}
// Slot order drives catalog callbacks. Duplicate assets are read every
// time, while reports retain the final version at the first ID's position.
pub fn references(flags:List<Bool>)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for yes in flags {
        if yes {out=out.push(i);}
        i=i+1;
    }
    return out.freeze();
}
pub fn images(ids:List<u32>)->List<u32> {
    var indices:Buffer<u32>=buffer_fill(length(ids),0);
    var count:u32=0;
    var i:u32=0;
    for id in ids {
        if id>=count {count=id+1;}
        indices=indices.set(id,i);
        i=i+1;
    }
    return indices.freeze().take(count);
}
pub fn lookup(found:Bool,versioned:Bool,same:Bool)->u32 {
    if !found {return 1;}
    if versioned && !same {return 2;}
    return 0;
}
pub fn search(required:List<String>,rows:List<List<String>>,eligible:List<Bool>)->List<u32> {
    var result:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for row in rows {
        var matchRow:Bool=eligible.at_or(i,false);
        for term in required {
            var found:Bool=false;
            for word in row {found=found || word==term;}
            matchRow=matchRow && found;
        }
        if matchRow {result=result.push(i);}
        i=i+1;
    }
    return result.freeze();
}
pub fn selected(flags:List<Bool>)->List<String> {
    var result:Buffer<String>=Buffer.empty();
    var i:u32=0;
    for key in schema.fields() {
        if flags.at_or(i,false) {result=result.push(key);}
        i=i+1;
    }
    return result.freeze();
}
pub fn unique(tags:List<String>)->Bool {
    var valid:Bool=length(tags)>0 && length(tags)<=24;
    var i:u32=0;
    for tag in tags {
        for other in tags.take(i) {valid=valid && tag!=other;}
        i=i+1;
    }
    return valid;
}
