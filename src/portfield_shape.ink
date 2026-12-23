module StudioPortfieldShape;
import "geometry_profile.ink" as g;
import "js_math.ink" as m;
import "js_number.ink" as n;
fn angle(d:f64)->f64 {return n.remainder(d,360f64)*3.141592653589793f64/180f64;}
fn unit(t:f64)->f64 {return m.max(0f64,m.min(1f64,t));}
fn smooth(t:f64)->f64 {return t*t*(3f64-2f64*t);}
pub fn vertices(x:f64,y:f64,count:u32,r:f64,rotation:f64,inner:f64)->List<g.UV> {
    return g.indices(count).map(fn(i)=>vertex(x,y,count,r,rotation,inner,i));
}
fn vertex(x:f64,y:f64,count:u32,r:f64,rotation:f64,inner:f64,i:u32)->g.UV {
    let theta=angle(rotation-90f64)+6.283185307179586f64*f64_from_u32(i)/f64_from_u32(count);
    let size=if rem_or(i,2,0)==1 {inner} else {r};
    return g.uv(x+size*m.cos(theta),y+size*m.sin(theta));
}
pub fn edges(points:List<g.UV>,closed:Bool,stroke:Bool)->List<g.Edge> {
    var out:Buffer<g.Edge>=Buffer.empty();
    var valid:Bool=true;
    var i:u32=0;
    for e in g.ring(points) {
        i=i+1;
        if closed || i<length(points) {
            if stroke && e.squared<1e-16f64 {valid=false;}
            if e.squared>0f64 {out=out.push(e);}
        }
    }
    if !valid {return [];}
    return out.freeze();
}
pub fn rect(x:f64,y:f64,cx:f64,cy:f64,w:f64,h:f64,r:f64,rotation:f64)->f64 {
    let c=m.cos(angle(rotation));
    let s=m.sin(angle(rotation));
    let u=x-cx;
    let v=y-cy;
    let a=m.abs(c*u+s*v)-(w/2f64-r);
    let b=m.abs(c*v-s*u)-(h/2f64-r);
    return m.hypot(m.max(0f64,a),m.max(0f64,b))+m.min(0f64,m.max(a,b))-r;
}
pub fn circle(x:f64,y:f64,cx:f64,cy:f64,r:f64)->f64 {return m.hypot(x-cx,y-cy)-r;}
pub fn polygon(rows:List<g.Edge>,x:f64,y:f64)->f64 {return g.distance(rows,x,y,false);}
pub fn stroke(rows:List<g.Edge>,x:f64,y:f64,w:f64)->f64 {
    var best:f64=f64_from_bits(9218868437227405312);
    for e in rows {
        let a=x-e.a.x;
        let b=y-e.a.y;
        let t=unit((a*e.dx+b*e.dy)/e.squared);
        let dx=a-t*e.dx;
        let dy=b-t*e.dy;
        best=m.min(best,dx*dx+dy*dy);
    }
    return sqrt(best)-w/2f64;
}
fn address(x:f64,mode:u32)->f64 {
    if mode==0 {return unit(x);}
    if mode==1 {return x-floor(x);}
    return 1f64-m.abs((x-2f64*floor(x/2f64))-1f64);
}
pub fn linear(x:f64,y:f64,u:f64,v:f64,dx:f64,dy:f64,squared:f64,mode:u32)->f64 {
    return address(((x-u)*dx+(y-v)*dy)/squared,mode);
}
pub fn radial(d:f64,r:f64,inner:f64,mode:u32)->f64 {return address(1f64+d/(r-inner),mode);}
pub fn spot(d:f64,r:f64,core:f64,soft:Bool)->f64 {
    let t=unit(-d/(r-core));
    return if soft {smooth(t)} else {t};
}
record Part {op:u32,d:f64,}
pub fn combine(parts:List<Part>)->f64 {
    var d:f64=f64_from_bits(9218868437227405312);
    for p in parts {
        d=if p.op==0 {m.min(d,p.d)} else {m.max(d,if p.op==1 {-p.d} else {p.d})};
    }
    return d;
}
pub fn bevel(d:f64,w:f64,h:f64,mode:u32,side:u32)->f64 {
    let a=if side==1 {0f64} else {w};
    let b=if side==0 {0f64} else {w};
    let t=unit((b-d)/(a+b));
    return h*(if mode==0 {t} else {if mode==1 {sqrt(t*(2f64-t))} else {smooth(t)}});
}
