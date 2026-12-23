module StudioPortPixelPaint;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "portpixel_raised.ink" as k;
import "pixel_drawing_grid.ink" as d;

pub fn dimensions(w:f64,h:f64,large:Bool)->Bool {
    let limit=if large { 8192f64 } else { 512f64 };
    return w>=1f64 && w<=limit && h>=1f64 && h<=limit && floor(w)==w && floor(h)==h &&
        (!large || w*h<=16777216f64);
}
record Axis { size:f64,wrap:Bool,mirror:f64,lo:f64,hi:f64, }
pub fn axis(size:f64,wrap:Bool,mirror:f64)->Axis {
    return Axis{size:size,wrap:wrap,mirror:mirror,lo:if wrap { -size } else { 0f64 },
        hi:if wrap { 2f64*size-1f64 } else { size-1f64 }};
}
pub fn contains(a:Axis,x:f64,fractional:Bool)->Bool {
    if fractional { return x>=a.lo-0.5f64 && x<=a.hi+0.5f64; }
    return floor(x)==x && x>=a.lo && x<=a.hi;
}
pub fn quantize(a:Axis,x:f64)->f64 { return m.max(a.lo,m.min(a.hi,n.round(x))); }
fn normalized(a:Axis,x:f64)->f64 {
    if a.wrap { return k.modulo(x,a.size); }
    return if x>=0f64 && x<a.size { x } else { -1f64 };
}
pub fn primary(x:Axis,y:Axis,u:f64,v:f64)->f64 {
    let a=normalized(x,u);
    let b=normalized(y,v);
    return if a<0f64 || b<0f64 { -1f64 } else { b*x.size+a };
}
pub fn oriented(x:Axis,y:Axis,u:f64,v:f64)->List<List<f64>> {
    let a=normalized(x,u);
    let b=normalized(y,v);
    let c=if x.mirror< -0.5f64 { -1f64 } else { normalized(x,2f64*x.mirror-u) };
    let e=if y.mirror< -0.5f64 { -1f64 } else { normalized(y,2f64*y.mirror-v) };
    var out:Buffer<List<f64>>=Buffer.empty();
    if a>=0f64 && b>=0f64 { out=out.push([b*x.size+a,1f64,1f64]); }
    if c>=0f64 && c!=a && b>=0f64 { out=out.push([b*x.size+c,-1f64,1f64]); }
    if a>=0f64 && e>=0f64 && e!=b { out=out.push([e*x.size+a,1f64,-1f64]); }
    if c>=0f64 && c!=a && e>=0f64 && e!=b { out=out.push([e*x.size+c,-1f64,-1f64]); }
    return out.freeze();
}
fn placements(a:Axis,lo:f64,hi:f64)->List<List<f64>> {
    let signs=if a.mirror< -0.5f64 { [1f64] } else { [1f64,-1f64] };
    var result:Buffer<List<f64>>=Buffer.empty();
    for sign in signs {
        let offset=if sign<0f64 { 2f64*a.mirror+1f64 } else { 0f64 };
        let near=offset+(if sign<0f64 { -hi } else { lo });
        let far=offset+(if sign<0f64 { -lo } else { hi });
        if a.wrap || !(far<=0f64 || near>=a.size) {
            let start=if a.wrap { ceil(-far/a.size) } else { 0f64 };
            let end=if a.wrap { floor((a.size-near)/a.size) } else { 0f64 };
            let count=n.uint32(m.max(0f64,end-start+1f64));
            result=repeat_until(count,result,fn(rows)=>false,fn(i)=>fn(rows)=>
                rows.push([sign,offset+(start+f64_from_u32(i))*a.size]));
        }
    }
    return result.freeze();
}
pub fn copies(x:Axis,y:Axis,l:f64,t:f64,r:f64,b:f64)->List<List<List<f64>>> {
    let rows=placements(y,t,b);
    var out:Buffer<List<List<f64>>>=Buffer.empty();
    for h in placements(x,l,r) {
        for v in rows { out=out.push([h,v]); }
    }
    return out.freeze();
}

record Stroke { pen:d.Pen,points:Buffer<List<f64>>, }
fn advance(state:Stroke)->Stroke {
    let next=d.advance(state.pen);
    return Stroke{pen:next,points:state.points.push([f64_from_i32(next.position.x),f64_from_i32(next.position.y)])};
}
record Segment { pen:d.Pen,points:List<List<f64>>,done:Bool, }
pub fn pen(x:i32,y:i32,u:i32,v:i32)->d.Pen {
    return d.segment(d.Point{x:x,y:y},d.Point{x:u,y:v});
}
pub fn segment(pen:d.Pen,u:i32,v:i32)->Segment {
    let dest=d.Point{x:u,y:v};
    let state=repeat_until(256,Stroke{pen:pen,points:Buffer.empty()},fn(s)=>s.pen.position==dest,fn(i)=>fn(s)=>advance(s));
    return Segment{pen:state.pen,points:state.points.freeze(),done:state.pen.position==dest};
}
pub fn emit_tip(previous:List<f64>,tip:List<f64>,next:List<f64>,perfect:Bool)->Bool {
    return !perfect || length(previous)==0 || !k.corner(previous,tip,next);
}
pub fn runs(width:f64,indices:List<f64>)->List<List<f64>> {
    var result:Buffer<List<f64>>=Buffer.empty();
    var row:f64=0f64;
    var start:f64=0f64;
    var count:f64=0f64;
    for p in indices {
        let x=n.remainder(p,width);
        let y=floor(p/width);
        if count>0f64 && row==y && start+count==x { count=count+1f64; }
        else {
            if count>0f64 { result=result.push([row,start,count]); }
            start=x; row=y; count=1f64;
        }
    }
    if count>0f64 { result=result.push([row,start,count]); }
    return result.freeze();
}
record Step { first:List<f64>,last:List<f64>,span:List<f64>, }
pub fn staircase(x:f64,y:f64,vertical:Bool,dx:f64,dy:f64,lengths:List<f64>)->List<Step> {
    var result:Buffer<Step>=Buffer.empty();
    var a:f64=x;
    var b:f64=y;
    for size in lengths {
        let w=if vertical { 1f64 } else { size };
        let h=if vertical { size } else { 1f64 };
        let u=a+dx*(w-1f64);
        let v=b+dy*(h-1f64);
        result=result.push(Step{first:[a,b],last:[u,v],span:[m.min(a,u),m.min(b,v),w,h]});
        a=u+dx; b=v+dy;
    }
    return result.freeze();
}

record Neighbor { key:f64,dx:f64,dy:f64, }
record Box { x:f64,y:f64,width:f64,height:f64, }
record Visit { seed:List<f64>,rect:Box, }
pub fn start(p:f64,width:f64)->Visit {
    let x=n.remainder(p,width);
    let y=floor(p/width);
    return Visit{seed:[x,y],rect:Box{x:x,y:y,width:1f64,height:1f64}};
}
pub fn index(x:f64,y:f64,width:f64)->f64 { return y*width+x; }
record Expansion { rect:Box,neighbors:List<Neighbor>, }
pub fn expand(p:f64,width:f64,height:f64,steps:List<List<f64>>,wrapX:Bool,wrapY:Bool,box:Box)->Expansion {
    let x=n.remainder(p,width);
    let y=floor(p/width);
    let l=m.min(x,box.x);
    let t=m.min(y,box.y);
    let rect=Box{x:l,y:t,width:m.max(box.x+box.width,x+1f64)-l,height:m.max(box.y+box.height,y+1f64)-t};
    var neighbors:Buffer<Neighbor>=Buffer.empty();
    for step in steps {
        let dx=step.at_or(0,0f64);
        let dy=step.at_or(1,0f64);
        let u=if wrapX { k.modulo(x+dx,width) } else { x+dx };
        let v=if wrapY { k.modulo(y+dy,height) } else { y+dy };
        if u>=0f64 && u<width && v>=0f64 && v<height {
            neighbors=neighbors.push(Neighbor{key:v*width+u,dx:dx,dy:dy});
        }
    }
    return Expansion{rect:rect,neighbors:neighbors.freeze()};
}
record Lift { x:f64,y:f64,windX:Bool,windY:Bool, }
pub fn lift(x:f64,y:f64,dx:f64,dy:f64,a:f64,b:f64)->Lift {
    return Lift{x:x+dx,y:y+dy,windX:a!=x+dx,windY:b!=y+dy};
}
pub fn filled(marks:List<u32>)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for value in marks { if value!=0 { out=out.push(i); } i=i+1; }
    return out.freeze();
}
