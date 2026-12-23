module StudioPortfieldSurface;
import "rig.ink" as r;
import "js_math.ink" as m;
import "portfield_sample.ink" as s;
pub fn mul(a:r.Point,b:f64)->r.Point {return r.scale(a,b);}
pub fn add(a:r.Point,b:r.Point)->r.Point {return r.add(a,b);}
pub fn mad(a:r.Point,b:r.Point,k:f64)->r.Point {return r.add(a,r.scale(b,k));}
pub fn dot(a:r.Point,b:r.Point)->f64 {return r.dot(a,b);}
pub fn norm(p:r.Point,fallback:r.Point)->r.Point {
    if s.length3(p)>1e-9f64 {return s.unit(p);}
    return fallback;
}
pub fn tangent(axis:r.Point,n:r.Point)->r.Point {
    let y=r.point(0f64,1f64,0f64);
    let v=if m.abs(n.y)<0.9f64 {y} else {r.point(1f64,0f64,0f64)};
    return norm(mad(axis,n,-dot(axis,n)),norm(r.cross(v,n),y));
}
pub fn transport(axis:r.Point,a:r.Point,b:r.Point)->r.Point {
    let c=dot(a,b);
    if c< -0.9999f64 {return tangent(axis,b);}
    let turn=r.cross(a,b);
    let swing=r.cross(turn,axis);
    return tangent(mad(add(axis,swing),r.cross(turn,swing),1f64/(1f64+c)),b);
}
pub fn radius(d:f64,w:f64,u:f64,v:f64,a:f64,b:f64)->f64 {return m.max(d/w,m.hypot(u/a,v/b));}
pub fn opacity(rad:f64,alpha:f64)->f64 {
    let edge=m.exp(-4.5f64);
    return alpha*(m.exp(-0.5f64*rad*rad)-edge)/(1f64-edge);
}
pub fn tint(a:f64,x:f64,y:f64)->f64 {return a*x+(1f64-a)*y;}
pub fn distance(a:r.Point,b:r.Point)->f64 {let d=r.sub(a,b);return r.dot(d,d);}
pub fn eliminate(k:f64,rad:f64,p:f64)->f64 {return m.pow(1f64-sqrt(k)/rad,p);}
pub fn range(rad:f64,count:f64,n:f64,measure:f64,dimension:f64)->f64 {
    let d=1f64/dimension;
    return m.max(1e-8f64,if rad>0f64 {rad*m.pow(count/n,d)} else {2f64*m.pow(measure/n,d)});
}
pub fn subtract(a:f64,b:f64)->f64 {return m.max(0f64,a-b);}
pub fn passed(total:f64,cost:f64,limit:f64,seen:Bool,previous:f64)->f64 {
    let d=total+cost;
    return if d>=limit || (seen && previous<=d) {-1f64} else {d};
}
pub fn scale(x:f64,a:f64,k:f64)->f64 {return (x-a)/k;}
pub fn unscale(x:f64,a:f64,k:f64,b:f64)->f64 {return m.min(b,a+x*k);}
pub fn around(p:r.Point,low:f64,high:f64,radius:f64,dim:f64,fixed:Bool,key:u32,index:u32)->r.Point {
    let angle=6.283185307179586f64*s.random(key,index);
    let upper=2f64*(if fixed {radius} else {m.max(radius,low*m.pow(high/low,s.random(key,index+1)))});
    let j=index+(if fixed {1} else {2});
    let inner=m.pow(radius,dim);
    let reach=m.pow(inner+(m.pow(upper,dim)-inner)*s.random(key,j),1f64/dim);
    let axial=if dim==3f64 {2f64*s.random(key,j+1)-1f64} else {0f64};
    let ring=reach*sqrt(1f64-axial*axial);
    return r.point(p.x+m.cos(angle)*ring,p.y+m.sin(angle)*ring,p.z+axial*reach);
}
pub fn gap(a:r.Point,b:r.Point,x:f64,y:f64)->Bool {
    let g=m.max(x,y);
    return distance(a,b)<g*g;
}
