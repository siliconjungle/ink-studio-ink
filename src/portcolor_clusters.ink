module StudioClusterTracking;
import "js_math.ink" as m;
import "js_number.ink" as n;

fn sq(x:f64)->f64 {return x*x;}
fn byte(x:u32,shift:u32)->f64 {return f64_from_u32(wrapping_shr(x,shift)&255);}
pub fn support(a:u32,b:u32,vote:f64)->f64 {
    let red=sq(byte(a,16)-byte(b,16));
    let green=sq(byte(a,8)-byte(b,8));
    let blue=sq(byte(a,0)-byte(b,0));
    let distance=(red*0.30f64+green*0.55f64+blue*0.15f64)/65025f64;
    return vote/(1f64+3f64*distance);
}
pub fn wins(value:f64,best:f64,size:u32,old_size:u32,id:u32,other:u32)->Bool {
    return value>best||(value==best&&(size>old_size||(size==old_size&&id<other)));
}
pub fn border(p:f64,w:f64,count:f64)->Bool {
    return n.remainder(p,w)==0f64||n.remainder(p,w)==w-1f64||p<w||p>=count-w;
}
pub fn emissive(r:f64,g:f64,b:f64)->Bool {return m.max(r,m.max(g,b))>0.12f64;}
pub fn connected(hits:u32,overlap:f64,area:u32,prior:u32)->Bool {
    let small=if area<prior {area} else {prior};
    return f64_from_u32(hits)>=overlap*f64_from_u32(small);
}
pub fn reproject(x:f64,y:f64,a:f64,b:f64,z:f64,px:f64,py:f64,pz:f64,max_motion:f64)->List<f64> {
    let scale=pz/z;
    let u=px+(x+0.5f64-a)*scale;
    let v=py+(y+0.5f64-b)*scale;
    if m.hypot(u-x-0.5f64,v-y-0.5f64)>max_motion||!is_finite(scale)||scale<0.5f64||scale>2f64 {return [];}
    return [floor(u),floor(v)];
}
pub fn occluded(a:f64,b:f64)->Bool {return m.abs(a-b)>0.12f64*m.min(a,b);}
pub fn age(previous:u32)->u32 {return if previous<60 {previous+1} else {60};}
pub fn donor(count:u32,support:u32,color:u32,best:u32)->Bool {
    return count>support||(count==support&&color<best);
}
pub fn extent(cells:List<u32>,width:u32,previous:List<f64>)->List<f64> {
    var x0:f64=previous.at_or(0,1048576f64);
    var y0:f64=previous.at_or(1,1048576f64);
    var x1:f64=previous.at_or(2,0f64);
    var y1:f64=previous.at_or(3,0f64);
    var sx:f64=previous.at_or(4,0f64);
    var sy:f64=previous.at_or(5,0f64);
    for p in cells {
        let x=n.remainder(f64_from_u32(p),f64_from_u32(width));
        let y=floor(f64_from_u32(p)/f64_from_u32(width));
        x0=m.min(x0,x);x1=m.max(x1,x);
        y0=m.min(y0,y);y1=m.max(y1,y);
        sx=sx+x+0.5f64;sy=sy+y+0.5f64;
    }
    return [x0,y0,x1,y1,sx,sy];
}
pub fn measure(x0:f64,y0:f64,x1:f64,y1:f64,sx:f64,sy:f64,area:f64)->List<f64> {
    return [x0,y0,x1-x0+1f64,y1-y0+1f64,sx/area,sy/area];
}

// The spatial and temporal passes both grow four-connected sets in
// left/right/top/bottom order. Each iteration either scans one seed or
// consumes one queue entry, so twice the pixel count bounds the traversal.
record Flood {
    labels:Buffer<u32>, queue:Buffer<u32>, starts:Buffer<u32>,
    scan:u32,head:u32,tail:u32,label:u32,
}
record Components { labels:List<u32>, cells:List<u32>, starts:List<u32>, }
fn flood_step(state:Flood,slots:List<u32>,colors:List<u32>,width:u32)->Flood {
    let empty=state.head==state.tail;
    let p=if empty {state.scan} else {state.queue.at_or(state.head,0)};
    let slot=slots.at_or(p,0);
    let color=colors.at_or(p,0);
    let col=n.remainder(f64_from_u32(p),f64_from_u32(width));
    let ncols=f64_from_u32(width);
    var labels:Buffer<u32>=state.labels;
    var queue:Buffer<u32>=state.queue;
    var starts:Buffer<u32>=state.starts;
    var tail:u32=state.tail;
    var label:u32=state.label;
    if empty {
        if slot!=0&&labels.at_or(p,0)==0 {
            label=label+1;
            labels=labels.set(p,label);
            starts=starts.push(tail);
            queue=queue.push(p);
            tail=tail+1;
        }
    } else {
        for d in 0..4 {
            let valid=if d==0 {col>0f64} else {if d==1 {col+1f64<ncols} else {if d==2 {p>=width} else {p+width<length(slots)}}};
            if valid {
                let q=if d==0 {p-1} else {if d==1 {p+1} else {if d==2 {p-width} else {p+width}}};
                if labels.at_or(q,0)==0&&slots.at_or(q,0)==slot&&colors.at_or(q,0)==color {
                    labels=labels.set(q,label);
                    queue=queue.push(q);
                    tail=tail+1;
                }
            }
        }
    }
    return Flood{labels:labels,queue:queue,starts:starts,scan:if empty {state.scan+1} else {state.scan},
        head:if empty {state.head} else {state.head+1},tail:tail,label:label};
}
pub fn components(slots:List<u32>,colors:List<u32>,width:u32)->Components {
    let size=length(slots);
    let initial=Flood{labels:buffer_fill(size,0),queue:Buffer.empty(),starts:Buffer.empty(),scan:0,head:0,tail:0,label:0};
    let result=repeat_until(size*2,initial,fn(s)=>s.scan==size&&s.head==s.tail,
        fn(i)=>fn(s)=>flood_step(s,slots,colors,width));
    let starts=result.starts.push(result.tail);
    return Components{labels:result.labels.freeze(),cells:result.queue.freeze(),starts:starts.freeze()};
}

// Handle identity comparisons stay at the JS boundary. History can only be
// reused for the same grid, policy, projection and nondecreasing clock.
pub fn reuse(reset:Bool,source:Bool,grid:Bool,policy:Bool,projection:Bool,last:f64,time:f64,
             projected:Bool,project:Bool)->Bool {
    return !reset&&source&&grid&&policy&&projection&&last<=time&&projected==project;
}
pub fn neighbors(p:u32,width:u32,size:u32)->List<u32> {
    let col=n.remainder(f64_from_u32(p),f64_from_u32(width));
    var out:Buffer<u32>=Buffer.empty();
    if col>0f64 {out=out.push(p-1);}
    if col+1f64<f64_from_u32(width) {out=out.push(p+1);}
    if p>=width {out=out.push(p-width);}
    if p+width<size {out=out.push(p+width);}
    return out.freeze();
}
pub fn track_events(parents:u32,children:u32)->List<String> {
    let arrival=if parents==0 {"appear"} else {if parents>1 {"merge"} else {""}};
    let departure=if children==0 {"disappear"} else {if children>1 {"split"} else {""}};
    return [arrival,departure];
}
pub fn retain(children:u32,misses:u32,hold:u32)->List<u32> {
    let count=if children==0 {misses+1} else {0};
    return [count,if count>0&&count<=hold {1} else {0}];
}
