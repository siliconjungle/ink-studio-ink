module StudioAnimationTimecode;
import "js_number.ink" as number;
import "js_math.ink" as math;

// Take positions accept 128-digit fractions. A decimal timestamp can need
// even more digits for its denominator (for example 5e-324). Store unsigned
// magnitudes in little-endian base 10,000 so each digit product, incoming
// carry and accumulated digit together fit in u32.
record Integer {negative:Bool,digits:List<u32>,}
record Ratio {n:Integer,d:Integer,}
record Division {whole:List<u32>,rest:List<u32>,}
record Search {low:u32,high:u32,}
record Pair {a:List<u32>,b:List<u32>,}
fn base()->u32 {return 10000;}
fn trim(digits:List<u32>)->List<u32> {
    var i:u32=0;
    var n:u32=0;
    for digit in digits {
        i=i+1;
        if digit!=0 {n=i;}
    }
    return digits.take(n);
}
fn single(x:u32)->List<u32> {return if x==0 {[]} else {[x]};}
fn one(x:List<u32>)->Bool {return length(x)==1&&x.at_or(0,0)==1;}
fn less(x:List<u32>,y:List<u32>)->Bool {
    if length(x)!=length(y) {return length(x)<length(y);}
    var result:Bool=false;
    var i:u32=0;
    for a in x {
        let b=y.at_or(i,0);
        if a!=b {result=a<b;}
        i=i+1;
    }
    return result;
}
fn plus(x:List<u32>,y:List<u32>)->List<u32> {
    let longer=if length(x)>=length(y) {x} else {y};
    let shorter=if length(x)>=length(y) {y} else {x};
    var out:Buffer<u32>=Buffer.empty();
    var carry:u32=0;
    for digit in longer {
        let v=digit+carry+shorter.at_or(out.len(),0);
        out=out.push(rem_or(v,base(),0));
        carry=quot_or(v,base(),0);
    }
    if carry!=0 {out=out.push(carry);}
    return out.freeze();
}
// Precondition: x >= y.
fn minus(x:List<u32>,y:List<u32>)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    var borrow:u32=0;
    for digit in x {
        let sub=y.at_or(out.len(),0)+borrow;
        if digit<sub {
            out=out.push(digit+base()-sub);
            borrow=1;
        } else {
            out=out.push(digit-sub);
            borrow=0;
        }
    }
    return trim(out.freeze());
}
fn times_digit(x:List<u32>,k:u32)->List<u32> {
    if k==0||length(x)==0 {return [];}
    if k==1 {return x;}
    var carry:u32=0;
    var out:Buffer<u32>=Buffer.empty();
    for digit in x {
        let v=digit*k+carry;
        out=out.push(rem_or(v,base(),0));
        carry=quot_or(v,base(),0);
    }
    if carry!=0 {out=out.push(carry);}
    return out.freeze();
}
fn times(x:List<u32>,y:List<u32>)->List<u32> {
    if length(x)<=1 {return times_digit(y,x.at_or(0,0));}
    if length(y)<=1 {return times_digit(x,y.at_or(0,0));}
    var output:Buffer<u32>=buffer_fill(length(x)+length(y),0);
    var i:u32=0;
    for a in x {
        var carry:u32=0;
        var j:u32=i;
        for b in y {
            let v=output.at_or(j,0)+a*b+carry;
            output=output.set(j,rem_or(v,base(),0));
            carry=quot_or(v,base(),0);
            j=j+1;
        }
        output=output.set(j,carry);
        i=i+1;
    }
    return trim(output.freeze());
}
fn short_divide(x:List<u32>,digit:u32)->Division {
    var out:Buffer<u32>=buffer_fill(length(x),0);
    var i:u32=length(x);
    var carry:u32=0;
    for entry in x {
        i=i-1;
        let v=carry*base()+x.at_or(i,0);
        out=out.set(i,quot_or(v,digit,0));
        carry=rem_or(v,digit,0);
    }
    return Division{whole:trim(out.freeze()),rest:single(carry)};
}
fn narrow(s:Search,x:List<u32>,y:List<u32>)->Search {
    let mid=quot_or(s.low+s.high,2,0);
    return if less(x,times_digit(y,mid)) {Search{..s,high:mid}} else {Search{..s,low:mid}};
}
fn quotient_digit(x:List<u32>,y:List<u32>)->u32 {
    if less(x,y) {return 0;}
    // Prefixes of the divisor bound the trial digit. The interval is
    // always narrower than the radix, so fourteen bisections suffice.
    let n=length(y);
    let a=x.at_or(n,0)*base()+x.at_or(n-1,0);
    let b=y.at_or(n-1,0);
    let top=quot_or(a,b,0)+1;
    let initial=Search{low:quot_or(a,b+1,0),high:if top<base() {top} else {base()}};
    let found=repeat_until(14,initial,fn(s)=>s.high<=s.low+1,fn(i)=>fn(s)=>narrow(s,x,y));
    return found.low;
}
fn divide(x:List<u32>,y:List<u32>)->Division {
    if less(x,y) {return Division{whole:[],rest:x};}
    if one(y) {return Division{whole:x,rest:[]};}
    if length(y)<=1 {return short_divide(x,y.at_or(0,1));}
    let count=length(x)-length(y)+1;
    var i:u32=count;
    var out:Buffer<u32>=buffer_fill(count,0);
    var rest:List<u32>=x.drop(count);
    for entry in x.take(count) {
        i=i-1;
        let next=x.at_or(i,0);
        let current=if length(rest)==0 {single(next)} else {[next].concat(rest)};
        let digit=quotient_digit(current,y);
        out=out.set(i,digit);
        rest=if digit==0 {current} else {minus(current,times_digit(y,digit))};
    }
    return Division{whole:trim(out.freeze()),rest:rest};
}
fn step(s:Pair)->Pair {
    if one(s.b) {return Pair{a:[1],b:[]};}
    return Pair{a:s.b,b:divide(s.a,s.b).rest};
}
fn common(x:List<u32>,y:List<u32>)->List<u32> {
    let smaller=if length(x)<length(y) {length(x)} else {length(y)};
    // Two Euclidean steps at least halve the smaller magnitude.
    let result=repeat_until(28*smaller+2,Pair{a:x,b:y},fn(s)=>length(s.b)==0,fn(i)=>fn(s)=>step(s));
    return result.a;
}
fn integer(digits:List<u32>,negative:Bool)->Integer {
    return Integer{digits:digits,negative:negative&&length(digits)!=0};
}
fn positive(digits:List<u32>)->Integer {return integer(digits,false);}
fn negate(n:Integer)->Integer {return integer(n.digits,!n.negative);}
fn product(a:Integer,b:Integer)->Integer {return integer(times(a.digits,b.digits),a.negative!=b.negative);}
fn combine(a:Integer,b:Integer)->Integer {
    if a.negative==b.negative {return integer(plus(a.digits,b.digits),a.negative);}
    if less(a.digits,b.digits) {return integer(minus(b.digits,a.digits),b.negative);}
    return integer(minus(a.digits,b.digits),a.negative);
}
fn ratio(n:Integer,d:Integer)->Ratio {
    // A zero denominator is the boundary's RangeError sentinel.
    if length(d.digits)==0 {return Ratio{n:n,d:d};}
    if length(n.digits)==0 {return Ratio{n:n,d:positive([1])};}
    let sign=n.negative!=d.negative;
    let factor=common(n.digits,d.digits);
    if one(factor) {return Ratio{n:integer(n.digits,sign),d:positive(d.digits)};}
    return Ratio{n:integer(divide(n.digits,factor).whole,sign),d:positive(divide(d.digits,factor).whole)};
}
pub fn reduce(point:Ratio)->Ratio {return ratio(point.n,point.d);}
pub fn decimal(units:Integer,power:u32,small:Bool)->Ratio {
    let digits:List<u32>=[1,10,100,1000];
    let factor=digits.at_or(rem_or(power,4,0),1);
    let zeros:Buffer<u32>=buffer_fill(quot_or(power,4,0),0);
    let scale=positive(zeros.push(factor).freeze());
    return if small {ratio(units,scale)} else {Ratio{n:product(units,scale),d:positive([1])}};
}
pub fn compare(a:Ratio,b:Ratio)->f64 {
    let diff=combine(product(a.n,b.d),negate(product(b.n,a.d)));
    if length(diff.digits)==0 {return 0f64;}
    return if diff.negative {-1f64} else {1f64};
}
pub fn compare_numbers(a:f64,b:f64,c:f64,d:f64)->f64 {
    if a*d<c*b {return -1f64;}
    return if a*d>c*b {1f64} else {0f64};
}
// Older projects also pass unreduced Number pairs. These use binary64
// cross products and remainders, including their rounding at each step.
record Numeric {n:f64,d:f64,}
fn next_number(v:Numeric)->Numeric {return Numeric{n:v.d,d:number.remainder(v.n,v.d)};}
fn numeric_fraction(n:f64,d:f64)->Numeric {
    let top=if d<0f64 {-n} else {n};
    let bottom=if d<0f64 {-d} else {d};
    let initial=Numeric{n:if top<0f64 {-top} else {top},d:bottom};
    let result=repeat_until(4200,initial,fn(p)=>!number.truthy(p.d),fn(i)=>fn(p)=>next_number(p));
    return Numeric{n:top/result.n,d:bottom/result.n};
}
pub fn numeric(op:String,a:f64,b:f64,c:f64,d:f64)->Numeric {
    if op=="mul" {return numeric_fraction(a*c,b*d);}
    if op=="div" {return numeric_fraction(a*d,b*c);}
    return numeric_fraction(if op=="add" {a*d+c*b} else {a*d-c*b},b*d);
}
pub fn add(a:Ratio,b:Ratio)->Ratio {
    return ratio(combine(product(a.n,b.d),product(b.n,a.d)),product(a.d,b.d));
}
pub fn sub(a:Ratio,b:Ratio)->Ratio {return add(a,Ratio{n:negate(b.n),d:b.d});}
pub fn mul(a:Ratio,b:Ratio)->Ratio {return ratio(product(a.n,b.n),product(a.d,b.d));}
pub fn div(a:Ratio,b:Ratio)->Ratio {return ratio(product(a.n,b.d),product(a.d,b.n));}
pub fn affine(p:Ratio,from:Ratio,to:Ratio,start:Ratio,end:Ratio)->Ratio {
    return add(start,mul(sub(p,from),div(sub(end,start),sub(to,from))));
}
fn rounded(n:Integer,d:Integer,up:Bool)->Integer {
    let result=divide(n.digits,d.digits);
    let q=integer(result.whole,n.negative!=d.negative);
    if length(result.rest)==0||up==n.negative {return q;}
    return combine(q,integer([1],!up));
}
pub fn round_down(a:Ratio)->Integer {return rounded(a.n,a.d,false);}
pub fn seconds(n:f64,d:f64,shift:f64)->f64 {
    if shift==0f64 {return n/d;}
    return n/d*math.pow(2f64,shift);
}

record Reciprocal {exact:Bool,value:f64,}
record Rates {picture:Ratio,simulation:Ratio,audio:Ratio,}
record Location {frame:Integer,tick:Integer,cueTick:Integer,sample:Integer,showFrame:Integer,}
record Window {
    start:Ratio,end:Ratio,tick:Integer,endTick:Integer,simulationTime:Ratio,
    firstSample:Integer,endSample:Integer,
}
pub fn reciprocal(value:f64)->Reciprocal {
    let candidate=number.round(1f64/value);
    return Reciprocal{exact:candidate>=1f64&&1f64/candidate==value,value:candidate};
}
pub fn safe_index(x:f64)->Bool {return math.abs(x)<=9007199254740991f64&&floor(x)==x;}
pub fn valid_rates(hz:f64,ticks:f64,samples:f64)->Bool {
    return hz>=0.001f64&&hz<=1000f64&&ticks>=1f64/60f64&&ticks<=1000000f64&&
        samples>=1f64&&samples<=768000f64&&floor(samples)==samples;
}
fn coordinate(point:Ratio,rate:Ratio,up:Bool)->Integer {
    return rounded(product(point.n,rate.n),product(point.d,rate.d),up);
}
pub fn locate(rates:Rates,point:Ratio)->Location {
    let next=coordinate(point,rates.simulation,true);
    let cue=if next.negative||length(next.digits)==0 {positive([1])} else {next};
    return Location{frame:coordinate(point,rates.picture,false),tick:coordinate(point,rates.simulation,false),
        cueTick:cue,sample:coordinate(point,rates.audio,false),showFrame:coordinate(point,rates.picture,true)};
}
fn boundary(index:Integer,rate:Ratio)->Ratio {
    return ratio(product(index,rate.d),rate.n);
}
pub fn window(rates:Rates,index:Integer)->Window {
    let start=boundary(index,rates.picture);
    let end=boundary(combine(index,positive([1])),rates.picture);
    let tick=coordinate(start,rates.simulation,false);
    return Window{start:start,end:end,tick:tick,endTick:coordinate(end,rates.simulation,false),
        simulationTime:boundary(tick,rates.simulation),firstSample:coordinate(start,rates.audio,false),
        endSample:coordinate(end,rates.audio,false)};
}
fn select_cut(s:Search,cuts:List<u32>,frame:u32)->Search {
    let mid=quot_or(s.low+s.high,2,0);
    return if cuts.at_or(mid,0)<=frame {Search{..s,low:mid+1}} else {Search{..s,high:mid}};
}
pub fn cut(cuts:List<u32>,frame:u32)->u32 {
    let initial=Search{low:0,high:length(cuts)};
    let result=repeat_until(14,initial,fn(s)=>s.low>=s.high,fn(i)=>fn(s)=>select_cut(s,cuts,frame));
    return result.low;
}
