module StudioPbrTables;
import "js_math.ink" as m;
import "js_number.ink" as n;

fn v(a:List<f64>,i:u32)->f64 {return a.at_or(i,f64_from_bits(9221120237041090560));}
fn flag(x:Bool)->f64 {return if x {1f64} else {0f64};}
pub fn ramp(offset:f64,count:f64,kind:String,strength:f64,wrap:f64)->List<f64> {
    let code=if kind=="step" {0f64} else {if kind=="linear" {1f64} else {if kind=="smooth" {2f64} else {-1f64}}};
    return [offset/4f64+1f64,count,code,strength,wrap];
}
pub fn stop(rgb:List<f64>,at:f64,amount:f64)->List<f64> {
    return [v(rgb,0),v(rgb,1),v(rgb,2),at,amount,0f64,0f64,0f64];
}
record Material {
    base:List<f64>,roughness:f64,metalness:f64,f0:f64,anisotropy:f64,
    emission:List<f64>,coat:f64,highlight:List<f64>,threshold:f64,coatRoughness:f64,highlightWeight:f64,
}
pub fn material(a:Material,ramps:List<f64>)->List<f64> {
    let b=a.base;let e=a.emission;let h=a.highlight;
    return [b.at_or(0,0f64),b.at_or(1,0f64),b.at_or(2,0f64),flag(length(b)!=0),
        a.roughness,a.metalness,a.f0,a.anisotropy,v(e,0),v(e,1),v(e,2),a.coat,
        v(h,0),v(h,1),v(h,2),a.threshold,a.coatRoughness,a.highlightWeight,v(ramps,0),v(ramps,1)];
}
pub fn light(d:List<f64>,intensity:f64,c:List<f64>)->List<f64> {
    return [v(d,0),v(d,1),v(d,2),intensity,v(c,0),v(c,1),v(c,2),0f64];
}
record Projection {
    origin:List<f64>,reach:f64,u:List<f64>,feather:f64,v:List<f64>,weight:f64,normal:List<f64>,id:f64,
    base:List<f64>,roughness:f64,metalness:f64,coat:f64,emission:List<f64>,
}
pub fn projection(a:Projection)->List<f64> {
    let b=a.base;let e=a.emission;
    return [v(a.origin,0),v(a.origin,1),v(a.origin,2),a.reach,
        v(a.u,0),v(a.u,1),v(a.u,2),a.feather,v(a.v,0),v(a.v,1),v(a.v,2),a.weight,
        v(a.normal,0),v(a.normal,1),v(a.normal,2),a.id,
        b.at_or(0,0f64),b.at_or(1,0f64),b.at_or(2,0f64),flag(length(b)!=0),
        a.roughness,a.metalness,a.coat,flag(length(e)!=0),e.at_or(0,0f64),e.at_or(1,0f64),e.at_or(2,0f64),0f64];
}
pub fn sky(c:List<f64>,x:f64)->List<f64> {return [v(c,0),v(c,1),v(c,2),x];}

record Block {start:f64,pointer:f64,table:f64,data:f64,end:f64,}
pub fn block(start:f64,size:f64,layers:f64,offset:f64)->Block {
    let padded=ceil(size/4f64)*4f64;
    let pointer=start+padded;
    let table=if layers>0f64 {offset+pointer/4f64+1f64} else {0f64};
    let data=if n.truthy(table) {pointer+padded} else {pointer};
    return Block{start:start,pointer:pointer,table:table,data:data,end:data+layers*8f64};
}
pub fn layer(data:f64,index:f64,offset:f64)->List<f64> {
    let start=data+index*8f64;
    return [start,offset+start/4f64+1f64];
}
record Shadow {
    right:List<f64>,minU:f64,up:List<f64>,minV:f64,width:f64,height:f64,texel:f64,bias:f64,filter:f64,
}
pub fn shadow(a:Shadow,offset:f64,start:f64,table:f64)->List<f64> {
    return [v(a.right,0),v(a.right,1),v(a.right,2),a.minU,v(a.up,0),v(a.up,1),v(a.up,2),a.minV,
        a.width,a.height,a.texel,a.bias,offset+start/4f64,a.filter,table,0f64];
}

record Layout {blocks:List<Block>,size:f64,}
pub fn layout(sizes:List<f64>,counts:List<f64>,offset:f64)->Layout {
    var blocks:Buffer<Block>=Buffer.empty();var cursor:f64=0f64;var i:u32=0;
    for size in sizes {
        let next=block(cursor,size,counts.at_or(i,0f64),offset);
        blocks=blocks.push(next);cursor=next.end;i=i+1;
    }
    return Layout{blocks:blocks.freeze(),size:cursor};
}
pub fn ramp_passes()->List<u32> {return [0,1];}
pub fn header(offset:f64,count:f64,kind:String,strength:f64,wrap:f64,pass:u32)->List<f64> {
    return if pass==0 {ramp(offset,count,kind,strength,wrap)} else {ramp(offset,count,kind,1f64,0f64)};
}
