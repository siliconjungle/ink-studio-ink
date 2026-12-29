module Studio.MediaGraphTime;
import "std:json" as j;
import "media_graph_records.ink" as v;
import "portauthor_document.ink" as d;
import "animation_events.ink" as chars;
import "animation_clock.ink" as time;
import "animation_timecode.ink" as tc;
import "js_math.ink" as math;

// Keep the exact coordinate separate from the printed seconds. Two
// authored rational positions can have the same nearest binary64 value.
fn digits(s:String,first:u32,end:u32,negative:Bool)->tc.Integer {
    var out:Buffer<u32>=Buffer.empty();
    var i:u32=end;
    var current:u32=0;
    var factor:u32=1;
    while i>first limit 340 {
        i=i-1;
        let c=chars.byte(s,i);
        if c!=46 {
            current=current+(c-48)*factor;
            factor=factor*10;
            if factor==10000 {
                out=out.push(current);
                current=0;
                factor=1;
            }
        }
    }
    if current>0 {out=out.push(current);}
    return tc.integer(tc.trim(out.freeze()),negative);
}
fn part(token:String,separator:u32)->f64 {
    let sign=chars.byte(token,separator+1);
    let first=separator+choose(sign==45 || sign==43,2,1);
    let n=string_byte_len(token);
    var point:u32=0;
    var i:u32=first;
    while i<n limit 3 {
        point=point*10+chars.byte(token,i)-48;
        i=i+1;
    }
    return f64_from_u32(point)*choose(sign==45,-1f64,1f64);
}
fn billionths(scaled:f64,negative:Bool)->tc.Ratio {
    var n:f64=scaled;
    var q:f64=1e9f64;
    // The scale is 2^9 * 5^9. The numerator is a safe integer below 10^15.
    while floor(n/2f64)==n/2f64 && floor(q/2f64)==q/2f64 limit 9 {
        n=n/2f64;
        q=q/2f64;
    }
    while floor(n/5f64)==n/5f64 && floor(q/5f64)==q/5f64 limit 9 {
        n=n/5f64;
        q=q/5f64;
    }
    return tc.Ratio{n:time.digits(choose(negative,-n,n)),d:time.digits(q)};
}
pub fn number(x:f64)->tc.Ratio {
    if !is_finite(x) || tc.safe_index(x) {return time.read(x);}
    // Below a million seconds, distinct billionths are farther apart than
    // one binary64 rounding interval. If this decimal grid round-trips,
    // reduction gives the same rational as the shortest printed decimal.
    if math.abs(x)<1e6f64 {
        let scaled=floor(math.abs(x)*1e9f64+0.5f64);
        if scaled/1e9f64==math.abs(x) {return billionths(scaled,x<0f64);}
    }
    let token=d.token(x);
    let n=string_byte_len(token);
    let separator=string_find(token,"e",0).fold(fn(i)=>i,fn(u)=>n);
    let dot=string_find(token,".",0).fold(fn(i)=>i,fn(u)=>separator);
    let decimals=if dot<separator {separator-dot-1} else {0};
    let power=part(token,separator)-f64_from_u32(decimals);
    let units=digits(token,choose(x<0f64,1,0),separator,x<0f64);
    return tc.decimal(units,v.natural(math.abs(power)),power<0f64);
}
fn validDecimal(s:String,denominator:Bool)->Bool {
    let n=string_byte_len(s);
    let first:u32=choose(!denominator && chars.byte(s,0)==45,1,0);
    if n<=first || n>first+128 || (chars.byte(s,first)==48 && (denominator || n!=first+1)) {return false;}
    return repeat_until(n-first,true,fn(ok)=>!ok,fn(i)=>fn(ok)=>v.digit(chars.byte(s,first+i)));
}
fn integer(s:String)->tc.Integer {
    let negative=chars.byte(s,0)==45;
    return digits(s,choose(negative,1,0),string_byte_len(s),negative);
}
fn invalid()->String {return "Expected finite seconds or an integer numerator and positive denominator";}
pub fn read(raw:j.Json)->Result<tc.Ratio,String> {
    if is_finite(d.number(raw)) {return Ok(number(d.number(raw)));}
    if !v.only(raw,["numerator","denominator"]) {return Err(invalid());}
    let n=v.value(raw,"numerator");
    let q=v.value(raw,"denominator");
    if tc.safe_index(n) && tc.safe_index(q) && q>=1f64 {return Ok(tc.div(time.read(n),time.read(q)));}
    let a=d.text(raw,"numerator");
    let b=d.text(raw,"denominator");
    if !validDecimal(a,false) || !validDecimal(b,true) {return Err(invalid());}
    return Ok(tc.reduce(tc.Ratio{n:integer(a),d:integer(b)}));
}
fn chunk(word:u32,pad:Bool)->String {
    let token=v.token(f64_from_u32(word));
    if !pad {return token;}
    return string_concat(["","000","00","0",""].at_or(string_byte_len(token),""),token);
}
pub fn integerText(x:tc.Integer)->String {
    let n=length(x.digits);
    if n==0 {return "0";}
    var out:String=if x.negative {"-"} else {""};
    var i:u32=n;
    for word in x.digits {
        i=i-1;
        out=string_concat(out,chunk(x.digits.at_or(i,0),i+1<n));
    }
    return out;
}
pub fn scalar(n:tc.Integer)->f64 {
    if length(n.digits)<4 {return time.scalar(n);}
    return f64_from_decimal(integerText(n)).fold(fn(x)=>x,fn(e)=>choose(n.negative,-math.infinity(),math.infinity()));
}
record Scaled {mantissa:f64,shift:f64,}
fn shiftDown(n:List<u32>,factor:u32)->List<u32> {
    var i:u32=length(n);
    var carry:u32=0;
    var out:Buffer<u32>=buffer_fill(length(n),0);
    for word in n {
        i=i-1;
        let value=carry*10000+n.at_or(i,0);
        out=out.set(i,quot_or(value,factor,0));
        carry=rem_or(value,factor,0);
    }
    return tc.trim(out.freeze());
}
// T.seconds keeps the high 55 bits when the portable Number form would
// overflow, notably the expanded denominator of a subnormal decimal.
fn scaled(x:tc.Integer)->Scaled {
    var n:List<u32>=x.digits;
    var shift:f64=0f64;
    let bound=time.digits(36028797018963968f64).digits;
    while !tc.less(n,bound) limit 4096 {
        let many=length(n)>6;
        n=shiftDown(n,choose(many,8192,2));
        shift=shift+choose(many,13f64,1f64);
    }
    return Scaled{mantissa:time.scalar(tc.integer(n,x.negative)),shift:shift};
}
pub fn seconds(x:tc.Ratio)->f64 {
    let n=scalar(x.n);
    let q=scalar(x.d);
    if is_finite(n) && is_finite(q) {return n/q;}
    let a=scaled(x.n);
    let b=scaled(x.d);
    return tc.seconds(a.mantissa,b.mantissa,a.shift-b.shift);
}
pub fn pack(point:tc.Ratio)->Result<j.Json,String> {
    let n=scalar(point.n);
    let q=scalar(point.d);
    if tc.safe_index(n) && tc.safe_index(q) {
        return Ok(j.object([v.num("numerator",n),v.num("denominator",q)]));
    }
    if length(point.n.digits)>32 || length(point.d.digits)>32 {return Err("Exact timecode exceeds its portable precision");}
    return Ok(j.object([v.str("numerator",integerText(point.n)),v.str("denominator",integerText(point.d))]));
}
record Runs {width:u32,indices:List<u32>,}
fn pass(points:List<tc.Ratio>,batch:Runs)->Runs {
    let n=length(points);
    let width=batch.width;
    let zero=time.read(0f64);
    var start:u32=0;
    var left:u32=0;
    var right:u32=width;
    var out:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for point in points {
        if i>=start+2*width {start=i;left=start;right=start+width;}
        let a=batch.indices.at_or(left,n);
        let b=batch.indices.at_or(right,n);
        if left>=start+width || (right<start+2*width && right<n &&
            tc.compare(points.at_or(b,zero),points.at_or(a,zero))<0f64) {
            out=out.push(b);
            right=right+1;
        } else {
            out=out.push(a);
            left=left+1;
        }
        i=i+1;
    }
    return Runs{width:2*width,indices:out.freeze()};
}
pub fn order(points:List<tc.Ratio>)->List<u32> {
    let indices=points.map_indexed(fn(i)=>fn(p)=>i);
    var sorted:Bool=true;
    var previous:tc.Ratio=time.read(0f64);
    var seen:Bool=false;
    for point in points {
        sorted=sorted && (!seen || tc.compare(previous,point)<=0f64);
        seen=true;
        previous=point;
    }
    if sorted {return indices;}
    let start=Runs{width:1,indices:indices};
    return repeat_until(32,start,fn(s)=>s.width>=length(points),fn(i)=>fn(s)=>pass(points,s)).indices;
}
