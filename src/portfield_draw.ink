module StudioPortfieldDraw;
import "js_math.ink" as m;
import "js_number.ink" as n;

record Pair {x:f64,y:f64,}
fn pair(x:f64,y:f64)->Pair {return Pair{x:x,y:y};}
fn pi()->f64 {return 3.141592653589793f64;}
pub fn visits(total:f64,steps:f64,arc:Bool,curve:Bool)->f64 {
    return total+(if arc {steps*2f64} else {if curve {steps} else {1f64}});
}
pub fn point(x:f64,y:f64)->Bool {return m.abs(x)<=1e9f64 && m.abs(y)<=1e9f64;}
pub fn shift(x:f64,y:f64,dx:f64,dy:f64)->Pair {return pair(x+dx,y+dy);}
pub fn normal(x:f64,y:f64,u:f64,v:f64)->Pair {
    let dx=u-x;
    let dy=v-y;
    let r=m.hypot(dx,dy);
    if r<1e-8f64 {return pair(0f64,0f64);}
    return pair(-dy/r,dx/r);
}
record Join {lx:f64,ly:f64,rx:f64,ry:f64,}
pub fn join(x:f64,y:f64,a:Pair,b:Pair,w:f64,limit:f64)->Join {
    let u=a.x+b.x;
    let v=a.y+b.y;
    let r=m.hypot(u,v);
    let p=if r<1e-8f64 {b} else {pair(u/r,v/r)};
    let s=w/2f64/m.max(1f64/limit,p.x*b.x+p.y*b.y);
    return Join{lx:x+p.x*s,ly:y+p.y*s,rx:x-p.x*s,ry:y-p.y*s};
}
pub fn radius(w:f64,h:f64,r:f64)->f64 {return m.min(r,m.min(w/2f64,h/2f64));}
pub fn sides(w:f64,h:f64)->f64 {return m.min(128f64,m.max(24f64,ceil(pi()*sqrt(m.max(w,h)))));}
pub fn ellipse(x:f64,y:f64,w:f64,h:f64,i:f64,count:f64)->Pair {
    let a=i/count*pi()*2f64;
    return pair(x+w*(1f64+m.cos(a))/2f64,y+h*(1f64+m.sin(a))/2f64);
}
pub fn segments(r:f64)->f64 {return m.min(16f64,m.max(4f64,ceil(sqrt(r))));}
pub fn corner(x:f64,y:f64,r:f64,j:f64,i:f64,count:f64)->Pair {
    let a=(j-1f64+i/count)*pi()/2f64;
    return pair(x+r*m.cos(a),y+r*m.sin(a));
}
pub fn glyph(x:f64,y:f64,u:f64,v:f64,dx:f64,dy:f64,scale:f64,w:f64)->f64 {
    return ((y+v*scale+dy)*w+x+u*scale+dx)*4f64;
}
pub fn aligned(span:f64,w:f64,align:f64)->f64 {return floor((span-w)*align);}
pub fn jump(x:f64,cell:f64,adjust:f64)->f64 {return x+(cell+adjust);}
pub fn measure(p:f64,span:f64)->f64 {return p*span/100f64;}
pub fn start(p:f64,w:f64,a:f64,d:f64,size:f64,pivot:f64)->f64 {return p+w*a+d-size*pivot;}
pub fn pixels(a:f64,b:f64)->Pair {return pair(n.round(a),n.round(b)-n.round(a));}
pub fn ratio(w:f64,h:f64,sw:f64,sh:f64,contain:Bool)->f64 {
    return if contain {m.min(w/sw,h/sh)} else {m.max(w/sw,h/sh)};
}
pub fn scaled(size:f64,k:f64)->f64 {return m.max(1f64,n.round(size*k));}
pub fn align(span:f64,size:f64,k:f64)->f64 {return n.round((span-size)*k);}
pub fn clip(x:f64,w:f64,offset:f64,size:f64)->Pair {return pair(x+m.max(0f64,offset),m.min(w,size));}
pub fn neighbor(x:f64,y:f64,dx:f64,dy:f64,w:f64,h:f64)->f64 {
    let u=x+dx;
    let v=y+dy;
    if u<0f64 || v<0f64 || u>=w || v>=h {return -1f64;}
    return v*w+u;
}
pub fn match(a:f64,b:f64,t:f64)->Bool {return m.abs(a-b)<=t;}
pub fn selected(a:f64,b:f64,invert:Bool)->Bool {return (a>=b)!=invert;}
pub fn index(x:f64,y:f64,u:f64,v:f64,w:f64)->f64 {return (y+v)*w+x+u;}
pub fn ray(x:f64,y:f64,u:f64,v:f64,a:f64,b:f64,c:f64,d:f64)->f64 {
    let dx=c-a;
    let dy=d-b;
    let cross=u*dy-v*dx;
    if m.abs(cross)<1e-12f64 {return -1f64;}
    let f=((a-x)*v-(b-y)*u)/cross;
    if f< -1e-9f64 || f>1f64+1e-9f64 {return -1f64;}
    return ((a-x)*dy-(b-y)*dx)/cross;
}
pub fn move(x:f64,w:f64,k:f64)->f64 {return x+w*k;}
pub fn smooth(t:f64,old:f64,s:f64)->f64 {return 1f64-m.pow(0.5f64,(t-old)/s);}
pub fn weight(t:f64,a:f64,b:f64)->f64 {return m.max(0f64,(t-a)/(b-a));}
pub fn interpolate(x:f64,d:f64,y:f64,k:f64)->f64 {
    return x+d+(if k==0f64 {0f64} else {(y-x)*k});
}

pub fn control(x:f64,q:f64)->f64 {return x+2f64/3f64*(q-x);}
pub fn bezier(a:f64,b:f64,c:f64,d:f64,k:f64,count:f64)->f64 {
    let t=k/count;
    let u=1f64-t;
    return u*u*u*a+3f64*u*u*t*b+3f64*u*t*t*c+t*t*t*d;
}
record Arc {x:f64,y:f64,rx:f64,ry:f64,c:f64,s:f64,start:f64,span:f64,}
pub fn arc(x:f64,y:f64,ex:f64,ey:f64,w:f64,h:f64,rot:f64,large:Bool,sweep:Bool)->Arc {
    let phi=rot*pi()/180f64;
    let c=m.cos(phi);
    let s=m.sin(phi);
    let dx=(x-ex)/2f64;
    let dy=(y-ey)/2f64;
    let u=c*dx+s*dy;
    let v= -s*dx+c*dy;
    let lambda=u*u/(w*w)+v*v/(h*h);
    let scale=if lambda>1f64 {sqrt(lambda)} else {1f64};
    let a=m.abs(w)*scale;
    let b=m.abs(h)*scale;
    let p=a*a*v*v;
    let q=b*b*u*u;
    let r=sqrt(m.max(0f64,(a*a*b*b-p-q)/(p+q)))*(if large==sweep {-1f64} else {1f64});
    let cx=r*a*v/b;
    let cy= -r*b*u/a;
    let start=m.atan2((v-cy)/b,(u-cx)/a);
    let d=m.atan2((-v-cy)/b,(-u-cx)/a)-start;
    let span=if sweep && d<0f64 {d+2f64*pi()} else {if !sweep && d>0f64 {d-2f64*pi()} else {d}};
    return Arc{x:c*cx-s*cy+(x+ex)/2f64,y:s*cx+c*cy+(y+ey)/2f64,rx:a,ry:b,c:c,s:s,start:start,span:span};
}
pub fn sample(a:Arc,k:f64,count:f64)->Pair {
    let t=a.start+a.span*k/count;
    let x=a.rx*m.cos(t);
    let y=a.ry*m.sin(t);
    return pair(a.x+x*a.c-y*a.s,a.y+x*a.s+y*a.c);
}

// Output-grid coverage. The adapter stores coverage in binary32 between subrows.
fn unit(x:f64)->f64 {return m.max(0f64,m.min(1f64,x));}
pub fn linear(u:f64,v:f64,x:f64,y:f64,dx:f64,dy:f64,r:f64)->f64 {
    return ((u-x)*dx+(v-y)*dy)/r;
}
pub fn radial(u:f64,v:f64,x:f64,y:f64,a:f64,b:f64)->f64 {
    return (m.hypot(u-x,v-y)-a)/(b-a);
}
pub fn fade(x:f64,a:f64,b:f64,smooth:Bool)->f64 {
    let t=unit(x);
    return a+(b-a)*(if smooth {t*t*(3f64-2f64*t)} else {t});
}
pub fn opacity(alpha:f64,fade:f64,mask:f64,hard:Bool)->f64 {
    let coverage=if hard {if mask>=0.5f64 {1f64} else {0f64}} else {mask};
    return alpha/255f64*fade*coverage;
}
pub fn paint(x:f64,y:f64,a:f64)->f64 {return x*(1f64-a)+y*a;}
pub fn alpha(a:f64)->f64 {return n.round(a);}
pub fn straight(x:f64,a:f64)->f64 {return n.round(m.min(255f64,255f64*x/a));}
pub fn line(x:f64,y:f64,ax:f64,ay:f64,dx:f64,dy:f64,r:f64,s:f64)->f64 {
    let u=x+0.5f64-ax;
    let v=y+0.5f64-ay;
    let length=dx*dx+dy*dy;
    let t=if length==0f64 {0f64} else {unit((u*dx+v*dy)/length)};
    let radius=r+(s-r)*t;
    return unit(0.5f64+(radius-m.hypot(u-dx*t,v-dy*t)));
}
fn overlap(x:f64,a:f64,b:f64)->f64 {return m.min(x+1f64,b)-m.max(x,a);}
pub fn rectangle(x:f64,y:f64,a:f64,b:f64,c:f64,d:f64)->f64 {
    return overlap(x,a,c)*overlap(y,b,d);
}
pub fn crossing(ax:f64,ay:f64,bx:f64,by:f64,t:f64)->f64 {return ax+(bx-ax)*(t-ay)/(by-ay);}
pub fn cover(acc:f64,x:f64,a:f64,b:f64)->f64 {return acc+m.max(0f64,overlap(x,a,b))*0.25f64;}
