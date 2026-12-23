module StudioPrint;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "rig.ink" as r;

pub fn clamp(x:f64)->f64 { return m.max(0f64,m.min(1f64,x)); }
pub fn mix(a:f64,b:f64,t:f64)->f64 { return a*(1f64-t)+b*t; }
fn smooth(a:f64,b:f64,x:f64)->f64 {
    let t=clamp((x-a)/(b-a));
    return t*t*(3f64-2f64*t);
}
fn coverage(rank:f64,gradient:f64,area:f64,width:f64)->f64 {
    let aa=m.max(0.00001f64,width*gradient*0.5f64);
    return mix(1f64-smooth(area-aa,area+aa,rank),area,smooth(0.35f64,0.9f64,width));
}
pub fn mark(shape:f64,u:f64,v:f64,area:f64,width:f64)->f64 {
    if area==0f64 || area==1f64 { return area; }
    let x=m.abs(u-floor(u)-0.5f64);
    let y=m.abs(v-floor(v)-0.5f64);
    if shape==2f64 { return coverage(x*2f64,2f64,area,width); }
    if shape==1f64 {
        let d=x+y;
        let rank=if d<=0.5f64 {2f64*d*d} else {1f64-2f64*((1f64-d)*(1f64-d))};
        return coverage(rank,4f64*m.min(d,1f64-d)*1.4142135623730951f64,area,width);
    }
    let radius=m.hypot(x,y);
    let a=if radius>0.5f64 {m.acos(0.5f64/radius)} else {0f64};
    let excess=if radius>0.5f64 {4f64*(radius*radius*a-0.5f64*sqrt(m.max(0f64,radius*radius-0.25f64)))} else {0f64};
    return coverage(r.pi()*radius*radius-excess,2f64*radius*(r.pi()-4f64*a),area,width);
}
pub fn illuminate(v:f64,lighting:f64,light:f64)->f64 {return v*(1f64-lighting+lighting*light);}
pub fn expose(v:f64,paper:f64,exposure:f64,lighting:f64,light:f64)->f64 {
    return clamp(illuminate(v/m.max(0.0001f64,paper)*m.pow(2f64,exposure),lighting,light));
}
fn luminance(c:r.Point)->f64 {return c.x*0.2126f64+c.y*0.7152f64+c.z*0.0722f64;}
pub fn channel(c:r.Point,black:f64,index:f64)->f64 {
    let d=r.sub(r.point(1f64,1f64,1f64),c);
    let k=m.min(d.x,m.min(d.y,d.z))*black;
    let luma=1f64-luminance(c);
    if index==0f64 {return luma;}
    if index==4f64 {return k;}
    if index==5f64 {return 4f64*luma*(1f64-luma);}
    let v=if index==1f64 || index==6f64 {d.x} else {if index==2f64 || index==7f64 {d.y} else {d.z}};
    if index>=6f64 {return v;}
    return (v-k)/m.max(0.0001f64,1f64-k);
}
pub fn area(value:f64,contrast:f64,invert:Bool,lo:f64,hi:f64,gamma:f64,gain:f64,dotGain:f64)->f64 {
    let a=clamp((value-0.5f64)*contrast+0.5f64);
    let b=if invert {1f64-a} else {a};
    let c=clamp(m.pow(clamp((b-lo)/(hi-lo)),gamma)*gain);
    return clamp(c+dotGain*4f64*c*(1f64-c));
}
fn scramble(h:f64)->f64 {return m.imul(n.bit_xor(h,n.unsigned_right(h,16f64)),2246822519f64);}
pub fn grain(x:f64,y:f64,scale:f64,seed:f64,width:f64,amount:f64)->f64 {
    let a=m.imul(n.bit_and(floor(x*scale),65535f64),1664525f64);
    let b=m.imul(n.bit_and(floor(y*scale),65535f64),1013904223f64);
    let h=scramble(n.bit_xor(n.bit_xor(a,b),seed));
    let noise=n.unsigned_right(n.bit_xor(h,n.unsigned_right(h,13f64)),8f64)/16777216f64;
    return 1f64+(noise-0.5f64)*(amount*(1f64-smooth(0.03f64,0.2f64,width)));
}
pub fn divide(x:f64,y:f64)->f64 {return x/y;}
pub fn plate(x:f64,y:f64,angle:f64,f:f64,u:f64,v:f64,width:f64)->r.Point {
    let c=m.cos(angle);
    let s=m.sin(angle);
    return r.point((x*c+y*s)*f+u,(-x*s+y*c)*f+v,width*f);
}
pub fn blend(v:f64,paper:f64,ink:f64,coverageValue:f64,opacity:f64,over:Bool)->f64 {
    let a=coverageValue*opacity;
    if over {return v*(1f64-a+a*ink);}
    return v*(1f64-a)+paper*ink*a;
}
pub fn flags(knockout:Bool,invert:Bool,enabled:Bool)->f64 {
    let a=if knockout {1f64} else {0f64};
    let b=if invert {2f64} else {0f64};
    return a+b+(if enabled {0f64} else {4f64});
}
pub fn low(seed:f64)->f64 {return n.bit_and(seed,65535f64);}
pub fn high(seed:f64)->f64 {return n.unsigned_right(seed,16f64);}
pub fn direction(angle:f64)->r.Point {return r.point(m.cos(angle),m.sin(angle),0f64);}
pub fn product(x:f64,y:f64)->f64 {return x*y;}
pub fn add(x:f64,y:f64)->f64 {return x+y;}
pub fn delta(x:f64,y:f64)->f64 {return x-y;}
pub fn distance(x:f64,y:f64,a:f64,b:f64)->f64 {return m.hypot(x-a,y-b);}
pub fn fraction(left:f64,length:f64)->f64 {return m.min(1f64,left/length);}
pub fn interpolate(a:f64,b:f64,t:f64)->f64 {return a+(b-a)*t;}
pub fn transform(matrix:r.Matrix,p:r.Point,offset:r.Point)->r.Point {return r.add(r.apply(matrix,p),offset);}
pub fn length3(p:r.Point)->f64 {return m.hypot_all([p.x,p.y,p.z]);}
pub fn normalize(p:r.Point,l:f64)->r.Point {return r.point(p.x/l,p.y/l,p.z/l);}
pub fn project(q:r.Point,a:r.Point,b:r.Point,radius:f64,mode:f64)->r.Point {
    let x=r.dot(q,a);
    let y=r.dot(q,b);
    let z=r.dot(q,r.cross(a,b));
    if mode==0f64 {return r.point(x,y,0f64);}
    let latitude=if mode==1f64 {y} else {m.atan2(y,m.hypot(x,z))*radius};
    return r.point(m.atan2(z,x)*radius,latitude,0f64);
}
fn hashStep(h:f64,x:f64,k:f64)->f64 {
    return scramble(n.bit_xor(h,m.imul(n.round(x*100000f64),k)));
}
pub fn hash(p:r.Point,seed:f64)->f64 {
    let x=hashStep(seed,p.x,73856093f64);
    let y=hashStep(x,p.y,19349663f64);
    return n.unsigned_right(hashStep(y,p.z,83492791f64),0f64)/4294967296f64;
}
pub fn colorError(c:r.Point,a:r.Point)->f64 {
    let d=r.sub(c,a);
    return r.dot(d,d);
}
pub fn pigment(c:r.Point,a:r.Point,b:r.Point)->r.Point {
    let d=r.sub(b,a);
    let den=r.dot(d,d);
    if den==0f64 {return r.point(0f64,0f64,0f64);}
    let v=r.sub(c,a);
    let w=clamp(r.dot(v,d)/den);
    let e=r.sub(v,r.scale(d,w));
    return r.point(den,w,r.dot(e,e));
}
pub fn dither(p:r.Point,seed:f64,t:f64)->Bool {return hash(p,n.bit_xor(seed,1779033703f64))<t;}

pub fn silhouette(normal:r.Point,view:r.Point,band:f64)->f64 {
    return clamp(1f64-m.abs(r.dot(normal,view))/band);
}
pub fn detail(bend:f64,curvature:f64,edge:f64,value:f64)->f64 {
    return m.max(clamp(bend/curvature),m.max(edge,value));
}
pub fn zone(p:r.Point,at:r.Point,radius:f64,strength:f64)->f64 {
    let d=length3(r.sub(p,at))/radius;
    return strength*clamp(1f64-d*d);
}
pub fn maximum(a:f64,b:f64)->f64 {return m.max(a,b);}
pub fn facing(normal:r.Point,light:r.Point)->f64 {return m.max(0f64,r.dot(normal,light));}
pub fn lighting(ambient:f64,nd:f64,visibility:f64)->f64 {
    return ambient+(1f64-ambient)*nd*visibility;
}
pub fn sizes(base:f64,lit:f64,importance:f64,coarse:f64,fine:f64,density:f64,toneDensity:f64,limit:f64,lo:f64,hi:f64)->r.Point {
    let tone=1f64-lit;
    let scale=interpolate(coarse,fine,importance);
    let spacing=base*scale/sqrt(density*(1f64-toneDensity+toneDensity*(0.3f64+0.7f64*tone)));
    return r.point(tone,spacing,m.min(base*limit,spacing*interpolate(lo,hi,tone)));
}
pub fn tangent(v:r.Point)->r.Point {
    if m.abs(v.y)<0.9f64 {return r.point(v.z,0f64,-v.x);}
    return r.point(0f64,-v.z,v.y);
}
pub fn cross(a:r.Point,b:r.Point)->r.Point {return r.cross(a,b);}
pub fn probe(p:r.Point,axis:r.Point,step:f64,sign:f64)->r.Point {
    return r.add(p,r.scale(r.scale(axis,step),sign));
}
pub fn bend(prev:f64,sample:f64,d:f64,step:f64)->f64 {return m.max(prev,m.abs(sample-d)/step);}
pub fn ray(step:f64,distance:f64,j:f64,count:f64)->f64 {
    let t=j/count;
    return step*0.35f64+distance*(t*t);
}
pub fn shadow(p:r.Point,normal:r.Point,step:f64,light:r.Point,t:f64)->r.Point {
    return r.add(probe(p,normal,step,0.15f64),r.scale(light,t));
}
pub fn visibility(prev:f64,h:f64,t:f64)->f64 {return m.min(prev,clamp(8f64*h/t));}

pub fn darkness(value:f64,contrast:f64,bias:f64,density:f64)->f64 {
    return clamp(clamp((value-0.5f64)*contrast+0.5f64+bias)*density);
}
fn split(value:f64,limit:f64)->r.Point {
    let a=m.min(limit,floor(value));
    return r.point(a,m.min(limit,a+1f64),value-a);
}
pub fn tones(d:f64)->r.Point {return split(d*7f64,7f64);}
pub fn mip(footprint:f64,resolution:f64,scale:f64,bias:f64)->r.Point {
    let lod=m.log2(m.max(1e-8f64,footprint*resolution/scale))+bias;
    return split(m.max(0f64,m.min(3f64,lod)),2f64);
}
pub fn texel(value:f64,scale:f64,size:f64)->r.Point {
    let u=value/scale;
    let x=(u-floor(u))*size-0.5f64;
    let i=floor(x);
    return r.point(n.remainder(i+size,size),n.remainder(i+1f64+size,size),x-i);
}
pub fn index(t:f64,size:f64,x:f64,y:f64)->f64 {return t*size*size+y*size+x;}
pub fn bilinear(a:f64,b:f64,c:f64,d:f64,x:f64,y:f64)->f64 {return mix(mix(a,b,x),mix(c,d,x),y);}
pub fn filtered(lod:r.Point,a:f64,b:f64,mean:f64)->f64 {
    return mix(mix(a,b,lod.z),mean,if lod.x==2f64 {lod.z} else {0f64});
}
pub fn tone(lit:f64,rgb:r.Point,mode:f64)->f64 {
    if mode==0f64 {return lit;}
    let lum=1f64-clamp(luminance(rgb));
    if mode==1f64 {return lum;}
    return lit*0.65f64+lum*0.35f64;
}
pub fn weight(x:f64)->f64 {return m.pow(m.abs(x),8f64);}

record ZoneFrame { active:Bool, radius:f64, }
pub fn zoneFrame(t:f64,start:f64,grow:f64,back:f64,hold:f64,limited:Bool,radius:f64,soft:f64)->ZoneFrame {
    let u=t-start;
    let k=if limited && u>grow+hold {1f64-smooth(0f64,back,u-grow-hold)} else {smooth(0f64,grow,u)};
    return ZoneFrame {active:!(u<0f64 || (k<=0f64 && u>grow)),radius:-soft+(radius+soft)*k,};
}

// de Casteljau subdivision. A quadratic uses only ab, center and cd.
record XY { x:f64, y:f64, }
record Split { flat:Bool, ab:XY, abc:XY, center:XY, bcd:XY, cd:XY, }
fn mid(a:XY,b:XY)->XY {return XY {x:(a.x+b.x)/2f64,y:(a.y+b.y)/2f64,};}
fn deviation(p:XY,a:XY,b:XY)->f64 {
    let dx=b.x-a.x;
    let dy=b.y-a.y;
    let denom=dx*dx+dy*dy;
    let t=clamp(((p.x-a.x)*dx+(p.y-a.y)*dy)/(if denom==0f64 {1f64} else {denom}));
    return m.hypot(p.x-a.x-t*dx,p.y-a.y-t*dy);
}
pub fn subdivide(a:XY,b:XY,c:XY,d:XY,cubic:Bool,tolerance:f64,depth:f64)->Split {
    let ab=mid(a,b);
    let cd=mid(c,d);
    let bc=mid(b,c);
    let abc=mid(ab,bc);
    let bcd=mid(bc,cd);
    let center=if cubic {mid(abc,bcd)} else {mid(ab,cd)};
    let flat=depth>=18f64 || (deviation(b,a,d)<=tolerance && (!cubic || deviation(c,a,d)<=tolerance));
    return Split {flat:flat,ab:ab,abc:abc,center:center,bcd:bcd,cd:cd,};
}

record Box { lo:r.Point, hi:r.Point, }
pub fn rank(p:r.Point,seed:f64,importance:f64)->f64 {return hash(p,seed)-importance*0.2f64;}
pub fn minimum(a:f64,b:f64)->f64 {return m.min(a,b);}
pub fn cube(lo:r.Point,hi:r.Point,spacing:f64)->Box {
    let d=r.sub(hi,lo);
    let span=m.max(spacing,m.max(d.x,m.max(d.y,d.z)));
    let size=r.point(span,span,span);
    let origin=r.scale(r.sub(r.add(lo,hi),size),0.5f64);
    return Box {lo:origin,hi:r.add(origin,size),};
}
fn midpoint(b:Box)->r.Point {return r.scale(r.add(b.lo,b.hi),0.5f64);}
pub fn octant(b:Box,p:r.Point)->f64 {
    let center=midpoint(b);
    let x=if p.x>=center.x {1f64} else {0f64};
    let y=if p.y>=center.y {2f64} else {0f64};
    return x+y+(if p.z>=center.z {4f64} else {0f64});
}
fn pick(a:r.Point,b:r.Point,i:f64)->r.Point {
    let x=if n.bit_and(i,1f64)!=0f64 {b.x} else {a.x};
    let y=if n.bit_and(i,2f64)!=0f64 {b.y} else {a.y};
    let z=if n.bit_and(i,4f64)!=0f64 {b.z} else {a.z};
    return r.point(x,y,z);
}
pub fn child(b:Box,i:f64)->Box {
    let center=midpoint(b);
    return Box {lo:pick(b.lo,center,i),hi:pick(center,b.hi,i),};
}
fn gap(x:f64,a:f64,b:f64)->f64 {return m.max(m.max(a-x,0f64),x-b);}
pub fn outside(b:Box,p:r.Point,spacing:f64,radius:f64)->Bool {
    let delta=r.point(gap(p.x,b.lo.x,b.hi.x),gap(p.y,b.lo.y,b.hi.y),gap(p.z,b.lo.z,b.hi.z));
    let limit=spacing/2f64+radius;
    return r.dot(delta,delta)>=limit*limit;
}
pub fn conflict(a:r.Point,b:r.Point,u:r.Point,v:r.Point,s:f64,t:f64,threshold:f64)->Bool {
    if r.dot(u,v)<threshold {return false;}
    let radius=(s+t)/2f64;
    let d=r.sub(a,b);
    return r.dot(d,d)<radius*radius*(1f64-1e-9f64);
}
