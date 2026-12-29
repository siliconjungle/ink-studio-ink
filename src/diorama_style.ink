module Studio.DioramaStyle;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_references.ink" as refs;

// Keep palette indices and ramps separate. In particular, a scene swap
// of the palette never renumbers a role or merges two look definitions.
record Materials {palette:j.Json,roles:j.Json,}
record Style {palette:j.Json,roles:j.Json,sun:j.Json,amb:Option<j.Json>,sky:Option<j.Json>,finish:j.Json,}
pub fn roles()->List<String> {
    return ["stone","dark","pale","earth","wood","moss","leaf","water","metal","bone","ember","glow","accent"];
}
fn number(v:f64)->j.Json {return j.number(d.token(v));}
fn numbers(xs:List<u32>)->j.Json {return j.array(xs.map(fn(v)=>number(f64_from_u32(v))));}
fn sun(x:f64,y:f64,z:f64)->j.Json {return j.array([number(x),number(y),number(z)]);}
fn stock(palette:List<u32>,ramps:List<List<u32>>,light:j.Json,amb:f64,sky:f64,detail:f64,dither:f64)->j.Json {
    let colors=roles().map_indexed(fn(i)=>fn(k)=>d.member(k,numbers(ramps.at_or(i,[]))));
    let finish=j.object([d.member("detail",number(detail)),d.member("dither",number(dither))]);
    return j.object([d.member("palette",numbers(palette)),d.member("roles",j.object(colors)),d.member("sun",light),
        d.member("amb",number(amb)),d.member("sky",number(sky)),d.member("finish",finish)]);
}
fn slate()->j.Json {
    let palette:List<u32>=[460811,1382172,2764342,4672855,7173244,10133660,13619912,2046498,3500854,6727232,
        11063386,3810326,6175522,9067056,12092490,8006174,13120030,16742954,16765514,16774080,
        1454666,2381434,4889248,11067608,4859744,8012438,11563204,6969898,11045434,14729312];
    return stock(palette,[[1,2,3,4,5],[1,1,2,3],[3,4,5,6],[11,11,12,13],[11,12,13,14],
        [7,8,9,10],[7,8,9,10],[20,21,22,23],[27,28,29,29],[4,5,6,6],[15,16,17,18],[18,19],[24,25,26]],
        sun(-0.5f64,0.8f64,0.45f64),0.14f64,0.26f64,14f64,0.25f64);
}
fn moss()->j.Json {
    let palette:List<u32>=[725268,1848870,3500854,8566098,14676164,4853018,11345718,16737396];
    return stock(palette,[[1,2,3,4],[0,1,1,2],[3,4,4],[1,1,2],[1,2,2,3],[1,2,3],[2,3,4],
        [5,5,6],[2,3,4],[3,4,4],[5,6,7],[7,4],[5,6,7]],sun(-0.45f64,0.75f64,0.5f64),0.16f64,0.3f64,12f64,0.35f64);
}
fn ember()->j.Json {
    let palette:List<u32>=[788232,1970710,3678250,5911616,8802906,12094080,15124648,2761750,4867104,8023596,
        4854808,10234404,15103790,16761418,16772784,1712696,2899038,5400716,9086656,6961682,11037218,14722624];
    return stock(palette,[[1,2,3,4,5],[1,1,2],[4,5,6],[1,2,7,8],[2,19,19,20],[7,8,9],[8,9,21],
        [15,16,17,18],[19,20,21,21],[5,6,6],[10,11,12,13],[13,14],[16,17,18]],
        sun(-0.7f64,0.45f64,0.4f64),0.12f64,0.2f64,14f64,0.3f64);
}
fn named(id:String,registry:j.Json)->j.Json {
    if d.has(registry,id) {return d.get(registry,id);}
    if id=="slate" {return slate();}
    if id=="moss" {return moss();}
    return if id=="ember" {ember()} else {j.null()};
}
fn present(raw:j.Json)->Bool {
    if raw==j.null() || raw==j.boolean(false) || raw==j.text("") {return false;}
    return d.number(raw)!=0f64;
}
fn pick(a:j.Json,b:j.Json,c:j.Json)->j.Json {
    if present(a) {return a;}
    return if present(b) {b} else {c};
}
fn overlay(a:j.Json,b:j.Json,c:j.Json)->j.Json {return d.overlay(d.overlay(a,d.fields(b)),d.fields(c));}
fn chooseField(a:j.Json,b:j.Json,c:j.Json,key:String)->Option<j.Json> {
    let row=if d.has(a,key) {a} else {if d.has(b,key) {b} else {c}};
    return j.lookup(d.fields(row),key);
}
// The registry accepts additional named styles and overrides without
// mutating global state. The style object itself can also be inline.
pub fn styleOf(spec:j.Json,registry:j.Json)->Result<Option<Style>,String> {
    let own=if d.has(spec,"style") {d.get(spec,"style")} else {j.text("slate")};
    let base=j.as_text(own).fold(fn(k)=>named(k,registry),fn(e)=>
        if present(d.get(own,"extends")) {named(d.text(own,"extends"),registry)} else {own});
    if !present(base) {return Ok(None);}
    let palette=pick(d.get(spec,"palette"),d.get(own,"palette"),d.get(base,"palette"));
    if palette==j.null() {
        return Err(if d.has(base,"palette") {"Cannot read properties of null (reading 'slice')"}
            else {"Cannot read properties of undefined (reading 'slice')"});
    }
    if !refs.array(palette) && !j.as_text(palette).fold(fn(t)=>true,fn(e)=>false) {
        return Err("(spec.palette || own.palette || base.palette).slice is not a function");
    }
    let light=d.get(spec,"light");
    let dir=pick(d.get(own,"sun"),d.get(base,"sun"),sun(-0.5f64,0.8f64,0.45f64));
    let direction=if present(d.get(light,"sun")) {d.get(light,"sun")} else {dir};
    let colors=overlay(d.get(base,"roles"),d.get(own,"roles"),d.get(spec,"roles"));
    let finish=overlay(d.get(base,"finish"),d.get(own,"finish"),d.get(spec,"finish"));
    return Ok(Some(Style{palette:palette,roles:colors,sun:direction,amb:chooseField(light,own,base,"amb"),
        sky:chooseField(light,own,base,"sky"),finish:finish}));
}
pub fn sceneLook(spec:j.Json)->Result<Option<j.Json>,String> {
    let style=styleOf(spec,j.object([]))?;
    return Ok(style.fold(fn(row)=>j.lookup(d.fields(row.finish),"look"),fn(u)=>None));
}
pub fn sceneMaterials(spec:j.Json)->Result<Materials,String> {
    let style=styleOf(spec,j.object([]))?;
    return style.fold(fn(s)=>Ok(Materials{palette:s.palette,roles:s.roles}),
        fn(u)=>Err("Cannot destructure property 'palette' of 'styleOf(...)' as it is null."));
}
