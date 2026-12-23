module StudioPortPixelScan;
import "js_math.ink" as m;
import "js_number.ink" as n;

record Key { row:f64,y:f64,dx:f64,scale:f64, }
record Point { x:f64,y:f64, }
record Wave { amplitude:f64,period:f64,phase:f64,step:Bool,cx:f64, }
record Address { y:f64,dx:f64,scale:f64, }
fn identity(y:f64)->Key { return Key{row:y,y:y,dx:0f64,scale:1f64}; }
pub fn key(row:f64,x:f64,y:f64,scale:f64)->Key { return Key{row:row,y:row+y,dx:x,scale:scale}; }
pub fn curve(keys:List<Key>,height:f64)->List<Key> {
    if length(keys)==0 { return [identity(0f64),identity(height)]; }
    let a=keys.at_or(0,identity(0f64));
    let b=keys.at_or(length(keys)-1,identity(height));
    var out:Buffer<Key>=Buffer.empty();
    var prev:f64=a.y-a.row;
    var valid:Bool=true;
    if a.row>0f64 { out=out.push(Key{..a,row:0f64,y:prev}); }
    for k in keys {
        if k.row>0f64 && k.y<=prev { valid=false; }
        prev=k.y;
        out=out.push(k);
    }
    if b.row<height {
        let end=b.y+height-b.row;
        if end<=prev { valid=false; }
        out=out.push(Key{..b,row:height,y:end});
    }
    return if valid { out.freeze() } else { [] };
}
fn segment(keys:List<Key>,inverse:Bool,y:f64)->u32 {
    var lo:u32=0;
    var hi:u32=length(keys)-1;
    for i in 0..13 {
        if hi-lo>1 {
            let mid=wrapping_shr(lo+hi,1);
            let k=keys.at_or(mid,identity(0f64));
            let value=if inverse { k.y } else { k.row };
            if value<=y { lo=mid; } else { hi=mid; }
        }
    }
    return lo;
}
pub fn wave(amplitude:f64,period:f64,phase:f64,rate:f64,time:f64,step:Bool,cx:f64)->Wave {
    return Wave{amplitude:amplitude,period:period,phase:n.remainder(phase+rate*time,1f64),step:step,cx:cx};
}
fn linear(a:Key,b:Key,y:f64)->f64 { return m.max(0f64,m.min(1f64,(y-a.row)/(b.row-a.row))); }
fn across(w:Wave,a:Key,b:Key,y:f64)->Address {
    let t=if w.step { if y>=b.row { 1f64 } else { 0f64 } } else { linear(a,b,y) };
    let dx=a.dx+(b.dx-a.dx)*t+w.amplitude*m.sin(6.283185307179586f64*(y/w.period+w.phase));
    return Address{y:y,dx:dx,scale:a.scale+(b.scale-a.scale)*t};
}
fn place(keys:List<Key>,w:Wave,x:f64,y:f64)->Point {
    let i=segment(keys,false,y);
    let a=keys.at_or(i,identity(0f64));
    let b=keys.at_or(i+1,identity(1f64));
    let t=linear(a,b,y);
    let row=across(w,a,b,y);
    return Point{x:w.cx+(x-w.cx)*row.scale+row.dx,y:y+(a.y-a.row)*(1f64-t)+(b.y-b.row)*t};
}
pub fn shift(keys:List<Key>,w:Wave,cy:f64,left:f64,top:f64,pin:Bool)->Point {
    let p=place(keys,w,w.cx,cy);
    return Point{x:left+(if pin { w.cx-p.x } else { 0f64 }),y:top+(if pin { cy-p.y } else { 0f64 })};
}
pub fn output(keys:List<Key>,w:Wave,s:Point,x:f64,y:f64)->List<f64> {
    let p=place(keys,w,x,y);
    return [p.x+s.x,p.y+s.y];
}
pub fn address(keys:List<Key>,w:Wave,s:Point,y:f64)->Address {
    let target=y+0.5f64-s.y;
    if target<keys.at_or(0,identity(0f64)).y || target>=keys.at_or(length(keys)-1,identity(0f64)).y {
        return Address{y:0f64,dx:0f64,scale:0f64};
    }
    let i=segment(keys,true,target);
    let a=keys.at_or(i,identity(0f64));
    let b=keys.at_or(i+1,identity(1f64));
    return across(w,a,b,a.row+(target-a.y)/(b.y-a.y)*(b.row-a.row));
}
fn append(data:Buffer<f64>,x:u32,a:Address,width:f64,height:f64,cx:f64,sx:f64)->Buffer<f64> {
    if a.scale==0f64 { return data.push(0f64).push(0f64).push(0f64); }
    let u=(cx+(f64_from_u32(x)+0.5f64-sx-cx-a.dx)/a.scale)/width;
    return data.push(u).push(a.y/height).push(1f64);
}
pub fn row(a:Address,count:u32,width:f64,height:f64,cx:f64,sx:f64)->List<f64> {
    let data:Buffer<f64>=Buffer.empty();
    return repeat_until(count,data,fn(b)=>false,fn(x)=>fn(b)=>append(b,x,a,width,height,cx,sx)).freeze();
}
pub fn source_pixel(u:f64,v:f64,coverage:f64,w:f64,h:f64)->f64 {
    let x=floor(u*w);
    let y=floor(v*h);
    if coverage==0f64 || x<0f64 || y<0f64 || x>=w || y>=h { return -1f64; }
    return y*w+x;
}
pub fn center(w:f64,h:f64)->List<f64> { return [w/2f64,h/2f64]; }
pub fn padded(w:f64,h:f64,left:f64,top:f64,right:f64,bottom:f64)->List<f64> {
    return [w+left+right,h+top+bottom];
}
