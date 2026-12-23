module StudioPortPixelBrush;
import "pixel_brush.ink" as b;
import "js_math.ink" as m;
import "js_number.ink" as n;

pub fn valid_slots(slots:List<i32>,count:u32,w:u32,h:u32)->Bool {
    if length(slots)!=w*h { return false; }
    var painted:Bool=false;
    var valid:Bool=true;
    for v in slots {
        if v>=0 { painted=true; }
        if v< -1 || f64_from_i32(v)>=f64_from_u32(count) { valid=false; }
    }
    return valid && painted;
}
fn brush(w:u32,h:u32,x:u32,y:u32,angle:f64,slots:List<i32>)->b.Brush {
    let settings=b.Settings{angle:angle,size:vec2(w,h),tint:None,dynamics:b.no_dynamics()};
    return b.Brush{width:w,height:h,anchor:vec2(x,y),slots:slots,palette:[],settings:settings};
}
record Plan { geometry:b.Geometry,bounds:b.Bounds,cost:u32, }
pub fn plan(w:u32,h:u32,x:u32,y:u32,angle:f64,sx:u32,sy:u32)->Plan {
    let raw=brush(w,h,x,y,angle,[]);
    let shape=b.geometry(raw,vec2(sx,sy));
    let turn=n.remainder(n.remainder(angle,360f64)+360f64,360f64);
    let radians=turn*3.141592653589793f64/180f64;
    let g=if n.remainder(turn,90f64)==0f64 { shape } else { b.Geometry{..shape,c:m.cos(radians),s:m.sin(radians)} };
    let bounds=b.bounds(g,raw);
    return Plan{geometry:g,bounds:bounds,cost:b.area(bounds)};
}
pub fn tip(w:u32,h:u32,slots:List<i32>,p:Plan)->List<List<i32>> {
    let t=b.Tip{size:vec2(w,h),bounds:p.bounds,geometry:p.geometry,cells:[]};
    let painted=b.raster_tip(brush(w,h,0,0,0f64,slots),t);
    return painted.cells.map(fn(d)=>[d.x,d.y,d.slot]);
}
record Retained { left:f64,top:f64,width:u32,height:u32,slots:List<i32>, }
pub fn retained(cells:List<List<i32>>)->Retained {
    var left:f64=2048f64;
    var top:f64=2048f64;
    var right:f64= -2048f64;
    var bottom:f64= -2048f64;
    for cell in cells {
        let x=f64_from_i32(cell.at_or(0,0));
        let y=f64_from_i32(cell.at_or(1,0));
        left=m.min(left,x);
        top=m.min(top,y);
        right=m.max(right,x);
        bottom=m.max(bottom,y);
    }
    let width=n.uint32(right-left+1f64);
    let height=n.uint32(bottom-top+1f64);
    var slots:Buffer<i32>=buffer_fill(width*height,-1);
    for c in cells {
        let u=n.uint32(f64_from_i32(c.at_or(0,0))-left);
        let v=n.uint32(f64_from_i32(c.at_or(1,0))-top);
        slots=slots.set(v*width+u,c.at_or(2,-1));
    }
    return Retained{left:left,top:top,width:width,height:height,slots:slots.freeze()};
}
pub fn address(w:f64,h:f64,x:f64,y:f64)->f64 {
    return if x>=0f64 && x<w && y>=0f64 && y<h && x==floor(x) && y==floor(y) { y*w+x } else { -1f64 };
}
pub fn slot_at(w:f64,h:f64,left:f64,top:f64,x:f64,y:f64)->f64 {
    return address(w,h,floor(x+0.5f64)-left,floor(y+0.5f64)-top);
}
pub fn place(w:f64,h:f64,x:f64,y:f64,dx:f64,dy:f64)->List<f64> {
    return [x+dx,y+dy,address(w,h,x+dx,y+dy)];
}
pub fn shade(mode:String,ramp:List<f64>,slot:f64,alpha:f64,value:f64)->f64 {
    if slot<0f64 { return -1f64; }
    if mode=="recolor" { return if alpha>0f64 { slot } else { -1f64 }; }
    if mode=="alpha" { return if alpha!=value { value } else { -1f64 }; }
    if alpha==0f64 { return -1f64; }
    var i:f64=0f64;
    var index:f64= -1f64;
    for color in ramp {
        if color==slot { index=i; }
        i=i+1f64;
    }
    if index<0f64 { return -1f64; }
    let next=ramp.at_or(n.uint32(m.max(0f64,m.min(i-1f64,index+value))),-1f64);
    return if next==slot { -1f64 } else { next };
}
