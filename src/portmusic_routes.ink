module StudioMusicRoutes;
import "portmusic_recall.ink" as memory;

// Lexicographic UTF-16 order. Reserve zero for an exhausted key.
fn digit(s:List<u32>,i:u32)->u64 {
    return if i>=length(s) {0} else {word_widen_u32_to_u64(s.at_or(i,0)+1)};
}
fn pass(keys:List<List<u32>>,col:u32,order:List<u32>)->List<u32> {
    let empty:List<u32>=[];
    let codes=order.map_indexed(fn(i)=>fn(j)=>wrapping_shl(digit(keys.at_or(j,empty),col),32) | word_widen_u32_to_u64(i));
    return codes.sort().map(fn(k)=>order.at_or(word_narrow_u64_to_u32(k),0));
}
pub fn canonical(keys:List<List<u32>>)->List<u32> {
    let start=keys.map_indexed(fn(i)=>fn(k)=>i);
    let zero:u32=0;
    let width=foldl(keys,zero,fn(k)=>fn(w)=>if length(k)>w {length(k)} else {w});
    return repeat_until(width,start,fn(s)=>false,fn(i)=>fn(s)=>pass(keys,width-i-1,s));
}
pub fn same(a:String,b:String)->Bool {return a==b;}
pub fn onset(hasStart:Bool)->u32 {return if hasStart {0} else {1};}
pub fn active(gain:f64,velocity:f64)->Bool {return gain>0f64 && velocity>0f64;}
pub fn audible(duration:f64)->Bool {return duration>0f64;}
pub fn sorted(times:List<f64>)->List<f64> {
    return memory.order(times).map(fn(i)=>times.at_or(i,0f64));
}
pub fn heard(times:List<f64>,start:f64,stop:f64)->Bool {
    let i=memory.lower(times,start);
    return i<length(times) && times.at_or(i,0f64)<stop-1e-8f64;
}
pub fn complete(at:f64,start:f64,stop:f64)->f64 {return at+stop-start;}
pub fn covers(time:f64,end:f64,start:f64,stop:f64,first:f64,last:f64)->Bool {
    return !(time>end+1e-8f64 || start>first+1e-8f64 || stop<last-1e-8f64);
}
record Counter {phrase:String,count:f64,}
pub fn increment(counts:List<Counter>,phrase:String)->List<Counter> {
    var out:Buffer<Counter>=Buffer.empty();
    var found:Bool=false;
    for row in counts {
        let equal=row.phrase==phrase;
        found=found || equal;
        out=out.push(if equal {Counter{phrase:phrase,count:row.count+1f64}} else {row});
    }
    if !found {out=out.push(Counter{phrase:phrase,count:1f64});}
    return out.freeze();
}
pub fn evict(live:Bool,size:u32)->Bool {return live && size==64;}
record Test {phrase:String,minimum:f64,maximum:f64,}
record Route {rule:String,via:List<String>,heard:List<Test>,}
fn suffix(route:List<String>,path:List<String>)->Bool {
    if length(route)>length(path) {return false;}
    let offset=length(path)-length(route);
    let flags=route.map_indexed(fn(i)=>fn(s)=>s==path.at_or(offset+i,""));
    return foldl(flags,true,fn(v)=>fn(ok)=>ok && v);
}
fn frequency(counts:List<Counter>,phrase:String)->f64 {
    return foldl(counts,0f64,fn(c)=>fn(n)=>if c.phrase==phrase {c.count} else {n});
}
fn matches(route:Route,path:List<String>,rule:String,counts:List<Counter>)->Bool {
    var ok:Bool=(route.rule=="" || route.rule==rule) && suffix(route.via,path);
    for test in route.heard {
        let n=frequency(counts,test.phrase);
        ok=ok && n>=test.minimum && n<=test.maximum;
    }
    return ok;
}
record Decision {index:u32,heard:List<Counter>,}
pub fn decide(rows:List<Route>,path:List<String>,rule:String,counts:List<Counter>)->Decision {
    let valid=rows.map(fn(r)=>matches(r,path,rule,counts));
    let zero:u32=0;
    let index=repeat_until(length(rows),zero,fn(i)=>valid.at_or(i,false),fn(k)=>fn(i)=>i+1);
    var out:Buffer<Counter>=Buffer.empty();
    for row in rows {
        for test in row.heard {
            out=out.push(Counter{phrase:test.phrase,count:frequency(counts,test.phrase)});
        }
    }
    return Decision{index:index,heard:out.freeze()};
}
