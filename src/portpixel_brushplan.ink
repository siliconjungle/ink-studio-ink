module StudioPortPixelBrushPlan;
import "js_number.ink" as n;
import "js_math.ink" as m;
import "pixel_drawing_grid.ink" as d;

record Selection { w:u32,h:u32,anchor:List<u32>,points:List<List<u32>>,duplicate:Bool, }
pub fn capture(w:u32,h:u32,rect:List<u32>,points:List<List<u32>>)->Selection {
    var left:u32=rect.at_or(0,w);
    var top:u32=rect.at_or(1,h);
    var right:u32=if length(rect)>0 { left+rect.at_or(2,0) } else { 0 };
    var bottom:u32=if length(rect)>0 { top+rect.at_or(3,0) } else { 0 };
    var selected:Map<u32,Bool>=Map.empty();
    var duplicate:Bool=false;
    for p in points {
        let x=p.at_or(0,0);
        let y=p.at_or(1,0);
        let i=y*w+x;
        if selected.get_or(i,false) { duplicate=true; }
        selected=selected.set(i,true);
        if x<left { left=x; }
        if x>=right { right=x+1; }
        if y<top { top=y; }
        if y>=bottom { bottom=y+1; }
    }
    return selection(w,left,top,right-left,bottom-top,length(rect)>0,selected,duplicate);
}
fn selection(w:u32,left:u32,top:u32,width:u32,height:u32,all:Bool,selected:Map<u32,Bool>,duplicate:Bool)->Selection {
    let ticks:Buffer<u32>=buffer_fill(width*height,0);
    var out:Buffer<List<u32>>=Buffer.empty();
    var i:u32=0;
    for tick in ticks.freeze() {
        let x=left+rem_or(i,width,0);
        let y=top+quot_or(i,width,0);
        out=out.push(if all || selected.get_or(y*w+x,false) { [x,y] } else { [] });
        i=i+1;
    }
    return Selection{w:width,h:height,anchor:[quot_or(width-1,2,0),quot_or(height-1,2,0)],points:out.freeze(),duplicate:duplicate};
}
record Palette { slots:List<u32>,indices:List<u32>, }
pub fn palette(keys:List<u32>)->Palette {
    var map:Map<u32,u32>=Map.empty();
    var indices:Buffer<u32>=Buffer.empty();
    var slots:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for key in keys {
        let id=map.get_or(key,0);
        if id==0 && key!=0 {
            indices=indices.push(i);
            map=map.set(key,indices.len());
            slots=slots.push(indices.len());
        } else { slots=slots.push(id); }
        i=i+1;
    }
    return Palette{indices:indices.freeze(),slots:slots.freeze()};
}
record Motion { x:f64,y:f64,time:f64,u:f64,v:f64,scale:f64, }
pub fn start()->Motion { return Motion{x:0f64,y:0f64,time: -1f64,u:0f64,v:0f64,scale:1f64}; }
pub fn mix(a:f64,b:f64,t:f64)->f64 { return a+(b-a)*t; }
pub fn motion(old:Motion,x:f64,y:f64,time:f64,pressure:f64,stabilize:f64,lo:f64,hi:f64,speed:f64,a:f64,b:f64)->Motion {
    let dt=time-old.time;
    let distance=if old.time<0f64 { 0f64 } else { m.hypot(x-old.x,y-old.y) };
    let v=if distance==0f64 || speed==0f64 { 0f64 } else { if dt==0f64 { 1f64 } else { m.min(1f64,distance*1000f64/dt/speed) }};
    let scale=mix(lo,hi,pressure)*mix(a,b,v);
    let follow=if old.time<0f64 || stabilize==0f64 { 1f64 } else { -m.expm1(-dt/stabilize) };
    return Motion{x:x,y:y,time:time,u:mix(old.u,x,follow),v:mix(old.v,y,follow),scale:scale};
}
fn clamp(x:f64,lo:f64,hi:f64)->f64 { return m.max(lo,m.min(hi,n.round(x))); }
pub fn fit(w:f64,h:f64,scale:f64)->List<f64> { return [clamp(w*scale,1f64,512f64),clamp(h*scale,1f64,512f64)]; }
pub fn quantize(w:f64,h:f64,x:f64,y:f64)->List<f64> { return [clamp(x,0f64,w-1f64),clamp(y,0f64,h-1f64)]; }
record Dab { x:i32,y:i32,size:List<f64>,key:u32, }
record Run { pen:d.Pen,dabs:Buffer<Dab>, }
record Path { anchor:d.Point,scale:f64,ready:Bool, }
record Extension { path:Path,dabs:List<Dab>, }
pub fn empty_path()->Path { return Path{anchor:d.absent(),scale:1f64,ready:false}; }
fn dab(point:d.Point,w:f64,h:f64,scale:f64)->Dab {
    let size=fit(w,h,scale);
    let key=n.uint32(size.at_or(0,0f64))*513+n.uint32(size.at_or(1,0f64));
    return Dab{x:point.x,y:point.y,size:size,key:key};
}
fn advance(run:Run,w:f64,h:f64,scale:f64)->Run {
    let pen=d.advance(run.pen);
    return Run{pen:pen,dabs:run.dabs.push(dab(pen.position,w,h,scale))};
}
pub fn extend(old:Path,x:i32,y:i32,scale:f64,w:f64,h:f64)->Extension {
    let at=d.Point{x:x,y:y};
    let count=if old.ready { d.steps(old.anchor,at) } else { 0 };
    let path=Path{anchor:at,scale:scale,ready:true};
    if count==0 { return Extension{path:path,dabs:[dab(at,w,h,scale)]}; }
    let initial=Run{pen:d.segment(old.anchor,at),dabs:Buffer.empty()};
    let out=repeat_until(count,initial,fn(run)=>false,fn(i)=>fn(run)=>
        advance(run,w,h,mix(old.scale,scale,f64_from_u32(i+1)/f64_from_u32(count))));
    return Extension{path:path,dabs:out.dabs.freeze()};
}
pub fn action(last:List<i32>,key:u32,next:Dab)->u32 {
    if key!=next.key { return 2; }
    return if length(last)==2 && last.at_or(0,0)==next.x && last.at_or(1,0)==next.y { 0 } else { 1 };
}
pub fn cacheable(count:u32,stored:u32)->Bool { return count<=4096 && stored<16; }
pub fn charge(cost:f64,work:f64,dynamic:Bool)->f64 {
    let total=cost+work+(if dynamic { 1f64 } else { 0f64 });
    return if total>8000000f64 { -1f64 } else { total };
}
