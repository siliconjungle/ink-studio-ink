module StudioComparison;
import "portworld_compare_math.ink" as f;
import "portworld_core.ink" as core;
import "portworld_state.ink" as state;
import "js_number.ink" as n;
import "js_math.ink" as m;

pub fn allowed(keys:List<String>,names:List<String>)->Bool {return core.allowed(keys,names);}
pub fn integer(v:f64,lo:f64,hi:f64)->Bool {return state.integer(v,lo,hi);}
pub fn bounded(v:f64,lo:f64,hi:f64)->Bool {return state.bounded(v,lo,hi);}
pub fn unit(v:f64)->Bool {return bounded(v,0f64,1f64);}
pub fn gain(v:f64)->Bool {return v>0f64&&v<=1000f64;}
pub fn valid_view(mode:String,axis:String,divider:f64)->Bool {
    return (mode=="swipe"||mode=="side-by-side"||mode=="difference")&&(axis=="x"||axis=="y")&&unit(divider);
}
fn digit(c:u32)->u32 {
    if c>=48&&c<=57 {return c-48;}
    if c>=65&&c<=70 {return c-55;}
    if c>=97&&c<=102 {return c-87;}
    return 256;
}
fn byte(value:String,i:u32)->u32 {
    return string_byte_at(value,i).fold(fn(x)=>x,fn(unit)=>0);
}
pub fn color(value:String)->List<f64> {
    if string_byte_len(value)!=7||byte(value,0)!=35 {return [];}
    var out:Buffer<f64>=Buffer.empty();
    var ok:Bool=true;
    for index in 0..3 {
        let i=1+index*2;
        let a=digit(byte(value,i));
        let b=digit(byte(value,i+1));
        ok=ok&&a<16&&b<16;
        out=out.push(f64_from_u32(16*a+b)/255f64);
    }
    return if ok {out.freeze()} else {[]};
}
record Dimensions {width:f64,height:f64,gutter:f64,}
pub fn dimensions(w:f64,h:f64,both:Bool)->Dimensions {
    let width=if both {floor(w/2f64)} else {w};
    return Dimensions{width:width,height:h,gutter:if both {w-2f64*width} else {0f64}};
}
record Playback {time:f64,playing:Bool,}
pub fn normalize(time:f64,start:f64,end:f64,playing:Bool,looping:Bool)->Playback {
    return Playback{time:m.min(end,m.max(start,time)),playing:playing&&(looping||time<end)};
}
pub fn advance(time:f64,start:f64,end:f64,elapsed:f64,looping:Bool)->f64 {
    let next=time+elapsed;
    let width=end-start;
    if looping&&next>=end {return start+n.remainder(n.remainder(time-start,width)+n.remainder(elapsed,width),width);}
    return m.min(next,end);
}
pub fn elapsed(seconds:f64,rate:f64)->f64 {return seconds*rate;}
pub fn lookup()->List<f64> {
    var table:Buffer<f64>=Buffer.empty();
    for i in 0..256 {table=table.push(f.decode(f64_from_u32(i)/255f64));}
    return table.freeze();
}
record Frame {pixels:List<u32>,alpha:List<u32>,stride:u32,}
record Paint {channel:u32,gain:f64,deadband:f64,opacity:f64,context:f64,cool:List<f64>,warm:List<f64>,}
fn coverage(src:Frame,i:u32)->f64 {
    let a=if src.stride==4 {src.pixels.at_or(i*4+3,255)} else {src.alpha.at_or(i,255)};
    return f64_from_u32(a)/255f64;
}
fn metric(src:Frame,i:u32,c:u32,table:List<f64>)->f64 {
    let at=i*src.stride;
    let rgb=src.pixels;
    let value=if c==0 {
        f.luma(table.at_or(rgb.at_or(at,0),0f64),table.at_or(rgb.at_or(at+1,0),0f64),table.at_or(rgb.at_or(at+2,0),0f64))
    } else {table.at_or(rgb.at_or(at+c-1,0),0f64)};
    return coverage(src,i)*value;
}
pub fn measure(a:Frame,b:Frame,c:u32,table:List<f64>)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    var at:u32=0;
    var j:u32=0;
    for value in a.pixels {
        if at==j {
            out=out.push(metric(b,i,c,table)-metric(a,i,c,table));
            i=i+1;
            at=at+a.stride;
        }
        j=j+1;
    }
    return out.freeze();
}
fn sample(src:Frame,i:u32)->f64 {return f64_from_u32(src.pixels.at_or(i,0));}
pub fn difference(a:Frame,b:Frame,paint:Paint,table:List<f64>)->List<f64> {
    let deltas=measure(a,b,paint.channel,table);
    var out:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for delta in deltas {
        let at=i*a.stride;
        let base=f.luma(sample(a,at)/255f64,sample(a,at+1)/255f64,sample(a,at+2)/255f64)*coverage(a,i)*paint.context;
        let ink=if delta<0f64 {paint.cool} else {paint.warm};
        let strength=f.strength(delta,paint.deadband,paint.gain,paint.opacity);
        for c in ink {out=out.push(f.blend(base,c,strength));}
        i=i+1;
    }
    return out.freeze();
}
pub fn output_width(width:u32,mode:String)->u32 {
    return if mode=="side-by-side" {2*width} else {width};
}
record Tile {offset:u32,count:u32,left:u32,right:u32,axis:f64,size:f64,}
pub fn tile(w:u32,h:u32,x:u32,y:u32,width:u32,limit:u32,horizontal:Bool)->Tile {
    let start=(y*width+x)*3;
    return Tile{offset:y*w+x,count:if w-x<limit {w-x} else {limit},left:start,right:start+3*w,
        axis:f64_from_u32(if horizontal {x} else {y}),size:f64_from_u32(if horizontal {w} else {h})};
}
pub fn paint_row(src:Frame)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    var channel:u32=0;
    var pixel:u32=0;
    var alpha:f64=0f64;
    for value in src.pixels {
        if channel==0 {alpha=coverage(src,pixel);}
        if channel<3 {out=out.push(n.round(f64_from_u32(value)*alpha));}
        channel=channel+1;
        if channel==src.stride {channel=0;pixel=pixel+1;}
    }
    return out.freeze();
}
pub fn swipe(a:Frame,b:Frame,divider:f64,offset:f64,size:f64,horizontal:Bool)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    var at:u32=0;
    var j:u32=0;
    for value in a.pixels {
        if at==j {
            let pos=if horizontal {offset+f64_from_u32(i)} else {offset};
            let src=if (pos+0.5f64)/size<divider {a} else {b};
            let index=i*src.stride;
            let alpha=coverage(src,i);
            for c in 0..3 {out=out.push(n.round(sample(src,index+c)*alpha));}
            i=i+1;
            at=at+a.stride;
        }
        j=j+1;
    }
    return out.freeze();
}

pub fn near(a:f64,b:f64)->Bool {return f.near(a,b,1e-8f64);}
pub fn sample_index(quotient:f64,negative:Bool,remainder:Bool)->f64 {
    return if negative&&remainder {quotient-1f64} else {quotient};
}
pub fn valid_index(index:f64)->Bool {return integer(index,-9007199254740991f64,9007199254740991f64);}
pub fn visible(gain:f64,layer:f64,track:f64)->Bool {return gain>0f64&&layer>0f64&&track>0f64;}
pub fn attack_end(to:f64,start:f64,duration:f64,at:f64)->f64 {return m.min(to,start+duration-at);}
record Search {lo:u32,hi:u32,}
fn narrow(bounds:Search,times:List<f64>,first:f64)->Search {
    let mid=u32_from_f64(floor((f64_from_u32(bounds.lo)+f64_from_u32(bounds.hi))/2f64)).fold(fn(x)=>x,fn(unit)=>0);
    return if times.at_or(mid,0f64)<first-1e-8f64 {Search{lo:mid+1,hi:bounds.hi}} else {Search{lo:bounds.lo,hi:mid}};
}
pub fn first_note(times:List<f64>,first:f64)->u32 {
    let bounds=repeat_until(32,Search{lo:0,hi:length(times)},fn(b)=>b.lo>=b.hi,fn(i)=>fn(b)=>narrow(b,times,first));
    return bounds.lo;
}
pub fn attack(times:List<f64>,start:f64,end:f64,at:f64,previous:f64)->f64 {
    let t=times.at_or(first_note(times,start),m.infinity());
    return if t<end-1e-8f64 {m.min(previous,at+m.max(0f64,t-start))} else {previous};
}
record Window {at:f64,first:f64,last:f64,begin:f64,stop:f64,}
pub fn window(frames:f64,index:f64,rate:f64)->Window {
    let at=m.min(frames,index);
    let radius=f.radius(rate);
    let bound=f.bound(rate);
    return Window{at:at,first:m.max(0f64,at-radius),last:m.min(frames,at+radius),
        begin:m.max(0f64,at-bound),stop:m.min(frames,at+bound)};
}
record Energy {peak:f64,clipped:u32,left:f64,right:f64,}
pub fn energy(prev:Energy,offset:f64,at:f64,samples:List<f64>)->Energy {
    var peak:f64=prev.peak;
    var count:u32=prev.clipped;
    var left:f64=prev.left;
    var right:f64=prev.right;
    var index:u32=0;
    var channel:Bool=false;
    var frame:f64=offset;
    for v in samples {
        if !channel {
            let other=samples.at_or(index+1,0f64);
            let p=f.power(v,other);
            let amplitude=f.magnitude(v,other);
            peak=m.max(peak,amplitude);
            if amplitude>1f64 {count=count+1;}
            if frame<at {left=left+p;} else {right=right+p;}
            frame=frame+1f64;
        }
        channel=!channel;
        index=index+1;
    }
    return Energy{peak:peak,clipped:count,left:left,right:right};
}
record Silence {pre:f64,post:f64,}
pub fn silence(prev:Silence,offset:f64,at:f64,peak:f64,samples:List<f64>)->Silence {
    let low=f.quiet(peak);
    var pre:f64=prev.pre;
    var post:f64=prev.post;
    var frame:f64=offset;
    var index:u32=0;
    var channel:Bool=false;
    for v in samples {
        if !channel {
            let quiet=f.magnitude(v,samples.at_or(index+1,0f64))<low;
            if frame<at {
                if !quiet {pre=frame+1f64;}
            } else {
                if quiet&&post==frame {post=post+1f64;}
            }
            frame=frame+1f64;
        }
        channel=!channel;
        index=index+1;
    }
    return Silence{pre:pre,post:post};
}
pub fn jump(l:f64,r:f64,l0:f64,r0:f64)->f64 {return f.magnitude(l-l0,r-r0);}
pub fn decibels(power:f64,span:f64)->f64 {
    let ratio=power/m.max(1f64,span);
    return if ratio>1e-12f64 {10f64*m.log10(ratio)} else {-m.infinity()};
}
pub fn duration(start:f64,stop:f64,rate:f64)->f64 {return (stop-start)/rate;}
record Level {loudness:f64,peak:f64,measured:Bool,}
pub fn aim(levels:List<Level>,target:f64,ceiling:f64)->f64 {
    var goal:f64=target;
    for level in levels {
        if level.measured&&n.truthy(level.peak) {goal=m.min(goal,level.loudness+ceiling-20f64*m.log10(level.peak));}
    }
    return goal;
}
pub fn amplification(level:Level,goal:f64,ceiling:f64)->f64 {
    if !level.measured {return m.min(1f64,m.pow(10f64,ceiling/20f64)/m.max(level.peak,1e-12f64));}
    return m.pow(10f64,(goal-level.loudness)/20f64);
}
pub fn amplify(value:f64,scale:f64)->f64 {return value*scale;}
pub fn scaled(samples:List<f64>,scale:f64)->List<f64> {return samples.map(fn(x)=>x*scale);}

record Issue {kind:String,weight:f64,}
record Signals {clipped:Bool,jump:f64,peak:f64,quiet:f64,gap:f64,before:f64,after:f64,wait:f64,hook:Bool,holding:Bool,delta:f64,}
pub fn issues(kind:String,signal:Signals,radius:f64)->List<Issue> {
    var result:Buffer<Issue>=Buffer.empty();
    if signal.clipped {result=result.push(Issue{kind:"clipping",weight:5f64});}
    if signal.jump>0.095f64&&signal.jump>signal.peak*0.3f64 {
        result=result.push(Issue{kind:"waveform-step",weight:3f64});
    }
    if kind=="transition"||kind=="exit-splice"||kind=="loop" {
        if signal.quiet>0.1f64 {result=result.push(Issue{kind:"quiet-at-join",weight:m.min(5f64,signal.quiet*7f64)});}
        if signal.gap>0.035f64 {result=result.push(Issue{kind:"unfilled-segment-gap",weight:m.min(5f64,1f64+signal.gap*3f64)});}
        if m.abs(signal.before-signal.after)>8f64 {result=result.push(Issue{kind:"level-change",weight:2f64});}
        if kind=="exit-splice" {result=result.push(Issue{kind:"exit-source-jump",weight:2f64});}
    }
    if kind=="transition"&&signal.wait>0.6f64 {result=result.push(Issue{kind:"quantization-wait",weight:m.min(4f64,signal.wait)});}
    if kind=="cancelled-request" {result=result.push(Issue{kind:"reversed-before-boundary",weight:1f64});}
    if signal.hook {
        let strength=if signal.holding||m.abs(signal.delta)<radius/2f64 {4f64} else {2f64};
        result=result.push(Issue{kind:"hook-collision",weight:strength});
    }
    return result.freeze();
}
pub fn priority(weights:List<f64>)->f64 {
    var total:f64=0f64;
    for weight in weights {total=total+weight;}
    return total;
}

fn part_char(value:String,i:u32)->Bool {
    let c=byte(value,i);
    return c>=65&&c<=90||c>=97&&c<=122||i>0&&(c>=48&&c<=57||c==95||c==45);
}
pub fn part(value:String)->Bool {
    let size=string_byte_len(value);
    return core.safe_key(value)&&size<=48&&repeat_until(size,true,fn(ok)=>!ok,fn(i)=>fn(ok)=>part_char(value,i));
}
pub fn factor(value:String)->Bool {return core.identifier(value);}
pub fn factors(groups:List<u32>)->Bool {
    var ok:Bool=length(groups)<=64;
    var count:u32=0;
    for size in groups {
        count=count+size;
        ok=ok&&size>=1&&size<=8&&count<=64;
    }
    return ok;
}
pub fn parts(first:List<String>,second:List<String>)->List<String> {
    var out:Buffer<String>=buffer(first);
    for key in second {
        var seen:Bool=false;
        for prior in first {seen=seen||key==prior;}
        if !seen {out=out.push(key);}
    }
    return out.freeze();
}
record Stamp {time:f64,serial:f64,}
fn earlier(a:Stamp,b:Stamp)->Bool {
    return a.time<b.time||a.time==b.time&&a.serial<=b.serial;
}
// Stable merges by time and serial, bounded by the 4096-entry trace limit.
fn merge_pass(rows:List<Stamp>,order:List<u32>,span:u32)->List<u32> {
    let size=length(rows);
    let empty=Stamp{time:0f64,serial:0f64};
    var result:Buffer<u32>=Buffer.empty();
    var left:u32=0;
    var right:u32=span;
    var mid:u32=span;
    var end:u32=span*2;
    var cursor:u32=0;
    for index in order {
        let a=order.at_or(left,0);
        let b=order.at_or(right,0);
        if left<mid&&(right>=size||right==end||earlier(rows.at_or(a,empty),rows.at_or(b,empty))) {
            result=result.push(a);
            left=left+1;
        } else {
            result=result.push(b);
            right=right+1;
        }
        cursor=cursor+1;
        if cursor==end {
            left=end;
            right=end+span;
            mid=right;
            end=end+span*2;
        }
    }
    return result.freeze();
}
pub fn chronology(rows:List<Stamp>)->List<u32> {
    var order:List<u32>=rows.map_indexed(fn(i)=>fn(row)=>i);
    var span:u32=1;
    for pass in 0..12 {
        if span<length(rows) {order=merge_pass(rows,order,span);}
        span=span*2;
    }
    return order;
}
pub fn intent_time(t:f64,end:f64)->Bool {return t>=0f64&&t<end;}
pub fn expired(t:f64,end:f64)->Bool {return t>end+1e-8f64;}
pub fn changed(next:Bool,same:Bool,prior:f64,beat:f64)->Bool {
    return !next||!same||m.abs(prior-beat)>1e-8f64;
}
pub fn outcome(commit:Bool,when:f64,time:f64,end:f64)->String {
    if commit&&when<end {return "committed";}
    return if time<end {"cancelled"} else {"pending"};
}
pub fn later(a:f64,b:f64)->f64 {return m.max(a,b);}
pub fn budget(intents:u32,hits:u32,requests:u32)->Bool {return intents<=2048&&hits<=4096&&requests<4096;}
