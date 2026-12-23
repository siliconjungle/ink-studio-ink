module StudioPortPixelProtect;
import "js_number.ink" as n;

pub fn coordinate(p:u32,width:u32)->List<u32> { return [rem_or(p,width,0),quot_or(p,width,0)]; }
pub fn indices(points:List<List<u32>>,width:u32)->List<u32> {
    return points.map(fn(xy)=>xy.at_or(1,0)*width+xy.at_or(0,0));
}
pub fn invalid(points:List<List<f64>>,width:f64,height:f64)->u32 {
    var seen:Map<u32,Bool>=Map.empty();
    var issue:u32=0;
    var i:u32=0;
    for xy in points {
        let x=xy.at_or(0,-1f64);
        let y=xy.at_or(1,-1f64);
        let p=n.uint32(y*width+x);
        if issue==0 {
            if !(x>=0f64 && x<width && y>=0f64 && y<height && floor(x)==x && floor(y)==y) {
                issue=i*2+1;
            } else { if seen.get_or(p,false) { issue=i*2+2; } }
        }
        seen=seen.set(p,true);
        i=i+1;
    }
    return issue;
}
record Range { frame:String,first:String,last:String, }
fn lookup(frames:List<String>,name:String)->f64 {
    var i:f64=0f64;
    var found:f64= -1f64;
    for frame in frames {
        if found<0f64 && frame==name { found=i; }
        i=i+1f64;
    }
    return found;
}
pub fn active(scopes:List<Range>,frames:List<String>,index:f64)->List<Bool> {
    let current=frames.at_or(n.uint32(index),"");
    return scopes.map(fn(s)=>if s.first!="" { index>=lookup(frames,s.first) && index<=lookup(frames,s.last) }
        else { s.frame=="" || (index>=0f64 && floor(index)==index && current==s.frame) });
}
pub fn at(pixels:List<List<u32>>,x:f64,y:f64)->Bool {
    return foldl(pixels,false,fn(p)=>fn(hit)=>hit || (f64_from_u32(p.at_or(0,0))==x && f64_from_u32(p.at_or(1,0))==y));
}
pub fn alpha(slot:f64,opacity:f64)->f64 { return if slot>=0f64 && n.truthy(opacity) { opacity } else { 0f64 }; }
pub fn same(a:f64,b:f64,swatch:Bool,color:Bool)->Bool { return a==b && (a==0f64 || (swatch && color)); }
pub fn status(selection:List<Bool>,hard:Bool,scope:String,frame:String)->u32 {
    let any=foldl(selection,false,fn(v)=>fn(acc)=>v || acc);
    if !any { return 0; }
    let all=foldl(selection,true,fn(v)=>fn(acc)=>v && acc);
    return if hard && scope!="" && scope==frame && all { 1 } else { 2 };
}
pub fn targets(values:List<List<u32>>,width:u32)->List<List<u32>> {
    var unique:Map<u32,Bool>=Map.empty();
    for row in values {
        for p in row { unique=unique.set(p,true); }
    }
    return unique.keys().sort().map(fn(p)=>coordinate(p,width));
}
record Check { source:u32,target:u32, }
record Move { checks:List<Check>,pixels:List<List<u32>>,discard:Bool, }
pub fn move(sources:List<u32>,groups:List<List<u32>>,width:u32)->Move {
    var checks:Buffer<Check>=Buffer.empty();
    var i:u32=0;
    var discard:Bool=false;
    for row in groups {
        if length(row)==0 { discard=true; }
        for target in row { checks=checks.push(Check{source:sources.at_or(i,0),target:target}); }
        i=i+1;
    }
    return Move{checks:checks.freeze(),pixels:targets(groups,width),discard:discard};
}
pub fn first_change(equal:List<Bool>)->u32 {
    return repeat_until(length(equal),0,fn(i)=>!equal.at_or(i,false),fn(j)=>fn(i)=>i+1);
}
record Source { source:u32,targets:List<u32>, }
record Collision { previous:u32,source:u32,target:u32, }
record Choices { samples:List<List<u32>>,checks:List<Collision>, }
pub fn choices(groups:List<Source>)->Choices {
    var samples:Buffer<List<u32>>=Buffer.empty();
    var checks:Buffer<Collision>=Buffer.empty();
    var previous:Map<u32,u32>=Map.empty();
    for row in groups {
        for p in row.targets {
            let prior=previous.get_or(p,4294967295);
            if prior!=4294967295 { checks=checks.push(Collision{previous:prior,source:row.source,target:p}); }
            samples=samples.push([p,row.source]);
            previous=previous.set(p,row.source);
        }
    }
    return Choices{samples:samples.freeze(),checks:checks.freeze()};
}
record Chain { head:Map<u32,u32>,next:List<u32>,dest:List<u32>, }
record Link { row:u32,targets:Buffer<u32>, }
fn reverse(points:List<u32>,sources:List<u32>,dest:List<u32>)->Chain {
    let count=length(sources);
    var head:Map<u32,u32>=Map.empty();
    for p in points { head=head.set(p,count); }
    var next:Buffer<u32>=buffer_fill(count,count);
    var i:u32=count;
    for tick in sources {
        i=i-1;
        let p=sources.at_or(i,4294967295);
        let prior=head.get_or(p,4294967295);
        if prior!=4294967295 {
            next=next.set(i,prior);
            head=head.set(p,i);
        }
    }
    return Chain{head:head,next:next.freeze(),dest:dest};
}
fn group(next:List<u32>,dest:List<u32>,first:u32)->List<u32> {
    let count=length(next);
    let start=Link{row:first,targets:Buffer.empty()};
    return repeat_until(count,start,fn(s)=>s.row>=count,fn(i)=>fn(s)=>
        Link{row:next.at_or(s.row,count),targets:s.targets.push(dest.at_or(s.row,s.row))}).targets.freeze();
}
pub fn carry(points:List<u32>,pairs:List<List<u32>>)->List<Source> {
    let table=reverse(points,pairs.map(fn(q)=>q.at_or(1,4294967295)),pairs.map(fn(q)=>q.at_or(0,0)));
    var out:Buffer<Source>=Buffer.empty();
    for p in table.head.keys() { out=out.push(Source{source:p,targets:group(table.next,table.dest,table.head.get_or(p,0))}); }
    return out.freeze();
}
record Transform { width:u32,w:f64,h:f64,ox:f64,oy:f64,sx:f64,sy:f64, }
fn fallback(t:Transform,p:u32,known:List<u32>)->List<u32> {
    if length(known)>0 { return known; }
    let x=floor((f64_from_u32(rem_or(p,t.width,0))+0.5f64-t.ox)/t.sx);
    let y=floor((f64_from_u32(quot_or(p,t.width,0))+0.5f64-t.oy)/t.sy);
    return if x>=0f64 && x<t.w && y>=0f64 && y<t.h { [n.uint32(y*t.w+x)] } else { [] };
}
pub fn remap(t:Transform,points:List<u32>,index:List<i32>)->List<Source> {
    let table=reverse(points,index.map(fn(v)=>n.uint32(f64_from_i32(v))),[]);
    var out:Buffer<Source>=Buffer.empty();
    for p in table.head.keys() { out=out.push(Source{source:p,targets:fallback(t,p,group(table.next,table.dest,table.head.get_or(p,0)))}); }
    return out.freeze();
}
