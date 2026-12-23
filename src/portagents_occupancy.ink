module StudioOccupancy;
import "portagents_contract.ink" as c;
import "geometry_math.ink" as v;
import "js_math.ink" as m;
import "rig.ink" as r;
import "portagents_observations.ink" as lexical;

pub fn id(value:String)->Bool {return c.identifier(value,false);}
pub fn radius(value:f64)->Bool {return value>=0f64&&value<=1e9f64;}
pub fn distance(a:r.Point,b:r.Point)->f64 {return v.dist(a,b);}
fn lower(a:r.Point,b:r.Point)->r.Point {return r.point(m.min(a.x,b.x),m.min(a.y,b.y),m.min(a.z,b.z));}
fn upper(a:r.Point,b:r.Point)->r.Point {return r.point(m.max(a.x,b.x),m.max(a.y,b.y),m.max(a.z,b.z));}
record Bounds {min:r.Point,max:r.Point,}
pub fn box(p:r.Point,low:r.Point,high:r.Point)->Bounds {return Bounds{min:lower(p,low),max:upper(p,high)};}
pub fn extent(old:r.Point,p:r.Point,low:r.Point,high:r.Point)->r.Point {return upper(old,upper(r.sub(p,low),r.sub(high,p)));}
pub fn region(p:r.Point,radius:f64,extent:r.Point)->Bounds {
    let biggest=m.max(m.abs(p.x),m.max(m.abs(p.y),m.abs(p.z)));
    let pad=m.max(m.max(1f64,radius),biggest)*1e-12f64;
    let d=r.point(radius,radius,radius);
    let e=r.point(pad,pad,pad);
    return Bounds{min:r.sub(r.sub(r.sub(p,d),e),extent),max:r.add(r.add(r.add(p,d),e),extent)};
}
pub fn state(hits:u32,missing:u32)->String {
    if hits>0 {return "occupied";}
    return if missing>0 {"unknown"} else {"free"};
}
pub fn classify(value:f64,radius:f64,field:Bool)->u32 {
    if !is_finite(value)&& !(field&&value>0f64) {return 2;}
    return if value<=radius {1} else {0};
}
record Ranked {distance:f64,kind:List<u32>,system:List<u32>,id:List<u32>,}
fn append(key:Buffer<u32>,field:List<u32>)->Buffer<u32> {
    var out:Buffer<u32>=key;
    for unit in field {out=out.push(unit+1);}
    return out.push(0);
}
// Flip the sign bit of positive distances and complement negative values.
// Both signed zeroes compare equal before applying the handle tie-break.
fn sortKey(row:Ranked)->List<u32> {
    let bits=f64_bits(if row.distance==0f64 {0f64} else {row.distance});
    let code=if row.distance<0f64 {bits^18446744073709551615} else {bits^9223372036854775808};
    let prefix:Buffer<u32>=buffer([word_narrow_u64_to_u32(wrapping_shr(code,32)),word_narrow_u64_to_u32(code&4294967295)]);
    return append(append(append(prefix,row.kind),row.system),row.id).freeze();
}
pub fn order(rows:List<Ranked>,limit:u32)->List<u32> {
    return lexical.order(rows.map(fn(row)=>sortKey(row))).take(limit);
}
record Decisions {occupied:u32,unknown:u32,conditions:u32,accepted:List<u32>,matched:u32,}
pub fn decisions(status:List<String>,limit:u32)->Decisions {
    var occupied:u32=0;
    var unknown:u32=0;
    var conditions:u32=0;
    var accepted:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for s in status {
        if s=="occupied" {occupied=occupied+1;}
        if s=="unknown" {unknown=unknown+1;}
        if s=="conditions" {conditions=conditions+1;}
        if s=="ok" {accepted=accepted.push(i);}
        i=i+1;
    }
    let ids=accepted.freeze();
    return Decisions{occupied:occupied,unknown:unknown,conditions:conditions,accepted:ids.take(limit),matched:length(ids)};
}
