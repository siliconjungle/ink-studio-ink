module StudioLensComposite;
import "portlens_inspect.ink" as inspect;
import "rig.ink" as r;
import "js_math.ink" as m;
import "js_number.ink" as n;

pub fn glyphs(atlas:List<f64>,width:u32,per:f64,indices:List<f64>)->List<List<f64>> {
    var out:Buffer<List<f64>>=Buffer.empty();
    for i in indices {
        let row=floor(i/per);
        let x=n.uint32((i-row*per)*6f64);
        let y=n.uint32(row*8f64);
        var bits:Buffer<f64>=Buffer.empty();
        for v in 0..8 {
            for u in 0..6 {bits=bits.push(atlas.at_or((y+v)*width+x+u,0f64));}
        }
        out=out.push(bits.freeze());
    }
    return out.freeze();
}
pub fn custom(rows:List<List<String>>)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for y in 0..8 {
        let row=rows.at_or(y,[]);
        for x in 0..6 {out=out.push(if row.at_or(x,"")=="#" {255f64} else {0f64});}
    }
    return out.freeze();
}
record Dimensions {w:f64,h:f64,}
pub fn size(w:f64,h:f64)->Dimensions {return Dimensions{w:ceil(w),h:ceil(h)};}
fn bit(lines:List<List<List<f64>>>,x:f64,y:f64,s:f64)->Bool {
    if x<4f64 || y<3f64 {return false;}
    let u=floor((x-4f64)/s);
    let v=floor((y-3f64)/s);
    let col=floor(u/6f64);
    let row=floor(v/9f64);
    let glyph=lines.at_or(n.uint32(row),[]).at_or(n.uint32(col),[]);
    return glyph.at_or(n.uint32((v-row*9f64)*6f64+u-col*6f64),0f64)!=0f64;
}
pub fn labels(lines:List<List<List<f64>>>,xAxis:List<f64>,yAxis:List<f64>,s:f64,rgb:r.Point)->List<f64> {
    let color=r.scale(rgb,255f64);
    var data:Buffer<f64>=Buffer.empty();
    for y in yAxis {
        for x in xAxis {
            if bit(lines,x,y,s) {
                data=data.push(n.round(color.x)).push(n.round(color.y)).push(n.round(color.z)).push(255f64);
            } else {data=data.push(8f64).push(17f64).push(24f64).push(215f64);}
        }
    }
    return data.freeze();
}
fn segment(x:f64,y:f64,ax:f64,ay:f64,bx:f64,by:f64)->f64 {
    let dx=bx-ax;
    let dy=by-ay;
    let size=dx*dx+dy*dy;
    let u=((x-ax)*dx+(y-ay)*dy)/(if size==0f64 {1f64} else {size});
    let t=m.max(0f64,m.min(1f64,u));
    return m.hypot_all([x-ax-t*dx,y-ay-t*dy]);
}
fn corner(x:f64,y:f64,a:f64,b:f64,w:f64,h:f64,d:f64)->Bool {
    return segment(x,y,a,b,a+w,b)<=d || segment(x,y,a,b,a,b+h)<=d;
}
fn border(x:f64,y:f64,b:inspect.Rect,d:f64)->Bool {
    let vertical=m.min(m.abs(x-b.x),m.abs(x-b.x-b.w))<=d && y>=b.y && y<=b.y+b.h;
    let horizontal=m.min(m.abs(y-b.y),m.abs(y-b.y-b.h))<=d && x>=b.x && x<=b.x+b.w;
    return vertical || horizontal;
}
record Item {box:inspect.Rect,label:inspect.Rect,pane:inspect.Rect,lens:Bool,ax:f64,ay:f64,width:f64,corner:f64,rgb:r.Point,}
fn cross(x:f64,y:f64,d:f64)->Bool {
    return (x<=d && y>=3f64 && y<=7f64) || (y<=d && x>=3f64 && x<=7f64);
}
fn ink(x:f64,y:f64,i:Item)->Bool {
    let b=i.box;
    let w=m.min(i.corner,b.w/2f64);
    let h=m.min(i.corner,b.h/2f64);
    let d=i.width/2f64;
    if corner(x,y,b.x,b.y,w,h,d) || corner(x,y,b.x+b.w,b.y,-w,h,d) {return true;}
    if corner(x,y,b.x,b.y+b.h,w,-h,d) || corner(x,y,b.x+b.w,b.y+b.h,-w,-h,d) {return true;}
    if cross(m.abs(x-i.ax),m.abs(y-i.ay),d) {return true;}
    if segment(x,y,b.x+b.w,b.y,i.label.x,i.label.y)<=d {return true;}
    return i.lens && border(x,y,i.pane,d);
}
fn inside(x:f64,y:f64,b:inspect.Rect)->Bool {return x>=b.x && y>=b.y && x<b.x+b.w && y<b.y+b.h;}
fn address(x:f64,start:f64,size:f64,from:f64,span:f64,limit:f64)->f64 {
    return m.max(0f64,m.min(limit-1f64,floor(from+((x-start)/size)*span)));
}
pub fn sample(xAxis:List<f64>,row:f64,pane:inspect.Rect,crop:inspect.Rect,w:f64,h:f64)->List<f64> {
    var ids:Buffer<f64>=Buffer.empty();
    let y=row+0.5f64;
    let sy=address(y,pane.y,pane.h,crop.y,crop.h,h);
    for col in xAxis {
        let x=col+0.5f64;
        let sx=address(x,pane.x,pane.w,crop.x,crop.w,w);
        ids=ids.push(if inside(x,y,pane) {sy*w+sx} else {-1f64});
    }
    return ids.freeze();
}
record Ripple {radius:f64,cell:f64,width:f64,chars:List<List<f64>>,time:f64,ring:f64,}
pub fn ring(time:f64,period:f64,speed:f64,radius:f64)->f64 {return m.min(radius,n.remainder(time,period)*speed);}
fn wave(x:f64,y:f64,item:Item,rip:Ripple)->f64 {
    let size=f64_from_u32(length(rip.chars));
    if size==0f64 {return 0f64;}
    let cell=rip.cell;
    let cx=floor(x/cell);
    let cy=floor(y/cell);
    let distance=m.hypot_all([(cx+0.5f64)*cell-item.ax,(cy+0.5f64)*cell-item.ay]);
    let amount=m.max(0f64,1f64-m.abs(distance-rip.ring)/rip.width)*(1f64-rip.ring/rip.radius);
    if !(amount>0f64) {return 0f64;}
    let index=n.remainder(n.remainder(cx*13f64+cy*7f64+floor(rip.time*7f64),size)+size,size);
    let bits=rip.chars.at_or(n.uint32(index),[]);
    let u=floor(n.remainder(x,cell)/cell*6f64);
    let v=floor(n.remainder(y,cell)/cell*8f64);
    return if bits.at_or(n.uint32(v*6f64+u),0f64)!=0f64 {amount} else {0f64};
}
record Pixel {rgb:r.Point,a:f64,}
fn channel(value:f64,below:f64,color:f64,a:f64,total:f64)->f64 {
    return if total==0f64 {value} else {n.round((value*below*(1f64-a)+color*a)/total)};
}
fn blend(p:Pixel,c:r.Point,a:f64)->Pixel {
    let below=p.a/255f64;
    let total=a+below*(1f64-a);
    let v=p.rgb;
    let rgb=r.point(channel(v.x,below,c.x,a,total),channel(v.y,below,c.y,a,total),channel(v.z,below,c.z,a,total));
    return Pixel{rgb:rgb,a:n.round(total*255f64)};
}
fn paint(p:Pixel,x:f64,y:f64,i:Item,rip:Ripple,label:List<f64>,amount:f64)->Pixel {
    let color=r.scale(i.rgb,255f64);
    let rate=wave(x,y,i,rip);
    var current:Pixel=p;
    if rate>0f64 {current=blend(current,color,rate*amount*0.65f64);}
    let u=x+0.5f64;
    let v=y+0.5f64;
    if ink(u,v,i) {current=blend(current,color,amount);}
    let b=i.label;
    if inside(u,v,b) {
        let q=n.uint32((floor(v-b.y)*ceil(b.w)+floor(u-b.x))*4f64);
        let tint=r.point(label.at_or(q,0f64),label.at_or(q+1,0f64),label.at_or(q+2,0f64));
        current=blend(current,tint,label.at_or(q+3,0f64)/255f64*amount);
    }
    return current;
}
record Input {base:Pixel,source:Pixel,}
pub fn compose(row:List<Input>,y:f64,i:Item,rip:Ripple,label:List<f64>,amount:f64)->List<Pixel> {
    var out:Buffer<Pixel>=Buffer.empty();
    var x:f64=0f64;
    for p in row {
        let source=p.source;
        let base=if source.a<0f64 {p.base} else {blend(p.base,source.rgb,amount*(source.a/255f64))};
        out=out.push(paint(base,x,y,i,rip,label,amount));
        x=x+1f64;
    }
    return out.freeze();
}
