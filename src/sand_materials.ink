module Studio.SandMaterials;
import "geometry_math.ink" as math;
import "js_number.ink" as js;

// KIT.sandbox, kq-sandbox.js at ee23e527. The source table uses RGB
// hex codes and names. Only the runtime rows carry grid-local indices.
// States in order: air, wall, solid, powder, liquid, gas, fire.
record Change {enabled:Bool,at:f64,to:String,}
record Material {
    name:String,state:u32,density:f64,flow:f64,slow:f64,slide:f64,cond:f64,cap:f64,temp:Option<f64>,hold:Bool,
    melt:Change,freeze:Change,boil:Change,condense:Change,chance:f64,ignite:Change,blast:Bool,radius:f64,power:f64,
    life0:f64,life1:f64,leaves:String,smoke:f64,flames:f64,breaks:String,hard:f64,brittle:Bool,
    acid:f64,eats:f64,fumes:f64,glow0:f64,glow1:f64,alpha:f64,cols:List<u32>,
}
pub fn change(at:f64,to:String)->Change {return Change{enabled:true,at:at,to:to};}
pub fn base(name:String,state:u32,density:f64,cond:f64,cap:f64,cols:List<u32>)->Material {
    let no=Change{enabled:false,at:0f64,to:""};
    return Material{name:name,state:state,density:density,flow:0f64,slow:1f64,slide:0.4f64,cond:cond,cap:cap,temp:None,hold:false,
        melt:no,freeze:no,boil:no,condense:no,chance:0f64,ignite:no,blast:false,radius:0f64,power:0f64,
        life0:0f64,life1:0f64,leaves:"",smoke:0f64,flames:0f64,breaks:"",hard:1f64,brittle:false,
        acid:0f64,eats:0f64,fumes:0f64,glow0:0f64,glow1:0f64,alpha:1f64,cols:cols};
}
pub fn materials()->List<Material> {
    return [
        base("air",0,0f64,0.05f64,0.4f64,[]),
        base("wall",1,99f64,0.2f64,1.4f64,[]),
        Material{..base("stone",2,3f64,0.22f64,1f64,[0x2b2a33,0x45444f,0x63616b,0x85828a]),
            melt:change(1250f64,"lava"),breaks:"gravel",hard:1.3f64,acid:0.05f64},
        Material{..base("basalt",2,3f64,0.22f64,1f64,[0x15111a,0x241c28,0x382c3a,0x4c3e4c]),
            melt:change(1250f64,"lava"),breaks:"gravel",hard:1.1f64,acid:0.04f64},
        Material{..base("brick",2,2.2f64,0.16f64,1f64,[0x3a2420,0x5a3428,0x7a4a36,0x9a6448]),
            melt:change(1700f64,"lava"),breaks:"gravel",hard:1.5f64,acid:0.03f64},
        Material{..base("shards",3,2.5f64,0.3f64,0.8f64,[0x4a7a80,0x7ab0b4,0xb8e0e0]),
            slide:0.25f64,melt:change(1400f64,"lava"),alpha:0.8f64},
        Material{..base("dust",5,-0.08f64,0.06f64,0.4f64,[0x34343a,0x4e4e56,0x6c6c72]),
            life0:50f64,life1:140f64,alpha:0.4f64},
        Material{..base("gravel",3,2.4f64,0.18f64,1f64,[0x34323a,0x524e56,0x726c72]),
            slide:0.3f64,melt:change(1250f64,"lava"),acid:0.07f64},
        Material{..base("sand",3,2f64,0.18f64,0.9f64,[0x7a5a32,0xa8844a,0xcca660,0xe6c888]),
            slide:0.55f64,melt:change(1450f64,"glass"),acid:0.08f64},
        Material{..base("dirt",3,1.8f64,0.15f64,1f64,[0x2e2016,0x4a3422,0x664a30]),
            slide:0.2f64,acid:0.1f64},
        Material{..base("glass",2,2.5f64,0.3f64,0.8f64,[0x4a7a80,0x7ab0b4,0xb8e0e0]),
            melt:change(1400f64,"lava"),breaks:"shards",brittle:true,hard:0.3f64,alpha:0.7f64},
        Material{..base("water",4,1f64,0.45f64,1.3f64,[0x123a68,0x1d5590,0x2e74b4,0x6aa8dc,0xc8e6f6]),
            flow:5f64,boil:change(100f64,"steam"),freeze:change(-1f64,"ice")},
        Material{..base("ice",2,0.92f64,0.5f64,1.1f64,[0x4c7aa0,0x7aaed0,0xb2d8ee,0xe8f6ff]),
            temp:Some(-12f64),melt:change(1f64,"water"),breaks:"snow",brittle:true,hard:0.4f64,acid:0.1f64},
        Material{..base("snow",3,0.4f64,0.2f64,1f64,[0x9aaabf,0xc8d6e4,0xf0f6fc]),
            slide:0.12f64,temp:Some(-6f64),melt:change(1f64,"water"),acid:0.15f64},
        Material{..base("steam",5,-0.6f64,0.12f64,0.5f64,[0x8a96a0,0xb6c2ca,0xdce6ec]),
            temp:Some(108f64),condense:change(70f64,"water"),chance:0.02f64,life0:500f64,life1:900f64,alpha:0.4f64},
        Material{..base("lava",4,2.6f64,0.24f64,2.2f64,[0x2a0806,0x6e1608,0xb83410,0xee7020,0xffc850]),
            flow:2f64,slow:0.3f64,temp:Some(1150f64),freeze:change(720f64,"basalt"),glow0:700f64,glow1:1200f64},
        Material{..base("oil",4,0.8f64,0.12f64,0.9f64,[0x0e0b08,0x22190c,0x3a2c16]),
            flow:4f64,ignite:change(230f64,"blaze"),acid:0.02f64},
        Material{..base("blaze",4,0.78f64,0.008f64,0.6f64,[0x3a1608,0x8a2a10,0xe0601a,0xffb040]),
            flow:3f64,temp:Some(780f64),hold:true,life0:70f64,life1:150f64,leaves:"smoke",flames:0.3f64,glow0:400f64,glow1:800f64},
        Material{..base("fire",6,-0.3f64,0.3f64,0.4f64,[0xa82410,0xe8601a,0xffa830,0xfff0a0]),
            temp:Some(950f64),life0:10f64,life1:26f64,leaves:"smoke",smoke:0.3f64,glow0:500f64,glow1:1000f64},
        Material{..base("smoke",5,-0.4f64,0.06f64,0.4f64,[0x26242a,0x3e3c44,0x5c5a60]),
            life0:160f64,life1:420f64,alpha:0.45f64},
        Material{..base("wood",2,0.7f64,0.07f64,1.2f64,[0x2e1c10,0x4e321c,0x70482a,0x8e6238]),
            ignite:change(280f64,"ember"),breaks:"ash",hard:0.7f64,acid:0.12f64},
        Material{..base("ember",2,0.7f64,0.2f64,0.8f64,[0x3a0e06,0x8a2410,0xd85018,0xffa040]),
            temp:Some(720f64),hold:true,life0:80f64,life1:200f64,leaves:"ash",flames:0.22f64,glow0:400f64,glow1:800f64},
        Material{..base("ash",3,0.5f64,0.1f64,0.6f64,[0x3a3838,0x5a5856,0x7e7c78]),
            slide:0.35f64,acid:0.2f64},
        Material{..base("acid",4,1.1f64,0.4f64,1.1f64,[0x285a12,0x4a9a1c,0x8ad034,0xcaf26a]),
            flow:4f64,eats:0.3f64,fumes:0.3f64,boil:change(130f64,"fumes")},
        Material{..base("fumes",5,0.35f64,0.06f64,0.4f64,[0x2e4a1c,0x4a6e2a,0x6e9440]),
            life0:200f64,life1:450f64,alpha:0.42f64},
        Material{..base("poison",5,0.45f64,0.06f64,0.4f64,[0x2e1e3a,0x4a2e5c,0x6e4a82]),
            life0:400f64,life1:900f64,alpha:0.45f64},
        Material{..base("powder",3,1.4f64,0.15f64,0.8f64,[0x18181c,0x2a2a30,0x3e3e48]),
            slide:0.4f64,ignite:change(170f64,""),blast:true,radius:3.2f64,power:7f64,acid:0.1f64},
        Material{..base("metal",2,7f64,0.9f64,0.5f64,[0x30303a,0x50505c,0x80808e,0xb8b8c6]),
            melt:change(1400f64,"molten"),acid:0.02f64},
        Material{..base("molten",4,6.5f64,0.7f64,0.7f64,[0x6e1a0c,0xc85a1c,0xffa848,0xfff0c0]),
            flow:2f64,slow:0.45f64,temp:Some(1550f64),freeze:change(1300f64,"metal"),glow0:1200f64,glow1:1600f64}
    ];
}
record Rule {a:String,b:String,first:String,second:String,chance:f64,}
// Additions to the authored material and reaction tables belong to one
// grid in Ink. This keeps two attached worlds independent. Runtime
// overrides from spec.mats are applied only after name discovery.
record Catalog {materials:List<Material>,reactions:List<Rule>,}
pub fn standard()->Catalog {return Catalog{materials:[],reactions:[]};}
pub fn entries(c:Catalog)->List<Material> {return materials().concat(c.materials);}
pub fn rule(a:String,b:String,first:String,second:String,chance:f64)->Rule {
    return Rule{a:a,b:b,first:first,second:second,chance:chance};
}
pub fn reactions()->List<Rule> {
    return [
        rule("water","lava","steam","basalt",0.45f64),
        rule("water","molten","steam","metal",0.45f64),
        rule("water","fire","","steam",0.7f64),
        rule("water","ember","steam","ash",0.35f64),
        rule("snow","lava","water","basalt",0.3f64),
        rule("ice","lava","water","basalt",0.12f64),
        rule("acid","water","water","",0.01f64),
        rule("oil","lava","blaze","",0.3f64),
        rule("blaze","oil","","blaze",0.5f64),
        rule("blaze","wood","","ember",0.04f64),
        rule("blaze","ice","","water",0.03f64),
        rule("blaze","snow","","water",0.1f64)
    ];
}

pub fn hexRGB(h:u32)->u32 {
    return (wrapping_shr(h,16)&255) | (h&65280) | wrapping_shl(h&255,16);
}
// A supplied colors list is already packed unless a palette is present.
pub fn colors(m:Material,indices:Option<List<u32>>,palette:Option<List<u32>>)->List<u32> {
    return indices.fold(fn(items)=>palette.fold(fn(p)=>items.map(fn(i)=>hexRGB(p.at_or(i,0))),fn(unit)=>items),
        fn(unit)=>m.cols.map(fn(h)=>hexRGB(h)));
}
pub fn ambient(value:Option<f64>)->f64 {return value.fold(fn(v)=>v,fn(unit)=>20f64);}
pub fn seed(value:f64)->u32 {
    let word=js.uint32(value);
    return choose(word==0,1,word);
}
// grid.spec normalizes a falsy seed to 1 before sandbox mixes it.
// A directly supplied spec with seed 0 still mixes to 13.
pub fn gridSeed(value:f64)->u32 {return specSeed(choose(js.truthy(value),value,1f64));}
pub fn specSeed(value:f64)->u32 {return seed(value*7919f64+13f64);}
// Advance once per draw. unit, tone and life read the advanced state.
pub fn next(state:u32)->u32 {return math.rnd(state).state;}
pub fn unit(state:u32)->f64 {return f64_from_u32(state)/4294967296f64;}
pub fn tone(state:u32)->u32 {return wrapping_shr(state,24);}

fn signedId(v:u32)->i32 {return i32_from_f64(f64_from_u32(v)).fold(fn(i)=>i,fn(unit)=> -1);}
fn slotOf(v:i32)->u32 {return u32_from_f64(f64_from_i32(v)).fold(fn(i)=>i,fn(unit)=>0);}
pub fn idOf(names:List<String>,name:String)->i32 {
    var id:i32=if name=="" || name=="air" {0} else {-1};
    var i:u32=0;
    for key in names {
        if key==name {id=signedId(i);}
        i=i+1;
    }
    return id;
}
pub fn find(entries:List<Material>,name:String)->Option<Material> {
    var hit:Option<Material>=None;
    for m in entries {if m.name==name {hit=Some(m);}}
    return hit;
}
fn append(names:List<String>,name:String)->List<String> {
    return if idOf(names,name)<0 {names.concat([name])} else {names};
}
fn products(names:List<String>,m:Material)->List<String> {
    var out:List<String>=names;
    for c in [m.melt,m.freeze,m.boil,m.condense,m.ignite] {
        if c.enabled {out=append(out,c.to);}
    }
    out=append(append(out,m.leaves),m.breaks);
    if js.truthy(m.smoke) {out=append(out,"smoke");}
    if js.truthy(m.eats) {out=append(out,"fumes");}
    if js.truthy(m.flames) {out=append(out,"fire");}
    return out;
}
// grid.spec walks a growing array, then the reaction list. Overrides
// belong to the later runtime stage and do not alter this traversal.
// An empty result flags an unknown material, as valid lists start with air.
pub fn gridNames(used:List<String>)->List<String> {
    return namesWith(used,standard());
}
fn expandProducts(table:List<Material>,used:List<String>)->List<String> {
    var names:List<String>=used;
    var cursor:u32=2;
    while cursor<length(names) && length(names)<=256 limit 256 {
        let current=names;
        let found=find(table,names.at_or(cursor,""));
        names=found.fold(fn(m)=>products(current,m),fn(unit)=>[]);
        cursor=cursor+1;
    }
    return names;
}
fn expandPairs(used:List<String>,pairs:List<Rule>)->List<String> {
    var names:List<String>=used;
    for r in pairs {
        if idOf(names,r.a)>=0 && idOf(names,r.b)>=0 {
            names=append(append(names,r.first),r.second);
        }
    }
    return names;
}
pub fn namesWith(used:List<String>,catalog:Catalog)->List<String> {
    let table=entries(catalog);
    let pairs=reactions().concat(catalog.reactions);
    var names:List<String>=["air","wall"];
    var valid:Bool=true;
    for key in used.concat(["fire","smoke","steam","water","ice","snow","acid","gravel","dust"]) {
        if !find(table,key).fold(fn(m)=>true,fn(unit)=>false) {valid=false;}
        names=append(names,key);
    }
    if !valid {return [];}
    var before:u32=0;
    while before!=length(names) && length(names)>0 && length(names)<=256 limit 256 {
        before=length(names);
        names=expandPairs(expandProducts(table,names),pairs);
    }
    return if length(names)<=256 {names} else {[]};
}

record Row {
    state:u32,density:f64,flow:u32,slow:f64,slide:f64,cond:f64,temp:f64,hold:Bool,
    melt:i32,meltAt:f64,freeze:i32,freezeBelow:f64,boil:i32,boilAt:f64,condense:i32,condenseBelow:f64,chance:f64,
    ignite:i32,igniteAt:f64,radius:f64,power:f64,life0:u32,life1:u32,leaves:i32,smoke:f64,flames:f64,
    breaks:i32,hard:f64,brittle:Bool,acid:f64,eats:f64,fumes:f64,glow0:f64,glow1:f64,alpha:f64,airy:u32,cols:List<u32>,
}
fn single(v:f64)->f64 {return f64_from_f32(f32_from_f64(v));}
fn fallback(v:f64,d:f64)->f64 {return choose(js.truthy(v),v,d);}
fn target(names:List<String>,c:Change)->i32 {return if c.enabled {idOf(names,c.to)} else {-1};}
fn threshold(c:Change)->f64 {return if c.enabled {single(c.at)} else {0f64};}
fn outputId(names:List<String>,name:String)->i32 {return if name=="" {-1} else {idOf(names,name)};}
pub fn resolveRow(names:List<String>,amb:f64,m:Material)->Row {
    let conductivity=fallback(m.cond,0.1f64)*0.15f64/fallback(m.cap,1f64);
    let state:u32=choose(m.state<=6,m.state,0);
    let airy:u32=if state==0 || state==5 {1} else {choose(state==6,2,0)};
    let blast=m.ignite.enabled && m.blast;
    return Row{state:state,density:single(fallback(m.density,0f64)),flow:js.uint32(m.flow)&255,slow:single(m.slow),
        slide:single(m.slide),cond:single(choose(conductivity>0.16f64,0.16f64,conductivity)*6f64),
        temp:single(m.temp.fold(fn(v)=>v,fn(unit)=>amb)),hold:state==6 || m.hold,
        melt:target(names,m.melt),meltAt:threshold(m.melt),freeze:target(names,m.freeze),freezeBelow:threshold(m.freeze),
        boil:target(names,m.boil),boilAt:threshold(m.boil),condense:target(names,m.condense),condenseBelow:threshold(m.condense),
        chance:if m.condense.enabled {single(fallback(m.chance,0.05f64))} else {0f64},
        ignite:if blast {-2} else {target(names,m.ignite)},igniteAt:threshold(m.ignite),
        radius:choose(blast,single(m.radius),0f64),power:choose(blast,single(m.power),0f64),
        life0:js.uint32(m.life0)&65535,life1:js.uint32(m.life1)&65535,leaves:idOf(names,m.leaves),
        smoke:single(fallback(m.smoke,0f64)),flames:single(fallback(m.flames,0f64)),breaks:outputId(names,m.breaks),
        hard:single(fallback(m.hard,1f64)),brittle:m.brittle,acid:single(fallback(m.acid,0f64)),
        eats:single(fallback(m.eats,0f64)),fumes:single(fallback(m.fumes,0f64)),glow0:single(m.glow0),glow1:single(m.glow1),
        alpha:single(fallback(m.alpha,1f64)),airy:airy,cols:colors(m,None,None)};
}
pub fn life(row:Row,state:u32)->u32 {
    let lo=f64_from_u32(row.life0);
    return if row.life1==0 {0} else {js.uint32(lo+unit(state)*(f64_from_u32(row.life1)-lo))&65535};
}
record Sample {state:u32,value:u32,}
pub fn drawTone(state:u32)->Sample {
    let s=next(state);
    return Sample{state:s,value:tone(s)};
}
pub fn drawLife(row:Row,state:u32)->Sample {
    if row.life1==0 {return Sample{state:state,value:0};}
    let s=next(state);
    return Sample{state:s,value:life(row,s)};
}
fn reactionCode(k:u32)->i32 {
    let code=signedId(k&65535);
    return if code>=32768 {code-65536} else {code};
}
record Reaction {a:i32,b:i32,chance:f64,}
record Resolved {
    valid:Bool,names:List<String>,rows:List<Row>,rx:List<i32>,pairs:List<Reaction>,
    fire:i32,smoke:i32,fumes:i32,dust:i32,snow:i32,ice:i32,
}
// The table is indexed by cell byte. Missing names invalidate the
// table. Missing conversion targets instead retain JS's signed -1.
pub fn resolve(names:List<String>,amb:f64,overrides:List<Material>,extra:List<Rule>)->Resolved {
    let count:u32=length(names);
    let entries=materials().concat(overrides);
    var valid:Bool=count<=256 && count>=2 && names.at_or(0,"")=="air" && names.at_or(1,"")=="wall";
    var rows:Buffer<Row>=Buffer.empty();
    for key in names {
        let entry=find(entries,key);
        if !entry.fold(fn(m)=>true,fn(unit)=>false) {valid=false;}
        let m=entry.fold(fn(v)=>v,fn(unit)=>base(key,0,0f64,0f64,0f64,[]));
        rows=rows.push(resolveRow(names,amb,m));
    }
    var rx:Buffer<i32>=buffer_fill(choose(count<=256,count*count,0),-1);
    var pairs:Buffer<Reaction>=Buffer.empty();
    var k:u32=0;
    for r in reactions().concat(extra) {
        let a=idOf(names,r.a);
        let b=idOf(names,r.b);
        if count>=2 && count<=256 && a>=0 && b>=0 {
            pairs=pairs.push(Reaction{a:outputId(names,r.first),b:outputId(names,r.second),chance:r.chance});
            rx=rx.set(slotOf(a)*count+slotOf(b),reactionCode(k*2));
            rx=rx.set(slotOf(b)*count+slotOf(a),reactionCode(k*2+1));
            k=k+1;
        }
    }
    return Resolved{valid:valid,names:names,rows:rows.freeze(),rx:rx.freeze(),pairs:pairs.freeze(),
        fire:idOf(names,"fire"),smoke:idOf(names,"smoke"),fumes:idOf(names,"fumes"),
        dust:idOf(names,"dust"),snow:idOf(names,"snow"),ice:idOf(names,"ice")};
}
pub fn reaction(t:Resolved,a:u32,b:u32)->Option<Reaction> {
    let n=length(t.names);
    if a>=n || b>=n {return None;}
    let code=t.rx.at_or(a*n+b,-1);
    if code<0 {return None;}
    let k=slotOf(code);
    let pair=t.pairs.at_or(wrapping_shr(k,1),Reaction{a: -1,b: -1,chance:0f64});
    return Some(if (k&1)==0 {pair} else {Reaction{a:pair.b,b:pair.a,chance:pair.chance}});
}
