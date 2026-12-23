module StudioWorldSpatial;
import "js_math.ink" as math;
import "js_number.ink" as number;

pub fn finite(values:List<f64>)->Bool {
    var ok:Bool=true;
    for x in values {ok=ok&&is_finite(x);}
    return ok;
}
pub fn category(categories:List<String>,value:String)->Bool {
    var found:Bool=false;
    for item in categories {found=found||item==value;}
    return found;
}
pub fn contains(x:f64,lo:f64,hi:f64,open:Bool)->Bool {
    return x>=lo&&(if open {x<hi} else {x<=hi});
}
pub fn ordered(lo:List<f64>,hi:List<f64>)->Bool {
    return repeat_until(length(lo),true,fn(ok)=>!ok,fn(i)=>fn(ok)=>lo.at_or(i,0f64)<=hi.at_or(i,0f64));
}
pub fn project(values:List<f64>,indices:List<u32>)->List<f64> {
    return indices.map(fn(i)=>values.at_or(i,math.nan()));
}
pub fn subtract(values:List<f64>,origin:List<f64>)->List<f64> {
    let start:Buffer<f64>=Buffer.empty();
    return repeat_until(length(values),start,fn(v)=>false,fn(i)=>fn(v)=>
        v.push(values.at_or(i,0f64)-origin.at_or(i,math.nan()))).freeze();
}
pub fn size(counts:List<f64>)->f64 {
    var count:f64=1f64;
    for n in counts {count=count*n;}
    return count;
}
record Grid {extent:List<f64>,stride:List<f64>,valid:Bool,}
pub fn grid(counts:List<f64>,lo:List<f64>,hi:List<f64>)->Grid {
    let extent=subtract(hi,lo);
    var stride:Buffer<f64>=Buffer.empty();
    var size:f64=1f64;
    var valid:Bool=true;
    var i:u32=0;
    for n in counts {
        stride=stride.push(size);
        size=size*n;
        let span=extent.at_or(i,math.nan());
        valid=valid&&(n==1f64||(is_finite(span)&&span>0f64));
        i=i+1;
    }
    return Grid{extent:extent,stride:stride.freeze(),valid:valid};
}
record Node {node:List<f64>,weight:f64,index:f64,}
fn corner(coords:List<f64>,stride:List<f64>,mask:u32,nearest:Bool)->Node {
    var weight:f64=1f64;
    var index:f64=0f64;
    var node:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for x in coords {
        let lower=floor(x);
        let fraction=x-lower;
        let upper=(wrapping_shr(mask,i)&1)==1;
        let pos=if nearest {number.round(x)} else {if upper {lower+1f64} else {lower+0f64}};
        if !nearest {weight=weight*(if upper {fraction} else {1f64-fraction});}
        node=node.push(pos);
        index=index+pos*stride.at_or(i,math.nan());
        i=i+1;
    }
    return Node{node:node.freeze(),weight:weight,index:index};
}
fn append(nodes:Buffer<Node>,entry:Node)->Buffer<Node> {
    if entry.weight==0f64 {return nodes;}
    return nodes.push(entry);
}
pub fn stencil(point:List<f64>,counts:List<f64>,lo:List<f64>,extent:List<f64>,stride:List<f64>,nearest:Bool)->List<Node> {
    var coords:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for x in point {
        let last=counts.at_or(i,math.nan())-1f64;
        let t=if last==0f64 {0f64} else {math.min(last,math.max(0f64,(x-lo.at_or(i,math.nan()))/extent.at_or(i,math.nan())*last))};
        coords=coords.push(t);
        i=i+1;
    }
    let positions=coords.freeze();
    let one:u32=1;
    let count=if nearest {one} else {wrapping_shl(one,length(counts))};
    let start:Buffer<Node>=Buffer.empty();
    return repeat_until(count,start,fn(nodes)=>false,fn(mask)=>fn(nodes)=>append(nodes,corner(positions,stride,mask,nearest))).freeze();
}
pub fn interpolate(rows:List<List<f64>>,weights:List<f64>,components:u32)->List<f64> {
    var a:f64=0f64;
    var b:f64=0f64;
    var c:f64=0f64;
    var i:u32=0;
    for row in rows {
        let gain=weights.at_or(i,0f64);
        a=a+row.at_or(0,math.nan())*gain;
        b=b+row.at_or(1,math.nan())*gain;
        c=c+row.at_or(2,math.nan())*gain;
        i=i+1;
    }
    if components==1 {return [a];}
    if components==2 {return [a,b];}
    return [a,b,c];
}
