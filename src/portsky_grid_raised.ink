module StudioGridRaised;
import "js_vectors.ink" as vectors;
import "js_math.ink" as numeric;
import "js_number.ink" as number;
record Shape_locate_1 {x:f64,y:f64,edge:f64,i:f64,j:f64,half:f64,}
record Shape_local_0 {kind:f64,size:f64,origin:List<f64>,cos:f64,sin:f64,aspect:f64,gap:f64,}
// Coordinate records stay scalar while resolving a frame. Only callers
// requesting a coordinate list (polygon and query paths) allocate one.
record Pair {x:f64,y:f64,}
fn toLocal(p:Shape_local_0,x:f64,y:f64)->Pair {
    let ax=x-vectors.atNumber(p.origin,0);
    let ay=y-vectors.atNumber(p.origin,1);
    return Pair{x:(p.cos*ax+p.sin*ay)/p.size,y:(-p.sin*ax+p.cos*ay)/(p.size*p.aspect)};
}
pub fn local(p:Shape_local_0,x:f64,y:f64)->List<f64> {
    let q=toLocal(p,x,y);
    return [q.x,q.y];
}
record Shape_world_0 {kind:f64,size:f64,origin:List<f64>,cos:f64,sin:f64,aspect:f64,gap:f64,}
fn toWorld(p:Shape_world_0,x:f64,y:f64)->Pair {
    return Pair{x:vectors.atNumber(p.origin,0)+p.size*(p.cos*x-p.sin*y*p.aspect),
        y:vectors.atNumber(p.origin,1)+p.size*(p.sin*x+p.cos*y*p.aspect)};
}
pub fn world(p:Shape_world_0,x:f64,y:f64)->List<f64> {
    let q=toWorld(p,x,y);
    return [q.x,q.y];
}
pub fn piece0(web_local_0:f64,web_local_1:f64)->Shape_locate_1 {
let web_local_2:f64=sqrt(f64_from_bits(4613937818241073152));
let web_local_3:f64=f64_from_bits(0);
let web_local_4:f64=number.subtract(web_local_0,number.divide(web_local_1,web_local_2));
let web_local_5:f64=number.divide(number.multiply(f64_from_bits(4611686018427387904),web_local_1),web_local_2);
let web_local_6:f64=number.subtract(number.negate(web_local_4),web_local_5);
let web_local_7:f64=floor(number.add(web_local_4,f64_from_bits(4602678819172646912)));
let web_local_8:f64=floor(number.add(web_local_5,f64_from_bits(4602678819172646912)));
let web_local_9:f64=floor(number.add(web_local_6,f64_from_bits(4602678819172646912)));
let web_local_10:f64=numeric.abs(number.subtract(web_local_7,web_local_4));
let web_local_11:f64=numeric.abs(number.subtract(web_local_8,web_local_5));
let web_local_12:f64=numeric.abs(number.subtract(web_local_9,web_local_6));
let web_local_13:Bool=((web_local_10>web_local_11)&&(web_local_10>web_local_12));
let web_local_14:f64=choose(web_local_13,number.subtract(number.negate(web_local_8),web_local_9),web_local_7);
let web_local_15:f64=choose((!(web_local_13)&&(web_local_11>web_local_12)),number.subtract(number.negate(web_local_14),web_local_9),web_local_8);
let web_local_16:f64=number.add(web_local_14,number.divide(web_local_15,f64_from_bits(4611686018427387904)));
let web_local_17:f64=number.multiply(number.divide(web_local_2,f64_from_bits(4611686018427387904)),web_local_15);
let web_local_18:f64=number.subtract(web_local_0,web_local_16);
let web_local_19:f64=number.subtract(web_local_1,web_local_17);
let web_local_20:f64=number.subtract(f64_from_bits(4607182418800017408),number.multiply(f64_from_bits(4611686018427387904),numeric.max(numeric.max(numeric.abs(web_local_18),numeric.abs(number.add(number.multiply(f64_from_bits(4602678819172646912),web_local_18),number.multiply(number.divide(web_local_2,f64_from_bits(4611686018427387904)),web_local_19)))),numeric.abs(number.subtract(number.multiply(f64_from_bits(4602678819172646912),web_local_18),number.multiply(number.divide(web_local_2,f64_from_bits(4611686018427387904)),web_local_19))))));
return Shape_locate_1{x:web_local_16,y:web_local_17,edge:numeric.max(f64_from_bits(0),web_local_20),i:web_local_14,j:web_local_15,half:web_local_3};
}
pub fn piece1(web_local_0:f64,web_local_1:f64)->Shape_locate_1 {
let web_local_2:f64=sqrt(f64_from_bits(4613937818241073152));
let web_local_3:f64=f64_from_bits(0);
let web_local_4:f64=number.subtract(web_local_0,number.divide(web_local_1,web_local_2));
let web_local_5:f64=number.divide(number.multiply(f64_from_bits(4611686018427387904),web_local_1),web_local_2);
let web_local_6:f64=floor(web_local_4);
let web_local_7:f64=floor(web_local_5);
let web_local_8:f64=number.subtract(web_local_4,web_local_6);
let web_local_9:f64=number.subtract(web_local_5,web_local_7);
let web_local_10:f64=choose((number.add(web_local_8,web_local_9)<=f64_from_bits(4607182418800017408)),f64_from_bits(0),f64_from_bits(4607182418800017408));
let web_local_11:f64=choose(number.truthy(web_local_10),number.divide(f64_from_bits(4611686018427387904),f64_from_bits(4613937818241073152)),number.divide(f64_from_bits(4607182418800017408),f64_from_bits(4613937818241073152)));
let web_local_12:f64=number.add(number.add(web_local_6,number.divide(web_local_7,f64_from_bits(4611686018427387904))),choose(number.truthy(web_local_10),f64_from_bits(4607182418800017408),f64_from_bits(4602678819172646912)));
let web_local_13:f64=number.divide(number.multiply(number.add(web_local_7,web_local_11),web_local_2),f64_from_bits(4611686018427387904));
let web_local_14:f64=number.multiply(f64_from_bits(4613937818241073152),choose(number.truthy(web_local_10),numeric.min(numeric.min(number.subtract(f64_from_bits(4607182418800017408),web_local_8),number.subtract(f64_from_bits(4607182418800017408),web_local_9)),number.subtract(number.add(web_local_8,web_local_9),f64_from_bits(4607182418800017408))),numeric.min(numeric.min(web_local_8,web_local_9),number.subtract(number.subtract(f64_from_bits(4607182418800017408),web_local_8),web_local_9))));
return Shape_locate_1{x:web_local_12,y:web_local_13,edge:numeric.max(f64_from_bits(0),web_local_14),i:web_local_6,j:web_local_7,half:web_local_10};
}
pub fn piece2(web_local_0:f64,web_local_1:f64)->Shape_locate_1 {
let web_local_2:f64=sqrt(f64_from_bits(4613937818241073152));
let web_local_3:f64=f64_from_bits(0);
let web_local_4:f64=number.add(web_local_0,number.multiply(f64_from_bits(4611686018427387904),web_local_1));
let web_local_5:f64=number.add(number.negate(web_local_0),number.multiply(f64_from_bits(4611686018427387904),web_local_1));
let web_local_6:f64=floor(web_local_4);
let web_local_7:f64=floor(web_local_5);
let web_local_8:f64=number.divide(number.subtract(web_local_6,web_local_7),f64_from_bits(4611686018427387904));
let web_local_9:f64=number.divide(number.add(number.add(web_local_6,web_local_7),f64_from_bits(4607182418800017408)),f64_from_bits(4616189618054758400));
let web_local_10:f64=number.subtract(f64_from_bits(4607182418800017408),numeric.max(numeric.abs(number.subtract(number.multiply(f64_from_bits(4611686018427387904),number.subtract(web_local_4,web_local_6)),f64_from_bits(4607182418800017408))),numeric.abs(number.subtract(number.multiply(f64_from_bits(4611686018427387904),number.subtract(web_local_5,web_local_7)),f64_from_bits(4607182418800017408)))));
return Shape_locate_1{x:web_local_8,y:web_local_9,edge:numeric.max(f64_from_bits(0),web_local_10),i:web_local_6,j:web_local_7,half:web_local_3};
}
pub fn locate(p:Shape_local_0,x:f64,y:f64)->Shape_locate_1 {
    let q=toLocal(p,x,y);
    let c=if p.kind==0f64 {piece0(q.x,q.y)} else {if p.kind==1f64 {piece1(q.x,q.y)} else {piece2(q.x,q.y)}};
    let plan=Shape_world_0{kind:p.kind,size:p.size,origin:p.origin,cos:p.cos,sin:p.sin,aspect:p.aspect,gap:p.gap};
    let w=toWorld(plan,c.x,c.y);
    return Shape_locate_1{..c,x:w.x,y:w.y};
}
