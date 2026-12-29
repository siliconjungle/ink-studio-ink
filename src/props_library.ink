module Studio.PropsLibrary;
import "rig.ink" as r;
import "js_math.ink" as math;
import "js_number.ink" as js;
import "noise.ink" as noise;
import "splats_provenance.ink" as names;

// kpy-props. An authored library describes each maker by key. The maker
// supplied to place or assign can return scene geometry or a user's own
// value. A Frame retains the original site separately from the drawn size.
record XZ {x:f64,z:f64,}
record Range {lo:f64,hi:f64,}
record Middle {p:r.Point,n:r.Point,s:f64,yaw:f64,sun:f64,}
record Site {
    p:r.Point,n:r.Point,s:f64,yaw:f64,
    sun:Option<f64>,mid:Option<Middle>,center:Option<XZ>,
}
pub fn xz(x:f64,z:f64)->XZ {return XZ{x:x,z:z};}
pub fn span(lo:f64,hi:f64)->Range {return Range{lo:lo,hi:hi};}
pub fn site(p:r.Point,s:f64,yaw:f64)->Site {
    return Site{p:p,n:r.point(0f64,1f64,0f64),s:s,yaw:yaw,sun:None,mid:None,center:None};
}
record Value {key:String,value:f64,}
record Variation {key:String,range:Range,}
record Prop {key:String,needs:List<String>,weight:f64,size:Option<Range>,vary:List<Variation>,}
record Library {name:String,keys:List<String>,props:List<Prop>,weights:List<Value>,}
record Selection {seed:f64,weights:List<Value>,}
pub fn value(key:String,n:f64)->Value {return Value{key:key,value:n};}
pub fn vary(key:String,lo:f64,hi:f64)->Variation {return Variation{key:key,range:span(lo,hi)};}
pub fn prop(key:String,needs:List<String>)->Prop {
    return Prop{key:key,needs:needs,weight:1f64,size:None,vary:[]};
}
pub fn defaults()->Selection {return Selection{seed:1f64,weights:[]};}

fn contains(keys:List<String>,k:String)->Bool {return foldl(keys,false,fn(key)=>fn(old)=>old || key==k);}
fn byte(s:String,i:u32)->u32 {return string_byte_at(s,i).fold(fn(c)=>c,fn(u)=>0);}
fn width(c:u32)->u32 {return if c>=240 {2} else {if c<128 || c>=192 {1} else {0}};}
fn units(s:String)->u32 {
    // JavaScript key.length counts UTF-16 code units, including surrogate pairs.
    return repeat_until(string_byte_len(s),0,fn(n)=>false,fn(i)=>fn(n)=>n+width(byte(s,i)));
}
fn digit(sum:u64,c:u32)->u64 {
    return if c<48 || c>57 {4294967295} else {sum*10+word_widen_u32_to_u64(c-48)};
}
fn property(key:String)->u64 {
    let n=string_byte_len(key);
    if n==0 || n>10 || (n>1 && byte(key,0)==48) {return 4294967295;}
    let digits:u64=repeat_until(n,0,fn(sum)=>sum>=4294967295,fn(i)=>fn(sum)=>digit(sum,byte(key,i)));
    return if digits>=4294967295 {4294967295} else {digits};
}
// Object.keys and the for-in over vary visit array indices first. A
// duplicate replaces its earlier value without moving the property.
fn order(keys:List<String>)->List<u32> {
    // Intern once so a repeated key has the first ordinal and last value.
    // The prefix lets the dictionary distinguish an empty property name.
    let fields=names.dictionary(keys.map(fn(k)=>string_concat("k",k)));
    var last:Buffer<u32>=buffer_fill(length(fields.first),0);
    var i:u32=0;
    for id in fields.ids {last=last.set(id-1,i);i=i+1;}
    let indices=last.freeze();
    let sortKeys=fields.first.map_indexed(fn(j)=>fn(first)=>
        wrapping_shl(property(keys.at_or(first,"")),32)|word_widen_u32_to_u64(j));
    return sortKeys.sort().map(fn(code)=>indices.at_or(word_narrow_u64_to_u32(code&4294967295),0));
}
fn ordered(v:List<Variation>)->List<Variation> {
    if length(v)<2 {return v;}
    return order(v.map(fn(x)=>x.key)).map(fn(i)=>v.at_or(i,vary("",0f64,0f64)));
}
pub fn library(name:String,rows:List<Prop>)->Library {
    var data:Buffer<Prop>=Buffer.empty();
    for i in order(rows.map(fn(row)=>row.key)) {
        let row=rows.at_or(i,prop("",[]));
        data=data.push(Prop{..row,vary:ordered(row.vary)});
    }
    let props=data.freeze();
    return Library{name:name,keys:props.map(fn(row)=>row.key),props:props,
        weights:props.map(fn(row)=>value(row.key,row.weight))};
}
fn read(table:List<Value>,key:String,fallback:f64)->f64 {
    return foldl(table,fallback,fn(v)=>fn(prev)=>if v.key==key {v.value} else {prev});
}
pub fn withWeights(lib:Library,more:List<Value>)->Library {
    let all=lib.weights.concat(more);
    let w=order(all.map(fn(v)=>v.key)).map(fn(i)=>all.at_or(i,value("",0f64)));
    return Library{..lib,weights:w};
}
fn enabled(lib:Library,key:String)->f64 {
    let w=read(lib.weights,key,0f64);
    return if js.truthy(w) {w} else {1f64};
}
pub fn only(lib:Library,keys:List<String>)->Library {
    let w=lib.keys.map(fn(k)=>value(k,if contains(keys,k) {enabled(lib,k)} else {0f64}));
    return Library{..lib,weights:w};
}

// Omitted and empty handles are missing roles. Distinct roles may share
// a material. The renderer owns the values the handles refer to.
record Material {role:String,id:String,}
record Look {px:f64,materials:List<Material>,}
pub fn material(role:String,id:String)->Material {return Material{role:role,id:id};}
pub fn look(px:f64,roles:List<String>)->Look {return Look{px:px,materials:roles.map(fn(k)=>material(k,k))};}
pub fn resolve(style:Look,role:String)->String {
    return foldl(style.materials,"",fn(m)=>fn(old)=>if m.role==role {m.id} else {old});
}
fn available(row:Prop,style:Look)->Bool {
    return foldl(row.needs,true,fn(role)=>fn(ok)=>ok && resolve(style,role)!="");
}
fn stream(raw:f64)->noise.Stream {
    let word=js.uint32(raw);
    return noise.mulberry32(if word==0 {1} else {word});
}
fn at3(p:r.Point,salt:f64)->noise.Stream {
    let y=if js.truthy(p.y) {p.y} else {0f64};
    return stream(js.round(p.x*977f64)*31f64+js.round(p.z*557f64)*17f64+js.round(y*131f64)+salt);
}
fn mix(a:Range,t:f64)->f64 {return a.lo+t*(a.hi-a.lo);}
fn random(rng:noise.Stream,i:u32)->f64 {return noise.fraction(noise.random_word(rng.state,i));}
record Frame {
    key:String,q:Site,style:Look,s:f64,px:f64,unit:f64,c:f64,sn:f64,
    values:List<Value>,random:noise.Stream,
}
pub fn at(f:Frame,x:f64,y:f64,z:f64)->r.Point {
    return r.point(f.q.p.x+(x*f.c-z*f.sn)*f.unit,f.q.p.y+y*f.unit,f.q.p.z+(x*f.sn+z*f.c)*f.unit);
}
pub fn variation(f:Frame,key:String)->f64 {return read(f.values,key,0f64);}
pub fn rnd(f:Frame,i:u32)->f64 {return random(f.random,i);}
fn frame(row:Prop,q:Site,style:Look)->Frame {
    let rng=at3(q.p,7f64+f64_from_u32(units(row.key))*13f64);
    let values=row.vary.map_indexed(fn(i)=>fn(v)=>value(v.key,mix(v.range,random(rng,i))));
    let n=length(values);
    let s=q.s*row.size.fold(fn(a)=>mix(a,random(rng,n)),fn(u)=>1f64);
    let px=if js.truthy(style.px) {style.px} else {0.08f64};
    let yaw=if js.truthy(q.yaw) {q.yaw} else {0f64};
    return Frame{key:row.key,q:q,style:style,s:s,px:px,unit:px*s,c:math.cos(yaw),sn:math.sin(yaw),
        values:values,random:noise.advance(rng,if row.size==None {n} else {n+1})};
}
fn prepare(lib:Library,key:String,q:Site,style:Look)->Result<Option<Frame>,String> {
    let rows=lib.props.filter(fn(v)=>v.key==key);
    if length(rows)==0 {
        let reason=string_concat("K.props.place: '",string_concat(key,"' is not in the library '"));
        return Err(string_concat(reason,string_concat(lib.name,"'")));
    }
    let row=rows.at_or(0,prop("",[]));
    return Ok(if available(row,style) {Some(frame(row,q,style))} else {None});
}
pub fn place<T>(lib:Library,key:String,q:Site,style:Look,make:fn(Frame)->T)->Result<Option<T>,String> {
    let ready=prepare(lib,key,q,style)?;
    return Ok(ready.map(fn(f)=>make(f)));
}

record Pool {props:List<Prop>,total:f64,salt:f64,}
fn pool(lib:Library,style:Look,o:Selection)->Pool {
    var total:f64=0f64;
    var eligible:Buffer<Prop>=Buffer.empty();
    for row in lib.props {
        let w=read(o.weights,row.key,read(lib.weights,row.key,0f64));
        if w>0f64 && available(row,style) {
            total=total+w;
            eligible=eligible.push(Prop{..row,weight:w});
        }
    }
    return Pool{props:eligible.freeze(),total:total,salt:(if js.truthy(o.seed) {o.seed} else {1f64})*7919f64};
}
fn chooseProp(options:Pool,p:r.Point)->Prop {
    var x:f64=random(at3(p,options.salt),0)*options.total;
    var choice:Prop=options.props.at_or(length(options.props)-1,prop("",[]));
    var found:Bool=false;
    for row in options.props {
        if !found && x<row.weight {choice=row;found=true;}
        x=x-row.weight;
    }
    return choice;
}
pub fn frames(lib:Library,places:List<Site>,style:Look,o:Selection)->List<Frame> {
    let options=pool(lib,style,o);
    if options.total==0f64 {return [];}
    return places.map(fn(q)=>frame(chooseProp(options,q.p),q,style));
}
pub fn assign<T>(lib:Library,places:List<Site>,style:Look,o:Selection,make:fn(Frame)->T)->List<T> {
    return frames(lib,places,style,o).map(fn(q)=>make(q));
}
