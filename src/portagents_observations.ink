module StudioObservations;
import "portagents_contract.ink" as c;
import "portagents_boundary.ink" as boundary;
import "js_math.ink" as m;

pub fn id(name:String)->Bool {return c.identifier(name,false);}
pub fn tick(value:f64,max:f64)->Bool {return c.integer(value,0f64,max);}
fn uint(value:f64)->u32 {return u32_from_f64(value).fold(fn(n)=>n,fn(u)=>0);}
fn indices(n:u32)->List<u32> {return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(unused)=>i);}
pub fn schedule(from:f64,to:f64,every:f64,max:f64)->List<f64> {
    if !tick(from,max)||!tick(to,max)||from>to||!c.integer(every,1f64,9007199254740991f64) {return [];}
    let size=1f64-floor((from-to)/every);
    if size>100000f64 {return [];}
    return indices(uint(size)).map(fn(i)=>if f64_from_u32(i)+1f64==size {to} else {from+f64_from_u32(i)*every});
}
pub fn distinct(values:List<f64>,max:f64)->List<u32> {
    var keys:Buffer<u32>=Buffer.empty();
    var valid:Bool=true;
    for t in values {
        if !tick(t,max) {valid=false;} else {keys=keys.push(uint(t));}
    }
    if !valid {return [];}
    var result:Buffer<u32>=Buffer.empty();
    var last:u32=4294967295;
    for key in keys.freeze().sort() {
        if key!=last {result=result.push(key);last=key;}
    }
    return result.freeze();
}
record Slot {tick:u32,index:u32,}
pub fn slots(rows:List<List<u32>>)->List<Slot> {
    var keys:Buffer<u64>=Buffer.empty();
    var index:u32=0;
    for row in rows {
        for t in row {keys=keys.push(wrapping_shl(word_widen_u32_to_u64(t),8)|word_widen_u32_to_u64(index));}
        index=index+1;
    }
    return keys.freeze().sort().map(fn(key)=>Slot{tick:word_narrow_u64_to_u32(wrapping_shr(key,8)),index:word_narrow_u64_to_u32(key&255)});
}
pub fn time(tick:f64,dt:f64)->f64 {return tick*dt;}
pub fn within(rows:u32,runs:u32,captures:u32)->Bool {
    return (f64_from_u32(rows)+f64_from_u32(captures))*f64_from_u32(runs)<=100000f64;
}
// The source iterates charCodeAt, so input is UTF-16 units, including
// both halves of each supplementary character in a parameter string.
pub fn sampleId(key:List<u32>)->String {
    var hash:u64=14695981039346656037;
    for unit in key {hash=(hash^word_widen_u32_to_u64(unit))*1099511628211;}
    var digits:String="";
    for i in indices(16) {
        let nibble=word_narrow_u64_to_u32(hash&15);
        let digit=string_slice("0123456789abcdef",nibble,nibble+1).fold(fn(d)=>d,fn(u)=>"");
        digits=string_concat(digit,digits);
        hash=wrapping_shr(hash,4);
    }
    return string_concat("sample-",digits);
}
pub fn compare(op:String,a:f64,b:f64,equal:Bool)->Bool {
    if op=="eq" {return equal;}
    if op=="ne" {return !equal;}
    if !is_finite(a)||!is_finite(b) {return false;}
    return (op=="lt"&&a<b)||(op=="lte"&&a<=b)||(op=="gt"&&a>b)||(op=="gte"&&a>=b);
}
pub fn axis(min:f64,max:f64,steps:u32)->List<f64> {
    let span=max-min;
    return indices(steps).map(fn(i)=>if i==steps-1 {max} else {min+span*(f64_from_u32(i)/f64_from_u32(steps-1))});
}
pub fn validRange(min:f64,max:f64)->Bool {return is_finite(max-min)&&max>min;}
pub fn attempts(n:f64)->f64 {return m.min(65536f64,m.max(256f64,n*96f64));}
pub fn draw(value:f64,size:u32,lo:f64,hi:f64)->f64 {
    if size>0 {return floor(value*f64_from_u32(size));}
    return lo+value*(hi-lo);
}
pub fn capacity(budget:f64,cases:f64,seeds:f64)->f64 {return floor(budget/(cases*seeds));}
pub fn runCount(rows:u32,cases:u32,seeds:u32)->u32 {return rows*cases*seeds;}
// Preserve the nested flatMap order with the final axis varying fastest.
pub fn grid(widths:List<u32>,limit:u32)->List<List<u32>> {
    var countRows:u32=1;
    for width in widths {
        if countRows<=limit {countRows=countRows*width;}
    }
    if countRows>limit {return [];}
    var gridRows:Buffer<List<u32>>=Buffer.empty();
    for i in indices(countRows) {
        var row:Buffer<u32>=Buffer.empty();
        var stride:u32=countRows;
        for width in widths {
            stride=uint(floor(f64_from_u32(stride)/f64_from_u32(width)));
            let digit=uint(floor(f64_from_u32(i)/f64_from_u32(stride)));
            row=row.push(rem_or(digit,width,0));
        }
        gridRows=gridRows.push(row.freeze());
    }
    return gridRows.freeze();
}
record Statistics {count:u32,min:f64,max:f64,mean:f64,}
pub fn summary(numbers:List<f64>)->Statistics {
    var low:f64=numbers.at_or(0,0f64);
    var high:f64=low;
    var total:f64=0f64;
    for value in numbers {
        low=m.min(low,value);
        high=m.max(high,value);
        total=total+value;
    }
    let n=f64_from_u32(length(numbers));
    var mean:f64=total/n;
    if !is_finite(total) {
        let magnitude=m.max(m.abs(low),m.abs(high));
        var scaled:f64=0f64;
        for value in numbers {scaled=scaled+value/magnitude;}
        mean=m.max(low,m.min(high,magnitude*(scaled/n)));
    }
    return Statistics{count:length(numbers),min:low,max:high,mean:mean};
}

// JS object key ordering is lexicographic by UTF-16 code unit. Merge
// adjacent runs of key indices to retain original property references.
fn before(a:List<u32>,b:List<u32>)->Bool {
    let n=if length(a)<length(b) {length(a)} else {length(b)};
    let zero:u32=0;
    let i=repeat_until(n,zero,fn(i)=>a.at_or(i,0)!=b.at_or(i,0),fn(j)=>fn(i)=>i+1);
    if i==n {return length(a)<=length(b);}
    return a.at_or(i,0)<b.at_or(i,0);
}
fn merge(keys:List<List<u32>>,a:List<u32>,b:List<u32>)->List<u32> {
    var left:u32=0;
    var right:u32=0;
    var result:Buffer<u32>=Buffer.empty();
    for i in indices(length(a)+length(b)) {
        let x=a.at_or(left,0);
        let y=b.at_or(right,0);
        if right>=length(b)||(left<length(a)&&before(keys.at_or(x,[]),keys.at_or(y,[]))) {
            result=result.push(x);left=left+1;
        } else {
            result=result.push(y);right=right+1;
        }
    }
    return result.freeze();
}
fn combine(keys:List<List<u32>>,runs:List<List<u32>>)->List<List<u32>> {
    var result:Buffer<List<u32>>=Buffer.empty();
    for i in indices(wrapping_shr(length(runs)+1,1)) {
        result=result.push(merge(keys,runs.at_or(i*2,[]),runs.at_or(i*2+1,[])));
    }
    return result.freeze();
}
pub fn order(keys:List<List<u32>>)->List<u32> {
    let initial=indices(length(keys)).map(fn(i)=>[i]);
    let result=repeat_until(32,initial,fn(runs)=>length(runs)<=1,fn(i)=>fn(runs)=>combine(keys,runs));
    return result.at_or(0,[]);
}

pub fn pointer(units:List<u32>)->boundary.Pointer {return boundary.pointer(units);}
pub fn safe(key:String)->Bool {return boundary.safe(key);}
pub fn sampleBudget(counts:List<u32>)->Bool {
    var total:u32=0;
    for n in counts {total=total+n;}
    return total<=100000;
}
pub fn queryValid(name:String,fieldSize:u32,hasArgs:Bool,argsOK:Bool)->Bool {
    return id(name)&&fieldSize>0&&(!hasArgs||argsOK);
}
pub fn logical(all:Bool,values:List<Bool>)->Bool {
    var output:Bool=all;
    for value in values {output=if all {output&&value} else {output||value};}
    return output;
}
pub fn branch(tick:f64,times:List<f64>)->u32 {
    var result:u32=0;
    var i:u32=0;
    for time in times {
        i=i+1;
        if time<=tick {result=i;}
    }
    return result;
}
pub fn eventFrom(tick:f64)->f64 {return tick+1f64;}
pub fn availability(allowed:Bool,selected:Bool,present:Bool)->String {
    if !allowed {return "query availability condition is false";}
    if selected&&!present {return "selected value is unavailable";}
    return "";
}
