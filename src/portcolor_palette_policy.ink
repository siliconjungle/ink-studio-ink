module Studio.PalettePolicy;
import "portcolor_palette_colors.ink" as c;
import "portcolor_palette_roles.ink" as roles;
import "portcolor_core.ink" as core;
import "surface_look.ink" as look;
import "render_driven_mask.ink" as masks;
import "pixel_values.ink" as v;
import "pixel_labels.ink" as label;
import "std:json" as j;
import "js_math.ink" as math;

// Palette indices always refer to the supplied scene. A hex literal or
// normalized color can add a new candidate independently of scene roles.
enum Selector {Index(u32),Name(String),RGB(List<f64>),}
pub fn index(i:u32)->Selector {return Selector.Index(i);}
pub fn name(s:String)->Selector {return Selector.Name(s);}
pub fn color(rgb:List<f64>)->Selector {return Selector.RGB(rgb);}
pub fn word(w:u32)->Selector {return color(c.rgb(w));}
pub fn scene(words:List<u32>,ramps:List<roles.Role>)->look.Palette {
    let entries=ramps.map(fn(row)=>j.Member{key:row.name,value:j.array(row.indices.map(fn(i)=>look.slotNumber(i)))});
    return look.Palette{colors:words,roles:entries};
}
record Reservation {color:Selector,matchable:Bool,dither:Bool,}
pub fn reserve(s:Selector)->Reservation {return Reservation{color:s,matchable:false,dither:false};}
record Rule {colors:List<Selector>,lightness:Option<List<f64>>,}
pub fn rule(a:Selector,b:Selector)->Rule {return Rule{colors:[a,b],lightness:None};}
record Region {mask:j.Json,scale:Option<f64>,strength:Option<f64>,}
record Dither {
    pairs:Option<List<Rule>>,pattern:String,strength:f64,seed:f64,space:Option<String>,spacing:Option<f64>,
    origin:Option<List<f64>>,scale:f64,fade:Option<List<f64>>,regions:List<Region>,
}
pub fn options(pairs:List<Rule>)->Dither {
    return Dither{pairs:Some(pairs),pattern:"bayer",strength:0f64,seed:0f64,space:None,spacing:None,
        origin:None,scale:1f64,fade:None,regions:[]};
}
record Policy {
    palette:Option<List<Selector>>,reserved:List<Reservation>,source:String,matchMode:String,dither:Dither,
}
pub fn policy(pairs:List<Rule>)->Policy {
    return Policy{palette:None,reserved:[],source:"lit",matchMode:"rgb",dither:options(pairs)};
}
pub fn palette(words:List<u32>,pairs:List<Rule>)->Policy {
    return Policy{..policy(pairs),palette:Some(words.map(fn(w)=>word(w)))};
}
fn scale(x:f64)->Bool {return x>=0.015625f64 && x<=64f64;}
fn regionMask(region:Region)->Option<j.Json> {
    if (region.scale==None && region.strength==None) || !region.scale.fold(fn(x)=>scale(x),fn(e)=>true) ||
        !region.strength.fold(fn(x)=>core.unit(x),fn(e)=>true) {return None;}
    // Every region requires a mask object. Null space selects the
    // default for the supplied mask type.
    let fields=v.fields(region.mask);
    if !v.has(fields,"type") {return None;}
    if v.text(v.get(fields,"type"))=="field" &&
        (v.text(v.get(fields,"field"))=="" || v.text(v.get(fields,"channel"))=="") {return None;}
    let mask=if j.lookup(fields,"space")==Some(j.null()) {
        j.object(fields.filter(fn(field)=>field.key!="space"))
    } else {region.mask};
    return Some(mask);
}
fn validRegion(mask:Option<j.Json>)->Bool {
    if mask==None {return false;}
    return masks.requestFor(mask,None).fold(fn(ok)=>true,fn(e)=>false);
}
fn tuning(d:Dither)->Bool {
    if !roles.has(["bayer","checker","none","blue-noise"],d.pattern) || !core.unit(d.strength) ||
        !(math.abs(d.seed)<=9007199254740991f64 && floor(d.seed)==d.seed) || !scale(d.scale) {return false;}
    if d.space==None && (d.spacing!=None || d.origin!=None) {return false;}
    let space=d.space.fold(fn(x)=>x,fn(e)=>"screen");
    let spacing=d.spacing.fold(fn(x)=>x,fn(e)=>0.08f64);
    let origin=d.origin.fold(fn(x)=>x,fn(e)=>[0f64,0f64,0f64]);
    if !roles.has(["screen","world","object","view"],space) || !is_finite(spacing) || spacing<=0f64 ||
        length(origin)!=3 || !foldl(origin,true,fn(x)=>fn(ok)=>ok && is_finite(x)) {return false;}
    let fade=d.fade.fold(fn(x)=>x,fn(e)=>[0f64,1f64]);
    let lo=fade.at_or(0,0f64);
    let hi=fade.at_or(1,0f64);
    return length(fade)==2 && lo>=0f64 && hi>lo && is_finite(hi);
}
fn unique(words:List<u32>)->List<u32> {
    var seen:Map<u32,Bool>=Map.empty();
    var out:Buffer<u32>=Buffer.empty();
    for w in words {
        if !seen.get_or(w,false) {seen=seen.set(w,true);out=out.push(w);}
    }
    return out.freeze();
}
fn named(s:String,ctx:look.Palette)->List<u32> {
    return c.parse(s).fold(fn(rgb)=>[c.packed(rgb)],fn(e)=>look.roleSlots(ctx.roles,s).map(
        fn(raw)=>ctx.colors.at_or(v.word(raw,4294967295),16777216)));
}
fn resolve(s:Selector,ctx:look.Palette)->List<u32> {
    let words:List<u32>=match s {
        Selector.Index(i)=>[ctx.colors.at_or(i,16777216)],
        Selector.Name(text)=>named(text,ctx),
        Selector.RGB(rgb)=>if c.valid(rgb) {[c.packed(rgb)]} else {[]},
    };
    return if foldl(words,true,fn(w)=>fn(ok)=>ok && w<=16777215) {unique(words)} else {[]};
}
fn specified(s:Selector)->Bool {
    return match s {
        Selector.Index(i)=>true,
        Selector.Name(text)=>label.present(text),
        Selector.RGB(rgb)=>c.valid(rgb),
    };
}
record Entry {word:u32,reserved:Bool,matchable:Bool,dither:Bool,}
fn find(entries:List<Entry>,word:u32)->u32 {
    let count=length(entries);
    return repeat_until(count,count,fn(i)=>i<count,fn(i)=>fn(found)=>if entries.at_or(i,
        Entry{word:16777216,reserved:false,matchable:false,dither:false}).word==word {i} else {count});
}
fn entries(p:Policy,ctx:look.Palette)->Result<List<Entry>,String> {
    let sources=p.palette.fold(fn(items)=>items,fn(e)=>c.series(length(ctx.colors)).map(fn(i)=>index(i)));
    if length(sources)>48 || length(p.reserved)>48 {return Err("Output and reserved lists accept up to 48 swatches");}
    var valid:Bool=true;
    var conflict:Bool=false;
    var reserved:List<Entry>=[];
    for row in p.reserved {
        let words=resolve(row.color,ctx);
        valid=valid && specified(row.color) && length(words)>0 && length(words)<=48;
        if valid {
            for w in words {
                let item=Entry{word:w,reserved:true,matchable:row.matchable,dither:row.dither};
                let i=find(reserved,w);
                if i==length(reserved) {reserved=reserved.concat([item]);}
                else {conflict=conflict || reserved.at_or(i,item)!=item;}
            }
        }
    }
    if conflict {return Err("Conflicting reserved swatch access");}
    var candidates:List<u32>=[];
    for s in sources {
        let words=resolve(s,ctx);
        valid=valid && length(words)>0 && length(words)<=48;
        if valid {candidates=candidates.concat(words);}
    }
    if !valid {return Err("Invalid palette swatch, scene index or role");}
    let plain=unique(candidates).filter(fn(w)=>find(reserved,w)==length(reserved));
    let all=plain.map(fn(w)=>Entry{word:w,reserved:false,matchable:true,dither:true}).concat(reserved);
    if length(all)>48 || length(all.filter(fn(item)=>item.matchable))==0 {
        return Err("Use 1 to 48 swatches with at least one enabled for matching");
    }
    return Ok(all);
}
fn endpoint(sel:Selector,ctx:look.Palette,colors:List<Entry>)->u32 {
    if !specified(sel) {return 48;}
    let words=resolve(sel,ctx);
    if length(words)!=1 {return 48;}
    let i=find(colors,words.at_or(0,16777216));
    let empty=Entry{word:0,reserved:false,matchable:false,dither:false};
    return if colors.at_or(i,empty).dither {i} else {48};
}
fn key(row:Rule,ctx:look.Palette,colors:List<Entry>)->u32 {
    let gate=row.lightness.fold(fn(values)=>values,fn(e)=>[0f64,1f64]);
    let lo=gate.at_or(0,0f64);
    let hi=gate.at_or(1,0f64);
    if length(row.colors)!=2 || length(gate)!=2 || !core.unit(lo) || !core.unit(hi) || lo>hi {return 2304;}
    let a=endpoint(row.colors.at_or(0,index(0)),ctx,colors);
    let b=endpoint(row.colors.at_or(1,index(0)),ctx,colors);
    if a>=48 || b>=48 || a==b {return 2304;}
    return if a<b {48*a+b} else {48*b+a};
}
record Pair {a:u32,b:u32,ranges:List<Option<List<f64>>>,matchesLightness:Bool,}
fn pair(id:u32,keys:List<u32>,rules:List<Rule>,light:f64)->Pair {
    let ids=c.series(length(keys)).filter(fn(i)=>keys.at_or(i,2304)==id);
    let ranges=ids.map(fn(i)=>rules.at_or(i,rule(index(0),index(0))).lightness);
    let open=foldl(ranges,false,fn(gate)=>fn(ok)=>ok || gate.fold(fn(g)=>light>=g.at_or(0,0f64) &&
        light<=g.at_or(1,0f64),fn(e)=>true));
    return Pair{a:quot_or(id,48,0),b:rem_or(id,48,0),ranges:ranges,matchesLightness:open};
}
record Plan {colors:List<Entry>,pairs:List<Pair>,}
pub fn prepare(p:Policy,ctx:look.Palette,light:f64)->Result<Plan,String> {
    if p.dither.pairs==None {return Err("Dither fitting needs an explicit dither.pairs list");}
    let regions=p.dither.regions;
    if length(regions)>32 || !foldl(regions,true,fn(region)=>fn(ok)=>ok && validRegion(regionMask(region))) {
        return Err("Invalid palette or dither settings");
    }
    if !roles.has(["lit","graded"],p.source) ||
        !roles.has(["rgb","perceptual","brightness","chroma","hue"],p.matchMode) || !tuning(p.dither) {
        return Err("Invalid palette or dither settings");
    }
    let rules=p.dither.pairs.fold(fn(rows)=>rows,fn(e)=>[]);
    if length(rules)>256 {return Err("Dither accepts at most 256 authorized pairs");}
    let colors=entries(p,ctx)?;
    let keys=rules.map(fn(row)=>key(row,ctx,colors));
    let ids=unique(keys).sort();
    if length(ids)>0 && ids.at_or(length(ids)-1,0)==2304 {
        return Err("Dither pairs require two distinct enabled colors and ordered lightness bounds");
    }
    // Sort by palette slot, retaining the authored range order within a pair.
    return Ok(Plan{colors:colors,pairs:ids.map(fn(id)=>pair(id,keys,rules,light))});
}
