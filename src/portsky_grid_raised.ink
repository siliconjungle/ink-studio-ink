module StudioGridRaised;
import "js_vectors.ink" as vectors;
import "js_math.ink" as numeric;
import "js_number.ink" as number;
record Shape_locate_1 {x:f64,y:f64,edge:f64,i:f64,j:f64,half:f64,}
record Shape_local_0 {kind:f64,size:f64,origin:List<f64>,cos:f64,sin:f64,aspect:f64,gap:f64,}
pub fn local(web_local_0:Shape_local_0,web_local_1:f64,web_local_2:f64)->List<f64> {
let web_local_3:f64=sqrt(f64_from_bits(4613937818241073152));
let web_local_4:f64=number.subtract(web_local_1,vectors.atNumber((web_local_0).origin,0));
let web_local_5:f64=number.subtract(web_local_2,vectors.atNumber((web_local_0).origin,1));
return [number.divide(number.add(number.multiply((web_local_0).cos,web_local_4),number.multiply((web_local_0).sin,web_local_5)),(web_local_0).size),number.divide(number.add(number.multiply(number.negate((web_local_0).sin),web_local_4),number.multiply((web_local_0).cos,web_local_5)),number.multiply((web_local_0).size,(web_local_0).aspect))];
}
record Shape_world_0 {kind:f64,size:f64,origin:List<f64>,cos:f64,sin:f64,aspect:f64,gap:f64,}
pub fn world(web_local_0:Shape_world_0,web_local_1:f64,web_local_2:f64)->List<f64> {
let web_local_3:f64=sqrt(f64_from_bits(4613937818241073152));
return [number.add(vectors.atNumber((web_local_0).origin,0),number.multiply((web_local_0).size,number.subtract(number.multiply((web_local_0).cos,web_local_1),number.multiply(number.multiply((web_local_0).sin,web_local_2),(web_local_0).aspect)))),number.add(vectors.atNumber((web_local_0).origin,1),number.multiply((web_local_0).size,number.add(number.multiply((web_local_0).sin,web_local_1),number.multiply(number.multiply((web_local_0).cos,web_local_2),(web_local_0).aspect))))];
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
let q=local(p,x,y);
let a=q.at_or(0,0f64);
let b=q.at_or(1,0f64);
let c=if p.kind==0f64 {piece0(a,b)} else {if p.kind==1f64 {piece1(a,b)} else {piece2(a,b)}};
let w=world(Shape_world_0{kind:p.kind,size:p.size,origin:p.origin,cos:p.cos,sin:p.sin,aspect:p.aspect,gap:p.gap},c.x,c.y);
return Shape_locate_1{x:w.at_or(0,0f64),y:w.at_or(1,0f64),edge:c.edge,i:c.i,j:c.j,half:c.half};
}
