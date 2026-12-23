module StudioPortfieldMotion;
import "js_math.ink" as m;
import "js_number.ink" as n;
record Point {x:f64,y:f64,z:f64,}
fn point(x:f64,y:f64,z:f64)->Point {return Point{x:x,y:y,z:z};}
pub fn lorenz(x:f64,y:f64,z:f64,s:f64,r:f64,b:f64)->Point {
    return point(s*(y-x),x*(r-z)-y,x*y-b*z);
}
pub fn rossler(x:f64,y:f64,z:f64,a:f64,b:f64,c:f64)->Point {
    return point(-y-z,x+a*y,b+z*(x-c));
}
pub fn thomas(x:f64,y:f64,z:f64,b:f64)->Point {
    return point(m.sin(y)-b*x,m.sin(z)-b*y,m.sin(x)-b*z);
}
pub fn aizawa(x:f64,y:f64,z:f64,a:f64,b:f64,c:f64,d:f64,e:f64,f:f64)->Point {
    return point((z-b)*x-d*y,d*x+(z-b)*y,c+a*z-z*z*z/3f64-(x*x+y*y)*(1f64+e*z)+f*z*x*x*x);
}
pub fn clifford(x:f64,y:f64,a:f64,b:f64,c:f64,d:f64)->Point {
    return point(m.sin(a*y)+c*m.cos(a*x),m.sin(b*x)+d*m.cos(b*y),0f64);
}
pub fn deJong(x:f64,y:f64,a:f64,b:f64,c:f64,d:f64)->Point {
    return point(m.sin(a*y)-m.cos(b*x),m.sin(c*x)-m.cos(d*y),0f64);
}
pub fn mid(v:f64,k:f64,h:f64)->f64 {return v+k*h/2f64;}
pub fn endStage(v:f64,k:f64,h:f64)->f64 {return v+k*h;}
pub fn advance(v:f64,a:f64,b:f64,c:f64,d:f64,h:f64)->f64 {
    return v+(a+2f64*b+2f64*c+d)*h/6f64;
}
pub fn boundary(x:f64,lo:f64,hi:f64,clip:Bool)->f64 {
    if clip {return m.max(lo,m.min(hi,x));}
    let w=hi-lo;
    return lo+n.remainder(n.remainder(x-lo,w)+w,w);
}
pub fn pending(t:f64,h:f64)->f64 {return m.max(0f64,t-h);}
pub fn velocity(x:f64,p:f64,s:f64,g:f64)->f64 {return (x-p)*s*g;}
pub fn factor(xs:List<f64>,limit:f64)->f64 {
    let length=m.hypot_all(xs);
    return if length>limit {limit/length} else {1f64};
}
pub fn project(v:f64,p:f64,k:f64)->f64 {return p+v*k;}
pub fn product(v:f64,k:f64)->f64 {return v*k;}
pub fn jac(v:f64,id:f64,x:f64,y:f64,z:f64,row:f64,a:f64,b:f64,c:f64,limit:f64)->f64 {
    let q=0f64+x*x+y*y+z*z;
    let r=sqrt(q);
    if r<=limit {return v+id;}
    return id+limit/r*(v-row*(x*a+y*b+z*c)/q);
}
