module StudioLensHeadless;
import "js_math.ink" as m;
import "rig.ink" as r;
import "js_number.ink" as n;

pub fn graphBudget(w:f64,h:f64)->Bool {
    return w>0f64 && h>0f64 && w<=2048f64 && h<=2048f64 && w*h<=1048576f64;
}
pub fn addDepth(channels:List<u32>)->Bool {
    var need:Bool=false;
    var present:Bool=false;
    for tag in channels {
        if tag==1 {present=true;}
        if tag==2 {need=true;}
    }
    return need && !present;
}
pub fn selected(mask:List<Bool>)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for yes in mask {
        if yes {out=out.push(i);}
        i=i+1;
    }
    return out.freeze();
}
pub fn project(p:r.Point,axes:r.Matrix,offset:r.Point,w:f64,h:f64,focal:f64,ortho:Bool,near:f64,far:f64)->List<f64> {
    let v=r.add(r.apply(axes,p),offset);
    let depth= -v.z;
    if depth<near || depth>far {return [];}
    let scale=if ortho {focal} else {focal/depth};
    return [n.round(w*0.5f64+scale*v.x),n.round(h*0.5f64-scale*v.y)];
}
pub fn cross(cx:f64,cy:f64,w:f64,h:f64)->List<f64> {
    if cx<0f64 || cx>=w || cy<0f64 || cy>=h {return [];}
    var out:Buffer<f64>=Buffer.empty();
    for i in 0..11 {
        let step=f64_from_u32(i)-5f64;
        for axis in 0..2 {
            let x=if axis==0 {cx+step} else {cx};
            let y=if axis==0 {cy} else {cy+step};
            if x>=0f64 && x<w && y>=0f64 && y<h {
                out=out.push((y*w+x)*3f64);
                out=out.push(if i>3 && i<7 {1f64} else {0f64});
            }
        }
    }
    return out.freeze();
}

pub fn shotBudget(w:f64,h:f64,count:f64)->Bool {
    return w>=8f64 && h>=8f64 && w*h<=100000f64 && count>=2f64 && count<=96f64 && count*w*h<=1200000f64;
}
pub fn flip(p:u32,w:u32,h:u32)->u32 {return p+(h-1)*w-2*n.uint32(f64_from_u32(p)/f64_from_u32(w))*w;}
pub fn luminance(rgb:r.Point)->f64 {return r.dot(r.point(0.2126f64,0.7152f64,0.0722f64),rgb);}
pub fn exclude(lock:f64,glass:f64,overlay:Bool,protectedPixel:f64,finite:Bool,coverage:f64,emission:r.Point)->f64 {
    if lock!=0f64 {return lock;}
    if glass>0.015f64 || overlay {return 1f64;}
    if protectedPixel!=0f64 {return protectedPixel;}
    return if (finite && coverage<0.6f64) || m.max(emission.x,m.max(emission.y,emission.z))>0.04f64 {1f64} else {0f64};
}
pub fn facing(aim:r.Point,direction:r.Point)->f64 {return r.dot(aim,direction);}
pub fn key(level:f64,visibility:f64)->f64 {return m.min(1f64,level*visibility);}

pub fn frameBudget(start:f64,end:f64,warmup:f64,bindings:f64)->Bool {
    let duration=end-m.max(0f64,start-warmup);
    return duration<=3600f64 && bindings*duration<=200000f64;
}
record Window {frames:f64,size:f64,sourceEnd:f64,present:f64,lo:f64,hi:f64,offset:f64,}
pub fn window(first:f64,last:f64,start:f64,length:f64,channels:f64)->Window {
    let sourceEnd=start+length/channels;
    let a=m.max(first,start);
    let b=m.min(last,sourceEnd);
    return Window {frames:last-first,size:(last-first)*channels,sourceEnd:sourceEnd,present:m.max(0f64,b-a),
        lo:(a-start)*channels,hi:(b-start)*channels,offset:(a-first)*channels};
}

pub fn traceBudget(w:f64,h:f64,samples:f64,frames:f64)->Bool {
    return w>=8f64 && w<=512f64 && h>=8f64 && h<=512f64 && samples>=4f64 && samples<=256f64 &&
        (n.uint32(samples)&1)==0 && frames>=1f64 && frames<=96f64 && w*h*samples*frames<=12000000f64;
}
pub fn tangent(t:f64,ortho:Bool,dist:f64)->f64 {return t*(if ortho {dist} else {1f64});}
