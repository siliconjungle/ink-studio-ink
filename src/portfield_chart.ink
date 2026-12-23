module StudioPortfieldChart;
import "js_math.ink" as m;
import "js_number.ink" as n;

record Pair {x:f64,y:f64,}
record Jet {u:f64,v:f64,a:f64,b:f64,c:f64,d:f64,tu:f64,tv:f64,}
fn pair(x:f64,y:f64)->Pair {return Pair{x:x,y:y};}
fn tau()->f64 {return 6.283185307179586f64;}
pub fn bound(x:f64,h:f64)->f64 {
    if is_nan(x) {return 0f64;}
    return m.max(-h,m.min(x,h));
}
pub fn coord(p:f64,o:f64,s:f64)->f64 {return (p-o)/s;}
pub fn world(u:f64,o:f64,s:f64)->f64 {return o+u*s;}
pub fn derivative(x:f64,s:f64,t:f64)->f64 {return x*s/t;}
pub fn radius(u:f64,v:f64)->f64 {return m.hypot(u,v);}
pub fn angle(u:f64,v:f64,cut:f64)->f64 {
    return cut+n.remainder(n.remainder(m.atan2(v,u)-cut,tau())+tau(),tau());
}
pub fn seam(theta:f64,cut:f64,eps:f64)->Bool {return m.min(theta-cut,cut+tau()-theta)<eps;}
pub fn jet(u:f64,v:f64,a:f64,b:f64,c:f64,d:f64)->Jet {
    return Jet{u:u,v:v,a:a,b:b,c:c,d:d,tu:0f64,tv:0f64};
}
fn analytic(u:f64,v:f64,a:f64,c:f64)->Jet {return jet(u,v,a,-c,c,a);}
pub fn compose(j:Jet,k:Jet)->Jet {
    return Jet{u:k.u,v:k.v,a:k.a*j.a+k.b*j.c,b:k.a*j.b+k.b*j.d,
        c:k.c*j.a+k.d*j.c,d:k.c*j.b+k.d*j.d,
        tu:k.a*j.tu+k.b*j.tv+k.tu,tv:k.c*j.tu+k.d*j.tv+k.tv};
}
pub fn affine(u:f64,v:f64,t:f64,sx:f64,sy:f64,ox:f64,oy:f64,vx:f64,vy:f64,spin:f64,rot:f64)->Jet {
    let theta=rot+spin*t;
    let c=m.cos(theta);
    let s=m.sin(theta);
    let x=u*sx;
    let y=v*sy;
    return Jet{u:c*x-s*y+ox+vx*t,v:s*x+c*y+oy+vy*t,a:c*sx,b:-s*sy,c:s*sx,d:c*sy,
        tu:-spin*(s*x+c*y)+vx,tv:spin*(c*x-s*y)+vy};
}
fn mul(a:Pair,b:Pair)->Pair {return pair(a.x*b.x-a.y*b.y,a.x*b.y+a.y*b.x);}
fn add(a:Pair,b:Pair)->Pair {return pair(a.x+b.x,a.y+b.y);}
fn div(a:Pair,b:Pair)->Pair {
    let r=b.x*b.x+b.y*b.y;
    return pair((a.x*b.x+a.y*b.y)/r,(a.y*b.x-a.x*b.y)/r);
}
pub fn determinant(a:Pair,b:Pair,c:Pair,d:Pair)->Pair {
    let p=mul(a,d);
    let q=mul(b,c);
    return pair(p.x-q.x,p.y-q.y);
}
pub fn denominator(u:f64,v:f64,c:Pair,d:Pair)->Pair {return add(mul(c,pair(u,v)),d);}
pub fn mobius(u:f64,v:f64,a:Pair,b:Pair,c:Pair,d:Pair,den:Pair)->Jet {
    let q=div(denominator(u,v,a,b),den);
    let g=div(determinant(a,b,c,d),mul(den,den));
    return analytic(q.x,q.y,g.x,g.y);
}
pub fn reciprocal(u:f64,v:f64)->Jet {
    let r=u*u+v*v;
    return analytic(u/r,-v/r,(v*v-u*u)/(r*r),2f64*u*v/(r*r));
}
pub fn power(r:f64,t:f64,k:f64)->Jet {
    let length=m.pow(r,k);
    let d=k*m.pow(r,k-1f64);
    return analytic(length*m.cos(k*t),length*m.sin(k*t),d*m.cos((k-1f64)*t),d*m.sin((k-1f64)*t));
}
pub fn exponential(u:f64,v:f64)->Jet {
    let e=m.exp(m.min(700f64,u));
    let x=e*m.cos(v);
    let y=e*m.sin(v);
    return analytic(x,y,x,y);
}
pub fn sine(u:f64,v:f64)->Jet {
    let s=m.sinh(bound(v,700f64));
    let c=m.cosh(bound(v,700f64));
    return analytic(m.sin(u)*c,m.cos(u)*s,m.cos(u)*c,-m.sin(u)*s);
}
pub fn polar(u:f64,v:f64,t:f64,r:f64,logarithmic:Bool)->Jet {
    let q=u*u+v*v;
    let d=if logarithmic {q} else {r};
    return jet(if logarithmic {m.log(r)} else {r},t,u/d,v/d,-v/q,u/q);
}
pub fn cartesian(u:f64,v:f64,logarithmic:Bool)->Jet {
    if logarithmic {return exponential(u,v);}
    let c=m.cos(v);
    let s=m.sin(v);
    return jet(u*c,u*s,c,-(u*s),s,u*c);
}
pub fn spiral(u:f64,v:f64,r:f64,k:f64)->Jet {
    let q=u*u+v*v;
    let t=k*m.log(r);
    let c=m.cos(t);
    let s=m.sin(t);
    let x=c*u-s*v;
    let y=s*u+c*v;
    return jet(x,y,c-k*y*u/q,-s-k*y*v/q,s+k*x*u/q,c+k*x*v/q);
}
record Wave {value:f64,du:f64,dv:f64,dt:f64,}
pub fn checker(u:f64,v:f64,f:f64,phase:f64,rate:f64,time:f64)->Wave {
    let p=phase+rate*time;
    let pi=tau()/2f64;
    let a=pi*(u*f+p);
    let b=pi*(v*f+p);
    let sa=m.sin(a);
    let sb=m.sin(b);
    let ca=m.cos(a);
    let cb=m.cos(b);
    return Wave{value:0.5f64+0.5f64*sa*sb,du:0.5f64*pi*f*ca*sb,dv:0.5f64*pi*f*sa*cb,dt:0.5f64*pi*rate*(ca*sb+sa*cb)};
}
pub fn bands(u:f64,v:f64,f:f64,phase:f64,rate:f64,time:f64,rings:Bool,angular:Bool)->Wave {
    let r=radius(u,v);
    let q=if angular {m.atan2(v,u)/tau()} else {if rings {r} else {u}};
    let den=tau()*r*r;
    let x=if angular {if r==0f64 {0f64} else {-v/den}} else {if rings {if r==0f64 {0f64} else {u/r}} else {1f64}};
    let y=if r==0f64 {0f64} else {if angular {u/den} else {if rings {v/r} else {0f64}}};
    let t=tau()*(q*f+(phase+rate*time));
    let d=0.5f64*tau()*m.cos(t);
    return Wave{value:0.5f64+0.5f64*m.sin(t),du:d*f*x,dv:d*f*y,dt:d*rate};
}
pub fn coverage(v:f64,t:f64,w:f64,invert:Bool)->Pair {
    let u=if w==0f64 {if v>=t {1f64} else {0f64}} else {m.max(0f64,m.min(1f64,(v-t)/w+0.5f64))};
    let a=if w==0f64 {u} else {u*u*(3f64-2f64*u)};
    let slope=if w==0f64 {0f64} else {6f64*u*(1f64-u)/w*(if invert {-1f64} else {1f64})};
    return pair(if invert {1f64-a} else {a},slope);
}
pub fn gradient(s:f64,x:f64,a:f64,y:f64,b:f64)->f64 {return s*(x*a+y*b);}
pub fn temporal(s:f64,t:f64,x:f64,a:f64,y:f64,b:f64)->f64 {return s*(t+x*a+y*b);}
pub fn edge(u:f64,v:f64)->Bool {return u<0f64 && m.abs(v)<=1e-6f64*radius(u,v);}
