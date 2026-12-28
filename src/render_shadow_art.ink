module Studio.RenderShadowArt;

import "lighting_targets.ink" as selectors;
import "portlens_quality.ink" as quality;
import "js_number.ink" as number;
import "std:json" as json;
import "pixel_values.ink" as rawValues;

// KIT.shadowArt, shadow-art.js and target-selectors.js. String and numeric
// labels are distinct even when their printed representations coincide.
enum Label {Text(String),Id(f64),}
record Clause {key:String,label:Label,}
record Rule {fields:List<Clause>,}
record Mask {include:Option<List<Rule>>,exclude:Option<List<Rule>>,}
record Detail {belowPixels:f64,referenceSize:f64,strength:f64,ramp:Option<List<f64>>,}
record Settings {ramp:Option<List<f64>>,cast:Option<Mask>,receive:Option<Mask>,small:Option<Detail>,}

pub fn text(key:String,name:String)->Clause {return Clause{key:key,label:Label.Text(name)};}
pub fn id(key:String,value:f64)->Clause {return Clause{key:key,label:Label.Id(value)};}
fn clause(row:json.Member)->Clause {
    let name=rawValues.text(row.value);
    if name!="" {return text(row.key,name);}
    return id(row.key,rawValues.number(row.value));
}
pub fn selector(raw:json.Json)->Rule {
    return Rule{fields:rawValues.fields(raw).map(fn(row)=>clause(row))};
}
pub fn mask()->Mask {return Mask{include:None,exclude:None};}
pub fn detail(pixels:f64)->Detail {
    return Detail{belowPixels:pixels,referenceSize:1f64,strength:1f64,ramp:None};
}
pub fn defaults()->Settings {return Settings{ramp:None,cast:None,receive:None,small:None};}

fn byte(s:String,i:u32)->u32 {return string_byte_at(s,i).fold(fn(b)=>b,fn(unit)=>0);}
fn blank(s:String,i:u32,first:u32)->Bool {
    if first<128 {return first==32 || (first>=9 && first<=13);}
    let b=byte(s,i+1);
    if first==194 {return b==160;}
    let c=byte(s,i+2);
    if first==225 {return b==154 && c==128;}
    if first==226 {return (b==128 && (c<=138 || c==168 || c==169 || c==175)) || (b==129 && c==159);}
    return (first==227 && b==128 && c==128) || (first==239 && b==187 && c==191);
}
// Measure untrimmed UTF-16 units. Whitespace alone fails but spaces
// around a real name survive, and still participate in exact matching.
fn named(s:String)->Bool {
    let n=string_byte_len(s);
    if n==0 || n>768 {return false;}
    var units:u32=0;
    var content:Bool=false;
    var i:u32=0;
    while i<n limit 768 {
        let b=byte(s,i);
        if b<128 || b>=192 {
            units=units+choose(b>=240,2,1);
            content=content || !blank(s,i,b);
        }
        i=i+1;
    }
    return selectors.validName(f64_from_u32(units),choose(content,1f64,0f64),256f64);
}
fn safe(value:f64)->Bool {
    return value>= -9007199254740991f64 && value<=9007199254740991f64 && floor(value)==value;
}
fn validClause(c:Clause,media:Bool)->Bool {
    if !media && (c.key=="medium" || c.key=="mediumKind") {return false;}
    return match c.label {
        Label.Text(s)=>selectors.allowed(c.key,named(s),false),
        Label.Id(i)=>selectors.allowed(c.key,false,safe(i)),
    };
}
// target-selectors.js accepts media for color stages. Solid shadow
// filters use the same label checks with those two fields excluded.
fn targetRule(rule:Rule,media:Bool)->Bool {
    let limit:u32=if media {11} else {9};
    if length(rule.fields)==0 || length(rule.fields)>limit {return false;}
    var seen:List<String>=[];
    var valid:Bool=true;
    for c in rule.fields {
        valid=valid && validClause(c,media) && !selectors.includes(seen,c.key);
        seen=seen.concat([c.key]);
    }
    return valid;
}
fn validRule(rule:Rule)->Bool {return targetRule(rule,false);}
fn rulesValid(rules:Option<List<Rule>>)->Bool {
    return rules.fold(fn(items)=>foldl(items,true,fn(rule)=>fn(ok)=>ok && validRule(rule)),fn(unit)=>true);
}
fn maskValid(m:Option<Mask>)->Bool {
    return m.fold(fn(v)=>rulesValid(v.include) && rulesValid(v.exclude),fn(unit)=>true);
}
fn rampValid(v:Option<List<f64>>)->Bool {
    return v.fold(fn(a)=>length(a)>=2 && length(a)<=16 && quality.ramp(a),fn(unit)=>true);
}
fn positive(x:f64)->Bool {return x>0f64 && is_finite(x);}
fn validDetail(c:Detail)->Bool {
    if !positive(c.belowPixels) || !positive(c.referenceSize) {return false;}
    return positive(c.referenceSize/c.belowPixels) && c.strength>=0f64 && c.strength<=1f64 && rampValid(c.ramp);
}
// None is the unconfigured or disabled case. A present but empty include
// list is intentionally different from an absent include filter.
pub fn prepare(raw:Option<Settings>)->Result<Option<Settings>,String> {
    let s=raw.fold(fn(v)=>v,fn(unit)=>defaults());
    if !rampValid(s.ramp) {return Err("Expected 2 to 16 increasing shadow gains in 0..1 ending at 1");}
    if !maskValid(s.cast) || !maskValid(s.receive) {return Err("Expected solid shadow selectors");}
    if !s.small.fold(fn(v)=>validDetail(v),fn(unit)=>true) {return Err("Invalid small shadow controls");}
    if s==defaults() {return Ok(None);}
    return Ok(Some(s));
}
pub fn small(art:Option<Settings>,footprint:f64)->Bool {
    return art.fold(fn(s)=>s.small.fold(fn(d)=>quality.small(footprint,d.referenceSize,d.belowPixels),
        fn(unit)=>false),fn(unit)=>false);
}
fn gain(s:Settings,visibility:f64,coarse:Bool)->f64 {
    let steps:List<f64>=s.ramp.fold(fn(v)=>v,fn(unit)=>[]);
    if !coarse {return quality.transfer(steps,visibility,false,1f64);}
    return s.small.fold(fn(d)=>quality.transfer(d.ramp.fold(fn(v)=>v,fn(unit)=>steps),visibility,true,d.strength),
        fn(unit)=>quality.transfer(steps,visibility,false,1f64));
}
pub fn transfer(art:Option<Settings>,visibility:f64,coarse:Bool)->f64 {
    return art.fold(fn(s)=>gain(s,visibility,coarse),fn(unit)=>visibility);
}

// Solid target fields from the renderer. Named surfaces supply the
// default surface when a target has no explicit override.
record Target {
    object:Label,entity:Label,material:Label,part:String,surface:String,
    tags:List<String>,prefabs:List<String>,mark:String,markLayer:String,castsShadow:Bool,
}
pub fn target()->Target {
    return Target{object:Label.Text(""),entity:Label.Text(""),material:Label.Text(""),part:"",
        surface:"",tags:[],prefabs:[],mark:"",markLayer:"",castsShadow:true};
}
fn stringMatch(t:Target,key:String,s:String)->Bool {
    if key=="tag" {return selectors.includes(t.tags,s);}
    if key=="prefab" {return selectors.includes(t.prefabs,s);}
    if key=="part" {return selectors.sameName(t.part,s);}
    if key=="surface" {return selectors.sameName(t.surface,s);}
    if key=="mark" {return selectors.sameName(t.mark,s);}
    return key=="markLayer" && selectors.sameName(t.markLayer,s);
}
fn hit(t:Target,c:Clause)->Bool {
    if c.key=="object" {return c.label==t.object;}
    if c.key=="entity" {return c.label==t.entity;}
    if c.key=="material" {return c.label==t.material;}
    return match c.label {
        Label.Text(s)=>stringMatch(t,c.key,s),
        Label.Id(i)=>false,
    };
}
fn matches(rule:Rule,t:Target)->Bool {
    return foldl(rule.fields,true,fn(c)=>fn(ok)=>ok && hit(t,c));
}
fn anyRule(rules:Option<List<Rule>>,t:Target)->Bool {
    return rules.fold(fn(items)=>foldl(items,false,fn(rule)=>fn(ok)=>ok || matches(rule,t)),fn(unit)=>false);
}
pub fn allows(m:Option<Mask>,t:Target)->Bool {
    return m.fold(fn(v)=>quality.allows(v.include!=None,anyRule(v.include,t),anyRule(v.exclude,t)),fn(unit)=>true);
}

record Metadata {
    objects:List<Label>,materials:List<Label>,surfaces:List<String>,targets:List<Target>,
    objectIds:List<u32>,materialIds:List<u32>,targetIds:List<u32>,
}
pub fn unnamed()->Metadata {
    return Metadata{objects:[],materials:[],surfaces:[],targets:[],objectIds:[],materialIds:[],targetIds:[]};
}
record Group {object:u32,material:u32,target:u32,surface:u32,}
fn assignment(meta:Metadata,slot:u32,i:u32)->Group {
    return Group{object:meta.objectIds.at_or(i,0),material:meta.materialIds.at_or(i,0),
        target:meta.targetIds.at_or(i,0),surface:slot};
}
fn group(meta:Metadata,surfaces:List<f32>,i:u32)->Group {
    let slot=u32_from_f64(f64_from_f32(surfaces.at_or(8*i,0.0))).fold(fn(v)=>v,fn(unit)=>0);
    return assignment(meta,slot,i);
}
fn resolve(meta:Metadata,g:Group)->Target {
    let none=Label.Text("");
    let extra=meta.targets.at_or(g.target,target());
    let obj=meta.objects.at_or(g.object,none);
    let mat=meta.materials.at_or(g.material,none);
    let surf=if g.surface==0 {""} else {meta.surfaces.at_or(g.surface-1,"")};
    return Target{..extra,object:if extra.object==none {obj} else {extra.object},
        material:if extra.material==none {mat} else {extra.material},
        entity:if extra.entity==none {obj} else {extra.entity},
        surface:if extra.surface=="" {surf} else {extra.surface}};
}

// Cache one decision per combination of metadata slots. Glass does not
// distinguish groups here because solid filters cannot name a medium.
record Entry {group:Group,selected:Bool,}
record Index {cache:Map<u64,Entry>,values:Buffer<Bool>,}
fn pair(a:u32,b:u32)->u64 {return wrapping_shl(word_widen_u32_to_u64(a),32)|word_widen_u32_to_u64(b);}
fn visit(s:Index,g:Group,meta:Metadata,m:Option<Mask>,cast:Bool)->Index {
    let hash=(pair(g.object,g.material)*1099511628211)^pair(g.target,g.surface);
    if s.cache.contains(hash) {
        let entry=s.cache.get_or(hash,Entry{group:g,selected:false});
        if entry.group==g {return Index{cache:s.cache,values:s.values.push(entry.selected)};}
    }
    let t=resolve(meta,g);
    let selected=(!cast || t.castsShadow) && allows(m,t);
    return Index{cache:s.cache.set(hash,Entry{group:g,selected:selected}),values:s.values.push(selected)};
}
// An absent binding bypasses both indexing and per-row flags. A caster
// veto in the metadata applies even if the art controls are disabled.
pub fn bind(art:Option<Settings>,meta:Metadata,surfaces:List<f32>,count:u32,cast:Bool)->Option<List<Bool>> {
    let m:Option<Mask>=art.fold(fn(s)=>if cast {s.cast} else {s.receive},fn(unit)=>None);
    if m==None && (!cast || !foldl(meta.targets,false,fn(t)=>fn(v)=>v || !t.castsShadow)) {return None;}
    let initial=Index{cache:Map.empty(),values:Buffer.empty()};
    let end=repeat_until(count,initial,fn(s)=>false,fn(i)=>fn(s)=>visit(s,group(meta,surfaces,i),meta,m,cast));
    return Some(end.values.freeze());
}

// The live planes use the same independent strides as ShadowArt.frame.
// Allocate each copy lazily, and retain the original inactive planes.
record Frame {
    count:u32,data:List<f32>,pix:List<f32>,fine:List<f32>,surfaceData:List<f32>,shadowLod:List<f32>,
}
record Writes {data:Buffer<f32>,pix:Buffer<f32>,fine:Buffer<f32>,surface:Buffer<f32>,}
fn edit(original:List<f32>,b:Buffer<f32>,index:u32,value:f32)->Buffer<f32> {
    if index>=length(original) {return b;}
    if b.len()==0 {return buffer(original).set(index,value);}
    return b.set(index,value);
}
fn writePixels(w:Frame,b:Buffer<f32>,at:u32,q:u32)->Buffer<f32> {
    if !number.truthy(f64_from_f32(w.pix.at_or(at,0.0))) {return b;}
    let lit=edit(w.pix,b,at,w.shadowLod.at_or(q+3,0.0));
    return edit(w.pix,lit,at+1,w.shadowLod.at_or(q+4,0.0));
}
fn writeFine(rows:List<f32>,b:Buffer<f32>,at:u32)->Buffer<f32> {
    if !number.truthy(f64_from_f32(rows.at_or(at,0.0))) {return b;}
    return edit(rows,b,at,0.0);
}
fn writeSurface(w:Frame,b:Buffer<f32>,at:u32,q:u32)->Buffer<f32> {
    if !number.truthy(f64_from_f32(w.surfaceData.at_or(at,0.0))) {return b;}
    return edit(w.surfaceData,b,at+4,w.shadowLod.at_or(q+5,0.0));
}
fn patch(w:Frame,footprint:f64,i:u32,changes:Writes)->Writes {
    let q=6*i;
    let at=16*i+7;
    if !quality.substitute(footprint,f64_from_f32(w.shadowLod.at_or(q,0.0)),
        f64_from_f32(w.data.at_or(at,0.0)),f64_from_f32(w.shadowLod.at_or(q+1,0.0))) {return changes;}
    return Writes{data:edit(w.data,changes.data,at,w.shadowLod.at_or(q+2,0.0)),
        pix:writePixels(w,changes.pix,8*i,q),fine:writeFine(w.fine,changes.fine,12*i+11),
        surface:writeSurface(w,changes.surface,8*i,q)};
}
fn finish(source:List<f32>,out:Buffer<f32>)->List<f32> {
    if out.len()==0 {return source;}
    return out.freeze();
}
fn minimum(a:u32,b:u32)->u32 {return if a<b {a} else {b};}
pub fn frame(w:Frame,footprint:f64)->Frame {
    if !(footprint>0f64) || length(w.shadowLod)==0 {return w;}
    let count=minimum(w.count,minimum(quot_or(length(w.data),16,0),quot_or(length(w.shadowLod),6,0)));
    let blankRows=Writes{data:Buffer.empty(),pix:Buffer.empty(),fine:Buffer.empty(),surface:Buffer.empty()};
    let result=repeat_until(count,blankRows,fn(b)=>false,fn(i)=>fn(b)=>patch(w,footprint,i,b));
    if result.data.len()==0 {return w;}
    return Frame{..w,data:result.data.freeze(),pix:finish(w.pix,result.pix),
        fine:finish(w.fine,result.fine),surfaceData:finish(w.surfaceData,result.surface)};
}
