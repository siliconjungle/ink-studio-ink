module StudioGeometryExact;
import "portscene_raised.ink" as raised;

// Adaptive planar predicates. The ordinary path is raised from p48.
// An uncertain sign needs exact arithmetic even for subnormal coordinates.
// A coordinate is an integer multiple of 2^-1074. The shared scale cancels
// from both determinants. Balanced 22-bit digits keep every product and
// accumulated coefficient of these degree-four predicates below 2^53.
record Exact { start:u32,digits:List<f64>, }
record Vec { x:Exact,y:Exact, }
fn zero()->Exact {return Exact{start:0,digits:[]};}
fn small(a:u32,b:u32)->u32 {return if a<b {a} else {b};}
fn large(a:u32,b:u32)->u32 {return if a>b {a} else {b};}
fn seq(n:u32)->List<u32> {return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(unused)=>i);}
fn normalize(start:u32,values:List<f64>)->Exact {
    var carry:f64=0f64;
    var lo:u32=length(values)+2;
    var hi:u32=0;
    var i:u32=0;
    var digits:Buffer<f64>=Buffer.empty();
    for v in values.concat([0f64,0f64]) {
        let x=v+carry;
        carry=floor((x+2097152f64)/4194304f64);
        let digit=x-4194304f64*carry;
        if digit!=0f64 {
            lo=small(lo,i);
            hi=i+1;
        }
        digits=digits.push(digit);
        i=i+1;
    }
    if hi==0 {return zero();}
    return Exact{start:start+lo,digits:digits.freeze().take(hi).drop(lo)};
}
fn decode(value:f64)->Exact {
    if value==0f64 {return zero();}
    let bits=f64_bits(value);
    let raw=word_narrow_u64_to_u32(wrapping_shr(bits,52)&2047);
    let exponent=if raw==0 {0} else {raw-1};
    let scale=f64_from_u32(wrapping_shl(1,rem_or(exponent,22,0)))*(if value<0f64 {-1f64} else {1f64});
    let a=f64_from_u64(bits&4194303);
    let b=f64_from_u64(wrapping_shr(bits,22)&4194303);
    let c=f64_from_u64(wrapping_shr(bits,44)&255)+(if raw==0 {0f64} else {256f64});
    return normalize(quot_or(exponent,22,0),[a*scale,b*scale,c*scale]);
}
fn at(value:Exact,i:u32)->f64 {
    if i<value.start {return 0f64;}
    return value.digits.at_or(i-value.start,0f64);
}
fn combine(a:Exact,b:Exact,sign:f64)->Exact {
    if length(b.digits)==0 {return a;}
    if length(a.digits)==0 {return normalize(b.start,b.digits.map(fn(x)=>x*sign));}
    let lo=small(a.start,b.start);
    let hi=large(a.start+length(a.digits),b.start+length(b.digits));
    return normalize(lo,seq(hi-lo).map(fn(i)=>at(a,i+lo)+sign*at(b,i+lo)));
}
fn add(a:Exact,b:Exact)->Exact {return combine(a,b,1f64);}
fn sub(a:Exact,b:Exact)->Exact {return combine(a,b,-1f64);}
fn product(a:Exact,b:Exact)->Exact {
    if length(a.digits)==0 || length(b.digits)==0 {return zero();}
    var out:Buffer<f64>=buffer_fill(length(a.digits)+length(b.digits)-1,0f64);
    var i:u32=0;
    for x in a.digits {
        if x!=0f64 {
            var j:u32=i;
            for y in b.digits {
                let coefficient=out.at_or(j,0f64)+x*y;
                out=out.set(j,coefficient);
                j=j+1;
            }
        }
        i=i+1;
    }
    return normalize(a.start+b.start,out.freeze());
}
fn sign(a:Exact)->f64 {
    let n=length(a.digits);
    if n==0 {return 0f64;}
    return if a.digits.at_or(n-1,0f64)>0f64 {1f64} else {-1f64};
}
fn delta(a:List<f64>,b:List<f64>)->Vec {
    return Vec{x:sub(decode(a.at_or(0,0f64)),decode(b.at_or(0,0f64))),
        y:sub(decode(a.at_or(1,0f64)),decode(b.at_or(1,0f64)))};
}
fn cross(a:Vec,b:Vec)->Exact {return sub(product(a.x,b.y),product(a.y,b.x));}
fn lift(v:Vec)->Exact {return add(product(v.x,v.x),product(v.y,v.y));}
pub fn facing2(a:List<f64>,b:List<f64>,c:List<f64>)->f64 {
    let fast=raised.orient(a,b,c);
    if fast!=0f64 {return fast;}
    if a==b || a==c || b==c {return 0f64;}
    return sign(cross(delta(b,a),delta(c,a)));
}
pub fn incircle(a:List<f64>,b:List<f64>,c:List<f64>,d:List<f64>)->f64 {
    let fast=raised.circle(a,b,c,d);
    if fast!=0f64 {return fast;}
    let x=delta(a,d);
    let y=delta(b,d);
    let z=delta(c,d);
    let p=product(lift(x),cross(y,z));
    let q=product(lift(y),cross(z,x));
    let r=product(lift(z),cross(x,y));
    return sign(add(add(p,q),r));
}
