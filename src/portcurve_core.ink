module StudioCurve;
import "rig.ink" as r;
import "js_math.ink" as m;
import "js_number.ink" as js;

fn tau()->f64 {return 6.283185307179586f64;}
fn norm(p:r.Point)->f64 {return m.hypot_all([p.x,p.y,p.z]);}
fn unit(p:r.Point)->r.Point {
    let d=norm(p);
    if d==0f64 || is_nan(d) {return p;}
    return r.point(p.x/d,p.y/d,p.z/d);
}
pub fn blend(a:r.Point,b:r.Point,t:f64)->r.Point {return r.add(a,r.scale(r.sub(b,a),t));}
pub fn interval(a:f64,b:f64,i:f64,n:f64)->f64 {return a+(b-a)*i/n;}
pub fn plane(axis:r.Point)->r.Matrix {
    let w=unit(axis);
    let refAxis=if m.abs(w.y)>0.9f64 {r.point(0f64,0f64,1f64)} else {r.point(0f64,1f64,0f64)};
    let u=unit(r.cross(w,refAxis));
    return r.axes(u,r.cross(w,u),w);
}
pub fn arc(c:r.Point,basis:r.Matrix,radius:f64,angle:f64)->r.Point {
    return r.add(r.add(c,r.scale(basis.x,m.cos(angle)*radius)),r.scale(basis.y,m.sin(angle)*radius));
}
fn polar(c:r.Point,radius:f64,y:f64,a:f64)->r.Point {
    return r.point(c.x+m.cos(a)*radius,y,c.z+m.sin(a)*radius);
}
pub fn helix(c:r.Point,radius:f64,h:f64,turns:f64,t:f64)->r.Point {
    return polar(c,radius,c.y+t*h,t*turns*tau());
}
pub fn spiral(c:r.Point,a:f64,b:f64,turns:f64,t:f64)->r.Point {
    return polar(c,a+(b-a)*t,c.y,t*turns*tau());
}
pub fn star(c:r.Point,a:f64,b:f64,i:f64,n:f64)->r.Point {
    let radius=if js.remainder(i,2f64)!=0f64 {b} else {a};
    return polar(c,radius,c.y,i/n*tau());
}
pub fn bezier(a:r.Point,b:r.Point,c:r.Point,d:r.Point,t:f64)->r.Point {
    let u=1f64-t;
    let ab=r.add(r.scale(a,u*u*u),r.scale(b,3f64*u*u*t));
    return r.add(r.add(ab,r.scale(c,3f64*u*t*t)),r.scale(d,t*t*t));
}
fn cubic(a:f64,b:f64,c:f64,d:f64,t:f64)->f64 {
    let sq=t*t;
    return 0.5f64*(2f64*b+(-a+c)*t+(2f64*a-5f64*b+4f64*c-d)*sq+(-a+3f64*b-3f64*c+d)*(sq*t));
}
pub fn spline(a:r.Point,b:r.Point,c:r.Point,d:r.Point,t:f64)->r.Point {
    return r.point(cubic(a.x,b.x,c.x,d.x,t),cubic(a.y,b.y,c.y,d.y,t),cubic(a.z,b.z,c.z,d.z,t));
}
pub fn distance(a:r.Point,b:r.Point)->f64 {return norm(r.sub(b,a));}
pub fn target(t:f64,total:f64)->f64 {return m.max(0f64,m.min(1f64,t))*total;}
pub fn segment(a:r.Point,b:r.Point,want:f64,start:f64,size:f64)->r.Point {
    let t=if size>0f64 {m.min(1f64,(want-start)/size)} else {0f64};
    return blend(a,b,t);
}
pub fn cuts(n:f64,a:f64,b:f64)->f64 {return m.max(2f64,ceil(n*m.abs(b-a)));}

// Tangent fallback at cusps and parallel transport of the normal.
pub fn tangent(a:r.Point,b:r.Point,prev:r.Point,p:r.Point,next:r.Point)->r.Point {
    let v=r.sub(b,a);
    if norm(v)<1e-12f64 {
        let f=r.sub(next,p);
        if norm(f)>1e-12f64 {return unit(f);}
        return unit(r.sub(p,prev));
    }
    return unit(v);
}
fn reject(n:r.Point,t:r.Point)->r.Point {return r.sub(n,r.scale(t,r.dot(n,t)));}
pub fn initial(up:r.Point,t:r.Point)->r.Point {
    let n=reject(up,t);
    if norm(n)<1e-4f64 {
        let fallback=if m.abs(t.y)<0.9f64 {r.point(0f64,1f64,0f64)} else {r.point(1f64,0f64,0f64)};
        return unit(reject(fallback,t));
    }
    return unit(reject(n,t));
}
pub fn transport(a:r.Point,b:r.Point,n:r.Point)->r.Point {
    let axis=r.cross(a,b);
    let s=norm(axis);
    if s>1e-6f64 {
        let k=unit(axis);
        let angle=m.atan2(s,r.dot(a,b));
        let cs=m.cos(angle);
        let v=r.add(r.scale(n,cs),r.scale(r.cross(k,n),m.sin(angle)));
        let rotated=unit(r.add(v,r.scale(r.scale(k,r.dot(k,n)),1f64-cs)));
        return unit(reject(rotated,b));
    }
    return unit(reject(n,b));
}
pub fn seam(t:r.Point,last:r.Point,first:r.Point)->f64 {
    return m.atan2(r.dot(t,r.cross(last,first)),r.dot(last,first));
}
fn turn(t:r.Point,n:r.Point,a:f64)->r.Point {
    return r.add(r.scale(n,m.cos(a)),r.scale(r.cross(t,n),m.sin(a)));
}
pub fn closeNormal(t:r.Point,n:r.Point,a:f64)->r.Point {return unit(turn(t,n,a));}
pub fn binormal(t:r.Point,n:r.Point)->r.Point {return r.cross(t,n);}
pub fn noise(p:r.Point,n:r.Point,b:r.Point,t:f64,total:f64,freq:f64,seed:f64,amp:f64)->r.Point {
    let s=seed*1.731f64;
    let x=t*total*freq;
    let u=m.sin(x+s)*m.sin(x*0.61f64+s*2.3f64);
    let v=m.sin(x*0.83f64+s*3.7f64)*m.sin(x*1.37f64+s);
    let offset=r.scale(r.add(r.scale(n,u),r.scale(b,v)),amp);
    return r.add(p,r.scale(offset,m.sin(3.141592653589793f64*t)));
}
pub fn placeCount(a:f64,b:f64,gap:f64)->f64 {return m.max(1f64,floor((b-a)/gap)+1f64);}
pub fn position(a:f64,b:f64,n:f64,i:f64,total:f64)->f64 {
    let d=if n==1f64 {(a+b)/2f64} else {interval(a,b,i,n-1f64)};
    return d/total;
}
pub fn randomStep(s:f64)->f64 {return js.remainder(s*16807f64,2147483647f64);}
pub fn tilt(lo:f64,hi:f64,s:f64)->f64 {return lo+(hi-lo)*((s-1f64)/2147483646f64);}
pub fn orient(a:r.Point,b:r.Point,c:r.Point,d:r.Point,u:f64,angle:f64)->r.Matrix {
    let t=unit(blend(a,b,u));
    let n=turn(t,unit(reject(blend(c,d,u),t)),angle);
    return r.axes(t,n,r.cross(t,n));
}
pub fn pipe(parent:f64,child:f64,power:f64)->f64 {
    return m.pow(m.pow(parent,power)+m.pow(child,power),1f64/power);
}
pub fn weighted(sum:f64,value:f64,w:f64,total:f64)->f64 {return sum+value*(w/total);}
pub fn diffuse(before:f64,mean:f64,rate:f64,dt:f64)->f64 {
    let mix=m.min(1f64,rate*dt);
    return before*(1f64-mix)+mean*mix;
}

record Bud { p:r.Point, dir:r.Point, size:f64, t:f64, }
fn bud(p:r.Point,d:r.Point,size:f64,t:f64)->Bud {
    return Bud {p:p,dir:unit(d),size:size,t:t};
}
pub fn domeBud(i:f64,n:f64,radius:f64,dome:f64,tiltAngle:f64)->Bud {
    let t=sqrt((i+0.5f64)/n);
    let a=i*2.399963229728653f64;
    let half=1.5707963267948966f64;
    let ph=t*dome*half;
    let rad=if dome>0f64 {radius*m.sin(ph)/m.sin(dome*half)} else {radius*t};
    let y=if dome>0f64 {radius*(m.cos(ph)-m.cos(dome*half))/m.sin(dome*half)} else {0f64};
    let d=polar(r.zero(),m.sin(ph+tiltAngle),m.cos(ph+tiltAngle),a);
    return bud(polar(r.zero(),rad,y,a),d,1f64-0.35f64*t,t);
}
pub fn whorl(k:f64,j:f64,rings:f64,per:f64,radius:f64,rise:f64,twist:f64,taper:f64,lift:f64,bend:f64)->Bud {
    let a=(j+k*twist*per)/per*tau();
    let t=if rings==1f64 {0f64} else {k/(rings-1f64)};
    let factor=1f64-taper*t;
    let rad=radius*factor;
    let p=r.point(m.cos(a)*rad*0.1f64,k*rise,m.sin(a)*rad*0.1f64);
    return bud(p,r.point(m.cos(a),lift+t*bend,m.sin(a)),factor*rad,t);
}
pub fn rosette(k:f64,j:f64,rings:f64,per:f64,radius:f64,openness:f64)->Bud {
    let t=if rings==1f64 {1f64} else {k/(rings-1f64)};
    let a=(j+js.remainder(k,2f64)*0.5f64)/per*tau();
    let el=(1f64-openness*(0.35f64+0.65f64*t))*1.5707963267948966f64;
    let p=r.point(m.cos(a)*radius*0.12f64*t,0.04f64*(1f64-t),m.sin(a)*radius*0.12f64*t);
    return bud(p,polar(r.zero(),m.cos(el),m.sin(el),a),(0.45f64+0.55f64*t)*radius,t);
}
pub fn yaw(v:r.Point,a:f64)->r.Point {
    return r.point(v.x*m.cos(a)+v.z*m.sin(a),v.y,-v.x*m.sin(a)+v.z*m.cos(a));
}
pub fn advance(p:r.Point,d:r.Point,t:f64)->r.Point {return r.add(p,r.scale(d,t));}
pub fn direction(v:r.Point)->r.Point {return unit(v);}
pub fn gradient(plus:r.Point,minus:r.Point)->r.Point {return unit(r.sub(plus,minus));}
pub fn rayStep(t:f64,h:f64)->f64 {return t+m.max(0.01f64,h*0.9f64);}
pub fn randomPoint(a:r.Point,b:r.Point,u:r.Point)->r.Point {
    return r.point(a.x+u.x*(b.x-a.x),a.y+u.y*(b.y-a.y),a.z+u.z*(b.z-a.z));
}
pub fn disc(x:f64,z:f64,radius:f64,u:f64,v:f64)->r.Point {
    return polar(r.point(x,0f64,z),sqrt(u)*radius,0f64,v*tau());
}
pub fn sunlight(p:r.Point,n:r.Point,sun:r.Point,t:f64)->r.Point {
    return advance(advance(p,n,0.06f64),sun,t);
}
pub fn shade(lit:f64,h:f64,t:f64)->f64 {
    if h<0.9f64 {return m.min(lit,6f64*h/t);}
    return lit;
}
pub fn shadowStep(t:f64,h:f64)->f64 {return t+m.max(0.08f64,h);}
pub fn crowd(p:r.Point,q:r.Point,gap:f64,size:f64)->Bool {
    return m.hypot_all([q.x-p.x,q.z-p.z])<gap*(0.5f64+0.5f64*(size+1f64)*0.5f64);
}
pub fn shoot(d:r.Point,light:r.Point,lean:f64,wob:f64,noiseValue:r.Point,droop:f64,thin:f64)->r.Point {
    let sun=advance(d,r.scale(light,lean),0.35f64);
    let jitter=r.sub(noiseValue,r.point(0.5f64,0.5f64,0.5f64));
    let v=advance(sun,r.scale(jitter,wob),0.5f64);
    return r.point(v.x,v.y-droop*thin*0.6f64,v.z);
}
pub fn avoid(v:r.Point,g:r.Point,h:f64,margin:f64)->r.Point {
    return advance(v,g,(1f64-m.max(0f64,h)/margin)*1.4f64);
}
pub fn forkDir(d:r.Point,start:f64,i:f64,n:f64,u:f64,spread:f64,v:f64)->r.Point {
    let up=if m.abs(d.y)<0.9f64 {r.point(0f64,1f64,0f64)} else {r.point(1f64,0f64,0f64)};
    let side=unit(r.cross(d,up));
    let a=start*tau()+i/n*tau()+(u-0.5f64)*0.6f64;
    let angle=spread*(0.75f64+0.5f64*v);
    return advance(r.scale(d,m.cos(angle)),turn(d,side,a),m.sin(angle));
}
pub fn forkLength(size:f64,shrink:f64,u:f64)->f64 {return size*shrink*(0.85f64+0.3f64*u);}

// Margolus block maps. The host retains the private rule metadata.
pub fn rotateBlock(value:f64,turns:f64)->f64 {
    let n=js.uint32(value);
    let k=js.uint32(turns);
    return f64_from_u32((wrapping_shl(n,k) | wrapping_shr(n,4-k)) & 15);
}
pub fn gas(value:f64)->f64 {
    let n=js.uint32(value);
    if n==5 || n==10 {return 15f64-value;}
    let bits=(n & 1)+(wrapping_shr(n,1) & 1)+(wrapping_shr(n,2) & 1)+(wrapping_shr(n,3) & 1);
    if (bits & 1)==1 {return rotateBlock(value,2f64);}
    return value;
}
pub fn subpixel(cell:f64,index:f64,samples:f64)->f64 {return cell+(index+0.5f64)/samples-0.5f64;}
pub fn radial(x:f64,y:f64)->f64 {return m.hypot_all([x,y]);}
pub fn tap(total:f64,w:f64,samples:f64)->f64 {return total+w/(samples*samples);}
pub fn shell(position:f64,peak:f64)->f64 {
    let p=position-floor(position);
    if p>0f64 {return peak*m.exp(4f64-1f64/(p*(1f64-p)));}
    return 0f64;
}
pub fn lenia(value:f64,field:f64,mu:f64,sigma:f64,dt:f64)->f64 {
    let d=(field-mu)/sigma;
    return value+dt*(2f64*m.exp(-0.5f64*(d*d))-1f64);
}
pub fn coverage(limit:f64,d:f64)->f64 {return m.max(0f64,m.min(1f64,limit+0.5f64-d));}
fn sigmoid(x:f64,edge:f64,width:f64)->f64 {return 1f64/(1f64+m.exp(-4f64*((x-edge)/width)));}
pub fn smoothLife(inner:f64,outer:f64,b0:f64,b1:f64,s0:f64,s1:f64,alphaN:f64,alphaM:f64)->f64 {
    let mix=sigmoid(inner,0.5f64,alphaM);
    return sigmoid(outer,b0+(s0-b0)*mix,alphaN)*(1f64-sigmoid(outer,b1+(s1-b1)*mix,alphaN));
}
pub fn lifeRate(value:f64,dt:f64,response:f64)->f64 {return value+dt*(2f64*response-1f64);}
pub fn blockTable(turns:f64)->List<f64> {
    return buffer_fill(16,0).freeze().map_indexed(fn(i)=>fn(v)=>if turns==0f64 {gas(f64_from_u32(i))} else {rotateBlock(f64_from_u32(i),turns)});
}
