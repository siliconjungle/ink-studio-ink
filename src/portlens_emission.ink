module StudioLensEmission;
import "portlens_raised.ink" as raised;
import "rig.ink" as r;
import "geometry_math.ink" as g;
import "js_math.ink" as m;
import "js_number.ink" as n;

fn clamp(v:f64)->f64 {return m.max(0f64,m.min(1f64,v));}
pub fn decode(value:f64)->r.Point {
    return g.divide(r.point(n.right(value,16f64),n.bit_and(n.right(value,8f64),255f64),n.bit_and(value,255f64)),255f64);
}
pub fn emissive(flags:f64,muted:Bool)->Bool {return !muted && (n.uint32(n.round(flags)) & 32)!=0;}
pub fn core(rgb:r.Point,tint:r.Point,colored:Bool,strength:f64)->r.Point {
    let level=m.max(rgb.x,m.max(rgb.y,rgb.z))*strength;
    let v=if colored {r.scale(tint,level)} else {r.scale(rgb,strength)};
    return r.point(clamp(v.x),clamp(v.y),clamp(v.z));
}
record Source {at:r.Point,alpha:f64,}
record Spill {at:r.Point,points:List<r.Point>,active:Bool,}
pub fn spill(sources:List<Source>,offset:r.Point,points:List<r.Point>)->Spill {
    var total:r.Point=r.zero();
    var weight:f64=0f64;
    for source in sources {
        if source.alpha>0f64 && !(source.at.y< -30f64) {
            let amount=m.min(1f64,source.alpha);
            total=r.add(total,r.scale(source.at,amount));
            weight=weight+amount;
        }
    }
    if weight==0f64 {return Spill{at:offset,points:[],active:false};}
    let at=r.add(offset,g.divide(total,weight));
    var shifted:Buffer<r.Point>=Buffer.empty();
    for point in points {shifted=shifted.push(r.add(point,at));}
    return Spill{at:at,points:shifted.freeze(),active:true};
}
pub fn seed(x:f64,y:f64,w:f64,h:f64,cw:f64,ch:f64)->f64 {
    return floor((y+0.5f64)*ch/h)*cw+floor((x+0.5f64)*cw/w);
}
pub fn replace(coverage:f64,prior:f64,z:f64,old:f64)->Bool {return coverage>prior || coverage==prior && z<old;}
pub fn bounds(center:f64,radius:f64,scale:f64,size:f64)->r.Point {
    let lo=m.max(0f64,ceil((center-radius)/scale-0.5f64));
    let hi=m.min(size-1f64,floor((center+radius)/scale-0.5f64));
    return r.point(lo,hi,hi-lo+1f64);
}
pub fn coordinate(p:f64,scale:f64,count:f64)->r.Point {
    let t=m.max(0f64,m.min(count-1f64,(p+0.5f64)/scale-0.5f64));
    return r.point(floor(t),m.min(count-1f64,floor(t)+1f64),t-floor(t));
}
pub fn interpolate(a:f64,b:f64,c:f64,d:f64,x:f64,y:f64)->f64 {
    return ((1f64-x)*a+x*b)*(1f64-y)+((1f64-x)*c+x*d)*y;
}
record Halo {radius:f64,strength:f64,falloff:f64,}
pub fn score(dx:f64,dy:f64,coverage:f64,layer:Halo)->f64 {
    let d=m.hypot_all([dx,dy]);
    if d>layer.radius+0.35f64 {return 0f64;}
    return coverage*layer.strength*m.pow(1f64-d/(layer.radius+1f64),layer.falloff);
}
record Tap {index:f64,score:f64,}
pub fn row(x:f64,y:f64,dy:f64,w:f64,h:f64,coverage:f64,layer:Halo)->List<Tap> {
    let ty=y+dy;
    if ty<0f64 || ty>=h {return [];}
    var output:Buffer<Tap>=Buffer.empty();
    for i in 0..97 {
        let dx=f64_from_u32(i)-layer.radius;
        let tx=x+dx;
        if dx<=layer.radius && tx>=0f64 && tx<w {
            let gain=score(dx,dy,coverage,layer);
            if gain>0f64 {output=output.push(Tap{index:ty*w+tx,score:gain});}
        }
    }
    return output.freeze();
}
record Pixel {rgb:r.Point,alpha:f64,}
pub fn screen(rgb:r.Point,tint:r.Point,alpha:f64,gain:f64)->Pixel {
    let old=alpha/255f64;
    let red=raised.screen(raised.Shape_screen_0{original:rgb.x/255f64,oldAlpha:old,gain:gain,tint:tint.x});
    let green=raised.screen(raised.Shape_screen_0{original:rgb.y/255f64,oldAlpha:old,gain:gain,tint:tint.y});
    let blue=raised.screen(raised.Shape_screen_0{original:rgb.z/255f64,oldAlpha:old,gain:gain,tint:tint.z});
    return Pixel{rgb:r.point(red.value,green.value,blue.value),alpha:red.alpha};
}
