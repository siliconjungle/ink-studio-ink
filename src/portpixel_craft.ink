module StudioPortPixelCraft;
import "portpixel_stairs.ink" as st;
import "portpixel_flood.ink" as f;
import "portpixel_raised.ink" as raised;
import "pixel_mask.ink" as mask;
import "js_math.ink" as m;
import "js_number.ink" as n;

record Input { rgb:List<u32>,background:List<u32>, }
pub fn image(slots:List<i32>,alpha:List<u32>,mixed:List<i32>,palette:List<u32>)->Input {
    var rgb:Buffer<u32>=Buffer.empty();
    var bg:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for slot in slots {
        let empty=slot<0 || alpha.at_or(i,255)==0;
        let override=mixed.at_or(i,-1);
        let color=if empty { 0 } else { if override>=0 { n.uint32(f64_from_i32(override)) } else {
            palette.at_or(n.uint32(f64_from_i32(slot)),0) }};
        rgb=rgb.push(wrapping_shr(color,16)&255).push(wrapping_shr(color,8)&255).push(color&255);
        bg=bg.push(if empty { 1 } else { 0 });
        i=i+1;
    }
    return Input{rgb:rgb.freeze(),background:bg.freeze()};
}
pub fn prepare(g:f.Grid,rgb:List<f64>,bg:List<u32>,key:f64,owners:List<u32>,craft:Bool)->st.Image {
    let ticks:Buffer<u32>=buffer_fill(g.w*g.h,0);
    var colors:Buffer<i32>=Buffer.empty();
    var light:Buffer<f64>=Buffer.empty();
    var flags:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for tick in ticks.freeze() {
        let r=rgb.at_or(i,0f64);
        let green=rgb.at_or(i+1,0f64);
        let b=rgb.at_or(i+2,0f64);
        let color=raised.colOf(r,green,b);
        let lum=raised.lumOf(r,green,b);
        colors=colors.push(n.int32(color));
        light=light.push(f64_from_f32(f32_from_f64(lum)));
        flags=flags.push(if color==key || lum<0.06f64 { 1 } else { 0 });
        i=i+3;
    }
    let background=if length(bg)>0 { bg } else { f.connected(g,flags.freeze(),[],"background",0f64).mask };
    return st.Image{w:g.w,h:g.h,colors:colors.freeze(),light:light.freeze(),bg:background,owners:owners,craft:craft};
}
fn at(s:st.Image,i:u32,x:i32,y:i32)->u32 {
    let u=f64_from_u32(rem_or(i,s.w,0))+f64_from_i32(x);
    let v=f64_from_u32(quot_or(i,s.w,0))+f64_from_i32(y);
    if u<0f64 || v<0f64 || u>=f64_from_u32(s.w) || v>=f64_from_u32(s.h) { return length(s.bg); }
    return n.uint32(v)*s.w+n.uint32(u);
}
fn paint(s:st.Image,i:u32)->Bool { return s.bg.at_or(i,1)==0; }
fn same(s:st.Image,i:u32,j:u32)->Bool {
    return j<length(s.bg) && (!s.craft || paint(s,j)) && s.colors.at_or(i,0)==s.colors.at_or(j,0);
}
fn alike(s:st.Image,i:u32,j:u32)->Bool { return same(s,i,j) && s.owners.at_or(i,0)==s.owners.at_or(j,0); }
fn bit(v:Bool)->u32 { return if v { 1 } else { 0 }; }
fn axis(k:u32)->i32 { return if k==0 { -1 } else { 1 }; }
fn block(s:st.Image,i:u32)->Bool {
    var hit:Bool=false;
    for k in 0..4 {
        let x=axis(k&1);
        let y=axis(wrapping_shr(k,1));
        if same(s,i,at(s,i,x,0)) && same(s,i,at(s,i,0,y)) && same(s,i,at(s,i,x,y)) { hit=true; }
    }
    return hit;
}
record Test { orphan:u32,dark:u32,support:u32, }
fn classify(s:st.Image,i:u32)->Test {
    if !paint(s,i) { return Test{orphan:0,dark:0,support:0}; }
    var any:Bool=false;
    var support:u32=0;
    var dark:Bool=true;
    var count:u32=0;
    for k in 0..9 {
        let x=n.int32(f64_from_u32(rem_or(k,3,0)))-1;
        let y=n.int32(f64_from_u32(quot_or(k,3,0)))-1;
        if k!=4 {
            let j=at(s,i,x,y);
            if same(s,i,j) {
                any=true;
                if (x==0 || y==0) && alike(s,i,j) && paint(s,j) { support=support+1; }
            } else { if paint(s,j) {
                count=count+1;
                if s.light.at_or(j,0f64)-s.light.at_or(i,0f64)<0.06f64 { dark=false; }
            }}
        }
    }
    return Test{orphan:bit(!any),dark:bit(dark && (s.craft || count>=2) && !block(s,i)),support:support};
}
fn corner(s:st.Image,line:List<u32>,i:u32,x:i32,y:i32)->Bool {
    let h=at(s,i,x,0);
    let v=at(s,i,0,y);
    if line.at_or(h,0)==0 || line.at_or(v,0)==0 || !same(s,i,h) || !same(s,i,v) { return false; }
    let a=line.at_or(at(s,i,2*x,-y),0)!=0;
    let b=line.at_or(at(s,i,-x,2*y),0)!=0;
    return (a || line.at_or(at(s,i,2*x,0),0)!=0) && (b || line.at_or(at(s,i,0,2*y),0)!=0) &&
        (!s.craft || a || b) && line.at_or(at(s,i,-x,0),0)==0 && line.at_or(at(s,i,0,-y),0)==0;
}
fn doubled(s:st.Image,line:List<u32>,i:u32)->u32 {
    if line.at_or(i,0)==0 { return 0; }
    return bit(corner(s,line,i,1,1) || corner(s,line,i,1,-1) || corner(s,line,i,-1,1) || corner(s,line,i,-1,-1));
}
fn band(s:st.Image,i:u32,x:i32,y:i32)->Bool {
    if !paint(s,i) { return false; }
    let a=at(s,i,-x,-y);
    let b=at(s,i,x,y);
    if !paint(s,a) || !paint(s,b) { return false; }
    let u=s.light.at_or(a,0f64);
    let v=s.light.at_or(i,0f64);
    let w=s.light.at_or(b,0f64);
    return (u<v && v<w) || (u>v && v>w);
}
fn strip(s:st.Image,i:u32,x:i32,y:i32)->Bool {
    if !band(s,i,x,y) { return false; }
    let a=band(s,at(s,i,y,x),x,y);
    let b=band(s,at(s,i,-y,-x),x,y);
    return (a && b) || (a && band(s,at(s,i,2*y,2*x),x,y)) || (b && band(s,at(s,i,-2*y,-2*x),x,y));
}
fn contact(s:st.Image,tests:List<Test>,i:u32,x:i32,y:i32)->Bool {
    let j=at(s,i,x,y);
    if tests.at_or(j,Test{support:0,orphan:0,dark:0}).support<2 { return false; }
    if x!=0 && y!=0 { return !paint(s,at(s,i,x,0)) && !paint(s,at(s,i,0,y)); }
    return !alike(s,i,j) && !(paint(s,at(s,i,-y,x)) && paint(s,at(s,j,-y,x))) &&
        !(paint(s,at(s,i,y,-x)) && paint(s,at(s,j,y,-x)));
}
fn tangent(s:st.Image,tests:List<Test>,i:u32,t:Test)->u32 {
    if t.support<2 { return 0; }
    return bit(contact(s,tests,i,1,0) || contact(s,tests,i,-1,0) || contact(s,tests,i,0,1) || contact(s,tests,i,0,-1) ||
        contact(s,tests,i,1,1) || contact(s,tests,i,-1,1) || contact(s,tests,i,1,-1) || contact(s,tests,i,-1,-1));
}
fn ratio(a:u32,b:u32)->f64 { return if b==0 { 0f64 } else { f64_from_u32(a)/f64_from_u32(b) }; }
fn population(values:List<u32>)->u32 { return foldl(values,0,fn(v)=>fn(total)=>total+v); }
record Findings { orphan:List<u32>,doubles:List<u32>,band:List<u32>,jaggy:List<u32>,tangent:List<u32>,hole:List<u32>, }
record Metrics { content:u32,orphans:f64,doubles:f64,jaggies:f64,banding:f64,noise:f64,colours:u32,mark:Findings, }
fn colours(s:st.Image)->u32 {
    var used:Map<i32,Bool>=Map.empty();
    var i:u32=0;
    for color in s.colors {
        if paint(s,i) { used=used.set(color,true); }
        i=i+1;
    }
    return length(used.keys());
}
pub fn metrics(s:st.Image)->Metrics {
    let g=f.Grid{w:s.w,h:s.h};
    let tests=s.bg.map_indexed(fn(i)=>fn(v)=>classify(s,i));
    let line=f.connected(g,tests.map(fn(t)=>t.dark),s.colors,"line",0f64);
    let content=s.bg.map(fn(v)=>bit(v==0));
    let noisy=f.connected(g,content,s.colors,"noise",0f64);
    let stairs=st.stairs(s);
    let count=population(content);
    let marks=Findings{orphan:tests.map(fn(t)=>t.orphan),doubles:s.bg.map_indexed(fn(i)=>fn(v)=>doubled(s,line.mask,i)),
        band:s.bg.map_indexed(fn(i)=>fn(v)=>bit(strip(s,i,1,0) || strip(s,i,0,1))),jaggy:stairs.mask,
        tangent:if s.craft { tests.map_indexed(fn(i)=>fn(t)=>tangent(s,tests,i,t)) } else { [] },
        hole:if s.craft { f.connected(g,s.bg,[],"pocket",9f64).mask } else { [] }};
    return Metrics{content:count,orphans:ratio(population(marks.orphan),count),doubles:ratio(population(marks.doubles),line.count),
        jaggies:ratio(stairs.jagged,stairs.steps),banding:ratio(population(marks.band),count),noise:ratio(noisy.count,count),colours:colours(s),mark:marks};
}
fn slope(s:st.Image,d:List<u32>,i:u32,x:i32,y:i32)->f64 {
    return f64_from_u32(d.at_or(at(s,i,-x,-y),0))-f64_from_u32(d.at_or(at(s,i,x,y),0));
}
record Bin { amount:f64,count:f64, }
fn bin()->Bin { return Bin{amount:0f64,count:0f64}; }
fn direction(s:st.Image,d:List<u32>,i:u32)->u32 {
    if d.at_or(i,0)>=4 { return 8; }
    if d.at_or(i,0)!=1 { return 9; }
    let x=slope(s,d,i,1,0);
    let y=slope(s,d,i,0,1);
    if x==0f64 && y==0f64 { return 9; }
    return n.uint32(n.round(m.atan2(y,x)/6.283185307179586f64*8f64)+8f64)&7;
}
fn contrast(bins:List<Bin>)->f64 {
    let mid=bins.at_or(8,bin());
    let avg=if mid.count>0f64 { mid.amount/mid.count } else { 0f64 };
    var low:f64=1e12f64;
    var high:f64=0f64;
    var count:u32=0;
    for i in 0..8 {
        let b=bins.at_or(i,bin());
        if b.count>4f64 {
            let delta=m.max(0f64,avg-b.amount/b.count);
            low=m.min(low,delta);
            high=m.max(high,delta);
            count=count+1;
        }
    }
    return if count>=4 && high>0.02f64 { low/high } else { 0f64 };
}
pub fn pillow(s:st.Image)->f64 {
    let g=mask.Grid{width:s.w,height:s.h};
    let words=repeat_until(length(s.bg),mask.blank(g),fn(out)=>false,fn(i)=>fn(out)=>
        if paint(s,i) { out } else { mask.mark(out,i) }).freeze();
    let d=mask.distances(g,words,false);
    var bins:Buffer<Bin>=buffer_fill(9,bin());
    var i:u32=0;
    for v in s.light {
        let k=direction(s,d,i);
        if k<9 {
            let b=bins.at_or(k,bin());
            bins=bins.set(k,Bin{amount:b.amount+v,count:b.count+1f64});
        }
        i=i+1;
    }
    return contrast(bins.freeze());
}
fn shade(v:f64)->u32 { return n.uint32(n.round(v*0.35f64))&255; }
pub fn lint_map(rgb:List<f64>,flags:List<List<u32>>,count:u32)->List<u32> {
    let colors:List<List<u32>>=[[255,156,68],[198,136,255],[255,136,156],[132,250,210],[110,172,255],
        [92,235,139],[40,220,230],[250,220,40],[240,60,220],[255,50,40]];
    let ticks:Buffer<u32>=buffer_fill(count,0);
    var out:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for tick in ticks.freeze() {
        var color:u32=10;
        for j in 0..10 {
            if flags.at_or(j,[]).at_or(i,0)!=0 { color=j; }
        }
        let c=colors.at_or(color,[]);
        for k in 0..3 { out=out.push(c.at_or(k,shade(rgb.at_or(i*3+k,0f64)))); }
        i=i+1;
    }
    return out.freeze();
}
