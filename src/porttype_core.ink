module StudioPrint;
import "porttype_raised.ink" as raised;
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
    let noise=raised.paperNoise(x*scale,y*scale,seed);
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
    let spec=raised.Shape_sizes_0 {coarse:coarse,fine:fine,density:density,toneDensity:toneDensity,radiusLimit:limit,size:[lo,hi],};
    let sizes=raised.sizes(base,lit,importance,spec);
    return r.point(sizes.tone,sizes.spacing,sizes.radius);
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

pub fn within(x:f64,lo:f64,hi:f64)->Bool {return x>=lo && x<=hi;}
pub fn angle(numerator:f64,denominator:f64)->f64 {return r.pi()*numerator/denominator;}
pub fn validRange(lo:f64,hi:f64)->Bool {return hi-lo>=1e-5f64;}
pub fn orthogonal(v:r.Point,axis:r.Point)->r.Point {return r.sub(v,r.scale(axis,r.dot(v,axis)));}
fn unit3(v:r.Point)->r.Point {return normalize(v,length3(v));}
pub fn brushTangent(axis:r.Point,normal:r.Point,contour:Bool)->r.Point {
    let a=unit3(axis);
    let v=unit3(normal);
    if contour {
        let tangent=r.cross(a,v);
        if length3(tangent)>1e-10f64 {return unit3(tangent);}
    }
    let u=orthogonal(a,v);
    if length3(u)>1e-10f64 {return unit3(u);}
    let fallback=if m.abs(v.x)<0.7f64 {r.point(1f64,0f64,0f64)} else {r.point(0f64,0f64,1f64)};
    return unit3(orthogonal(fallback,v));
}
fn layer(i:f64,j:f64,k:f64,u:f64,v:f64,seed:f64)->f64 {
    let a=interpolate(raised.octet(raised.brushHash(i,j,k,seed),24f64),raised.octet(raised.brushHash(i+1f64,j,k,seed),24f64),u);
    let b=interpolate(raised.octet(raised.brushHash(i,j+1f64,k,seed),24f64),raised.octet(raised.brushHash(i+1f64,j+1f64,k,seed),24f64),u);
    return interpolate(a,b,v);
}
fn noise3(p:r.Point,seed:f64)->f64 {
    let i=floor(p.x);
    let j=floor(p.y);
    let k=floor(p.z);
    let u=smooth(0f64,1f64,p.x-i);
    let v=smooth(0f64,1f64,p.y-j);
    let w=smooth(0f64,1f64,p.z-k);
    return interpolate(layer(i,j,k,u,v,seed),layer(i,j,k+1f64,u,v,seed),w);
}
pub fn brushBase(q:r.Point,scale:f64,footprint:f64,size:f64,contrast:f64,seed:f64,lo:f64,hi:f64,width:f64,tone:f64)->XY {
    let pixels=scale/m.max(1e-8f64,footprint);
    let group=smooth(0.65f64,1.8f64,pixels*size);
    let noise=noise3(normalize(q,size),n.bit_xor(seed,2654435769f64));
    let grouping=contrast*group*(smooth(0.24f64,0.76f64,noise)-0.5f64);
    return XY {x:tone+grouping,y:smooth(lo,hi,2f64*width*pixels),};
}
pub fn brushDetail(q:r.Point,tangent:r.Point,normal:r.Point,width:f64,seed:f64,base:XY)->f64 {
    let i=floor(q.x);
    let j=floor(q.y);
    let k=floor(q.z);
    let across=r.cross(normal,tangent);
    var amount:f64=0f64;
    var total:f64=0f64;
    for code in [0f64,1f64,2f64,3f64,4f64,5f64,6f64,7f64] {
        let a=n.unsigned_right(code,2f64);
        let b=n.bit_and(n.unsigned_right(code,1f64),1f64);
        let c=n.bit_and(code,1f64);
        let h=raised.brushHash(i+a,j+b,k+c,seed);
        let d=r.point(q.x-i-a-0.12f64*(raised.octet(h,0f64)-0.5f64),q.y-j-b-0.12f64*(raised.octet(h,8f64)-0.5f64),q.z-k-c-0.12f64*(raised.octet(h,16f64)-0.5f64));
        let along=r.dot(d,tangent)/(0.68f64+0.2f64*raised.octet(h,8f64));
        if m.abs(along)<1f64 {
            let waist=r.dot(d,across)/(width*(0.8f64+0.4f64*raised.octet(h,16f64)));
            let depth=r.dot(d,normal)/0.68f64;
            let w=1f64-smooth(0.54f64,1f64,along*along+waist*waist+depth*depth);
            amount=amount+w*(raised.octet(h,24f64)-0.5f64);
            total=total+w;
        }
    }
    return clamp(base.x+base.y*0.9f64*(amount/m.max(1f64,total)));
}

// At most 1024 dots per tile, so eleven digits suffice in either base.
fn radical(value:f64,base:f64)->f64 {
    var digit:f64=value;
    var result:f64=0f64;
    var factor:f64=1f64/base;
    for i in 0..11 {
        if digit>0f64 {
            result=result+n.remainder(digit,base)*factor;
            digit=floor(digit/base);
            factor=factor/base;
        }
    }
    return result;
}
pub fn dotMark(indexValue:f64,seed:f64,width:f64,dark:f64)->r.Point {
    let birth=raised.mapHash(indexValue,seed)*0.92f64;
    if dark<birth {return r.zero();}
    let x=raised.fract(radical(indexValue+1f64,2f64)+raised.mapHash(1f64,seed));
    let y=raised.fract(radical(indexValue+1f64,3f64)+raised.mapHash(2f64,seed));
    let radius=(0.5f64+0.7f64*smooth(birth,m.min(1f64,birth+0.24f64),dark))*width;
    return r.point(x,y,radius);
}
fn periodic(x:f64)->f64 {return m.min(m.abs(x),1f64-m.abs(x));}
pub fn touchesRow(dot:r.Point,v:f64,size:f64)->Bool {
    return periodic(v-dot.y)*size<=dot.z+0.5f64;
}
pub fn dotPixel(dots:List<r.Point>,u:f64,v:f64,size:f64)->f64 {
    var result:f64=0f64;
    for dot in dots {
        let dx=periodic(u-dot.x);
        let dy=periodic(v-dot.y);
        if dx*size<=dot.z+0.5f64 && dy*size<=dot.z+0.5f64 {
            result=m.max(result,1f64-smooth(dot.z-0.5f64,dot.z+0.5f64,m.hypot(dx,dy)*size));
        }
    }
    return result;
}
pub fn lineMark(indexValue:f64,count:f64,family:f64,seed:f64,jitter:f64,width:f64,dark:f64)->r.Point {
    let start=if family==0f64 {0f64} else {if family==1f64 {0.3f64} else {0.64f64}};
    var rank:f64=0f64;
    var bits:f64=indexValue;
    var limit:f64=count;
    var num:f64=indexValue;
    var den:f64=count;
    for i in 0..5 {
        if limit>1f64 {
            rank=rank*2f64+n.bit_and(bits,1f64);
            bits=n.right(bits,1f64);
            limit=limit/2f64;
        }
        if den>1f64 && n.bit_and(num,1f64)==0f64 {
            num=num/2f64;
            den=den/2f64;
        }
    }
    let amount=clamp(clamp((dark-start)/(1f64-start))*count-rank);
    let at=indexValue/count+jitter*0.12f64*m.sin(num*6.3f64+seed)/den;
    let half=width*(0.78f64+0.22f64*raised.mapHash(indexValue+family*71f64,seed))*0.5f64;
    return r.point(at,half,amount);
}
pub fn mapCoord(indexValue:f64,size:f64)->f64 {return (indexValue+0.5f64)/size;}
pub fn hatchPhase(u:f64,v:f64,wood:Bool,jitter:f64,seed:f64)->r.Point {
    let wave=if wood {0.045f64} else {0.012f64};
    let offset=wave*m.sin(2f64*r.pi()*u)*(1f64+jitter*m.sin(4f64*r.pi()*v+seed));
    return r.point(v+offset,u+offset,u+v+offset);
}
fn lines(marks:List<r.Point>,q:f64,size:f64,scale:f64)->f64 {
    var result:f64=0f64;
    for line in marks {
        let dist=m.abs(raised.fract(q-line.x+0.5f64)-0.5f64)*size/scale;
        result=m.max(result,line.z*(1f64-smooth(line.y-0.45f64,line.y+0.45f64,dist)));
    }
    return result;
}
pub fn hatchPixel(a:List<r.Point>,b:List<r.Point>,c:List<r.Point>,q:r.Point,size:f64,wood:Bool)->f64 {
    let first=lines(a,q.x,size,1f64);
    let second=lines(b,q.y,size,1f64);
    let third=lines(c,q.z,size,1.4142135623730951f64);
    let value=m.max(first,m.max(second,third));
    return if wood {1f64-value} else {value};
}

pub fn layoutShape(count:f64,styles:f64,rows:f64,anchors:f64,frames:f64)->Bool {
    return within(count,0f64,16777215f64) && styles<=16f64 && rows<=count && anchors==rows*3f64 && frames==rows*6f64;
}
pub fn compatible(version:f64,rows:f64,count:f64)->Bool {return version==1f64 && !(rows>count);}
pub fn rowOffset(row:f64,stride:f64)->f64 {return row*stride;}
pub fn rowAction(size:f64,flags:f64,brush:Bool)->f64 {
    let bits=n.round(flags);
    if size<=0f64 || n.bit_and(bits,33056f64)!=0f64 {return 0f64;}
    if brush && (size<1f64 || n.bit_and(bits,2271f64)!=0f64) {return -1f64;}
    return 1f64;
}
pub fn curveRow(marker:f64,flags:f64,a:f64,b:f64)->Bool {
    let code=-161291.375f64-marker;
    let packed=-marker-1048576f64;
    let direct=floor(code)==code && within(code,0f64,5f64);
    let hard=floor(packed)==packed && within(packed,4f64,4194302f64) && n.bit_and(packed,3f64)<3f64;
    return (direct || hard) && n.bit_and(flags,15f64)==0f64 && a>0f64 && b>0f64;
}
pub fn curveNormal(axis:r.Point)->r.Point {
    let helper=if m.abs(axis.z)<0.8f64 {r.point(0f64,0f64,1f64)} else {r.point(0f64,1f64,0f64)};
    return r.cross(axis,helper);
}
pub fn frameAxes(normal:r.Point,brush:Bool,axis:r.Point,contour:Bool)->r.Matrix {
    let v=unit3(normal);
    let helper=if m.abs(v.x)<0.8f64 {r.point(1f64,0f64,0f64)} else {r.point(0f64,1f64,0f64)};
    let u=if brush {brushTangent(axis,v,contour)} else {unit3(r.cross(helper,v))};
    let w=if brush {unit3(v)} else {v};
    return r.Matrix {x:u,y:r.cross(w,u),z:w,};
}

pub fn leading(asc:f64,desc:f64,gap:f64,scale:f64)->f64 {return (asc-desc+gap)*scale;}
pub fn lineMetrics(cursor:f64,tracking:f64,align:f64,line:f64,height:f64)->r.Point {
    let width=m.max(0f64,cursor-tracking);
    let shift=if align==1f64 {-width/2f64} else {if align==2f64 {-width} else {0f64}};
    return r.point(width,shift,-line*height);
}
pub fn advance(width:f64,scale:f64,tab:Bool)->f64 {return width*scale*(if tab {4f64} else {1f64});}
pub fn cursor(x:f64,width:f64,tracking:f64)->f64 {return x+(width+tracking);}
pub fn height(asc:f64,desc:f64,scale:f64,line:f64,spacing:f64)->f64 {return (asc-desc)*scale+line*spacing;}
pub fn rotation(p:r.Point)->r.Matrix {
    let a=m.cos(p.x);
    let b=m.sin(p.x);
    let c=m.cos(p.y);
    let d=m.sin(p.y);
    let e=m.cos(p.z);
    let f=m.sin(p.z);
    let x=r.axes(r.point(1f64,0f64,0f64),r.point(0f64,a,-b),r.point(0f64,b,a));
    let y=r.axes(r.point(c,0f64,d),r.point(0f64,1f64,0f64),r.point(-d,0f64,c));
    let z=r.axes(r.point(e,-f,0f64),r.point(f,e,0f64),r.point(0f64,0f64,1f64));
    return r.multiply(y,r.multiply(x,z));
}
pub fn scrambleIndex(i:f64,time:f64,start:f64,stagger:f64,duration:f64,rate:f64,seed:f64,count:f64)->f64 {
    let local=time-start-i*stagger;
    if local<0f64 || local>=duration {return -1f64;}
    let x=i*65537f64+floor(local*rate);
    return n.remainder(raised.glyphHash(x,seed),count);
}
pub fn progress(i:f64,count:f64,reverse:Bool,time:f64,start:f64,stagger:f64,duration:f64)->f64 {
    let order=if reverse {count-1f64-i} else {i};
    return clamp((time-start-order*stagger)/duration);
}
pub fn fit(length:f64,width:f64)->f64 {return length/m.max(width,1e-8f64);}
pub fn travel(offset:f64,x:f64,anchor:f64,width:f64,factor:f64)->f64 {return offset+(x-anchor+width/2f64)*factor;}
pub fn wrap(d:f64,length:f64)->f64 {return n.remainder(n.remainder(d,length)+length,length);}
pub fn onPath(v:f64,t:f64,width:f64,factor:f64,normal:f64,y:f64)->f64 {return v-t*width*factor/2f64+normal*y*factor;}
pub fn shift(basis:r.Matrix,offset:r.Point)->r.Point {return r.apply(basis,offset);}
pub fn position(global:r.Matrix,p:r.Point,origin:r.Point,scale:f64)->r.Point {return r.add(origin,r.scale(r.apply(global,p),scale));}
fn scaleRow(row:r.Point,s:r.Point,scale:f64,factor:f64)->r.Point {
    return r.scale(r.scale(r.point(row.x*s.x,row.y*s.y,row.z*s.z),scale),factor);
}
pub fn glyphAxes(global:r.Matrix,basis:r.Matrix,turn:r.Point,s:r.Point,scale:f64,factor:f64)->r.Matrix {
    let a=r.multiply(global,r.multiply(basis,rotation(turn)));
    return r.axes(scaleRow(a.x,s,scale,factor),scaleRow(a.y,s,scale,factor),scaleRow(a.z,s,scale,factor));
}
pub fn bitmapCell(x:f64,y:f64,baseline:f64)->r.Point {return r.point(x+1f64,baseline-y-1f64,baseline-y);}
pub fn rasterLow(v:f64,k:f64)->f64 {return floor(v*k);}
pub fn rasterHigh(v:f64,k:f64)->f64 {let x=v*k; let y=0f64-x; let z=floor(y); return -z;}
pub fn rasterSize(hi:f64,lo:f64,pad:f64)->f64 {return m.max(1f64,hi-lo+pad*2f64);}
pub fn rasterBudget(width:f64,height:f64,samples:f64,count:f64)->Bool {
    return width*height<=4194304f64 && height*samples*count<=64000000f64;
}
pub fn scanY(top:f64,y:f64,pad:f64,sy:f64,samples:f64,k:f64)->f64 {
    return raised.scanY([0f64,top],y,pad,sy,samples,k);
}
pub fn crossing(ax:f64,ay:f64,bx:f64,by:f64,y:f64,k:f64,lo:f64,pad:f64,samples:f64)->f64 {
    return (((bx-ax)*(y-ay)/(by-ay)+ax)*k-lo+pad)*samples;
}
pub fn span(start:f64,end:f64,width:f64,samples:f64)->XY {
    return XY {x:m.max(0f64,rasterHigh(start-0.5f64,1f64)),y:m.min(width*samples,rasterHigh(end-0.5f64,1f64)),};
}
pub fn rgbBytes(color:f64)->r.Point {
    return r.point(n.unsigned_right(color,16f64),n.bit_and(n.unsigned_right(color,8f64),255f64),n.bit_and(color,255f64));
}
pub fn alpha(hits:f64,samples:f64)->f64 {return n.round(hits/(samples*samples)*255f64);}
pub fn textScale(size:f64,units:f64)->f64 {
    return raised.textScale(size,raised.Shape_textScale_0 {unitsPerEm:units,});
}

record Drawn {points:List<List<f64>>,remaining:f64,}
fn length2(a:List<f64>,b:List<f64>)->f64 {
    return m.hypot(a.at_or(0,0f64)-b.at_or(0,0f64),a.at_or(1,0f64)-b.at_or(1,0f64));
}
fn perimeter(loop:List<List<f64>>)->f64 {
    var sum:f64=0f64;
    var i:u32=0;
    for p in loop {
        let q=loop.at_or(rem_or(i+1,length(loop),0),p);
        sum=sum+length2(p,q);
        i=i+1;
    }
    return sum;
}
fn drawLoop(loop:List<List<f64>>,remaining:f64)->Drawn {
    var points:Buffer<List<f64>>=Buffer.empty();
    var left:f64=remaining;
    var i:u32=0;
    for a in loop {
        if i==0 {points=points.push(a);}
        if left>0f64 {
            let b=loop.at_or(rem_or(i+1,length(loop),0),a);
            let len=length2(b,a);
            if len>0f64 {
                let t=m.min(1f64,left/len);
                points=points.push(a.map_indexed(fn(k)=>fn(v)=>interpolate(v,b.at_or(k,0f64),t)));
                left=left-len*t;
            }
        }
        i=i+1;
    }
    return Drawn{points:points.freeze(),remaining:left};
}
pub fn strokes(loops:List<List<List<f64>>>,progress:f64)->List<List<List<f64>>> {
    var total:f64=0f64;
    for loop in loops {total=total+perimeter(loop);}
    var left:f64=total*progress;
    var out:Buffer<List<List<f64>>>=Buffer.empty();
    for loop in loops {
        if left>0f64 {
            let result=drawLoop(loop,left);
            if length(result.points)>1 {out=out.push(result.points);}
            left=result.remaining;
        }
    }
    return out.freeze();
}
record Curve {a:XY,b:XY,c:XY,d:XY,cubic:Bool,flat:Bool,}
record Pass {curves:List<Curve>,changed:Bool,}
fn refine(curves:List<Curve>,tolerance:f64)->Pass {
    var result:Buffer<Curve>=Buffer.empty();
    var changed:Bool=false;
    for q in curves {
        if q.flat {result=result.push(q);}
        else {
            let s=subdivide(q.a,q.b,q.c,q.d,q.cubic,tolerance,0f64);
            if s.flat {result=result.push(Curve{..q,flat:true});}
            else {
                changed=true;
                let left=if q.cubic {s.abc} else {s.ab};
                let right=if q.cubic {s.bcd} else {s.cd};
                result=result.push(Curve{a:q.a,b:s.ab,c:left,d:s.center,cubic:q.cubic,flat:false});
                result=result.push(Curve{a:s.center,b:right,c:s.cd,d:q.d,cubic:q.cubic,flat:false});
            }
        }
    }
    return Pass{curves:result.freeze(),changed:changed};
}
pub fn curvePoints(a:XY,b:XY,c:XY,d:XY,cubic:Bool,tolerance:f64)->List<XY> {
    let start=Curve{a:a,b:b,c:c,d:d,cubic:cubic,flat:false};
    var state:Pass=Pass{curves:[start],changed:true};
    for depth in 0..18 {
        if state.changed && length(state.curves)<=200000 {state=refine(state.curves,tolerance);}
    }
    return state.curves.map(fn(q)=>q.d);
}

pub fn pigmentIndex(c:r.Point,colors:List<r.Point>,position:r.Point,seed:f64)->u32 {
    var best:f64=f64_from_bits(9218868437227405312);
    var first:u32=0;
    var i:u32=0;
    for color in colors {
        let d=colorError(c,color);
        if d<best {best=d;first=i;}
        i=i+1;
    }
    let base=colors.at_or(first,r.zero());
    var second:u32=first;
    var t:f64=0f64;
    var j:u32=0;
    for color in colors {
        let result=pigment(c,base,color);
        if result.x!=0f64 && result.z<best {best=result.z;second=j;t=result.y;}
        j=j+1;
    }
    return if dither(position,seed,t) {second} else {first};
}
record Zone {at:r.Point,radius:f64,strength:f64,}
pub fn importance(position:r.Point,normal:r.Point,views:List<r.Point>,band:f64,zones:List<Zone>,bend:f64,curvature:f64,value:f64)->f64 {
    var edge:f64=0f64;
    for v in views {edge=m.max(edge,silhouette(normal,v,band));}
    var result:f64=detail(bend,curvature,edge,value);
    for z in zones {result=m.max(result,zone(position,z.at,z.radius,z.strength));}
    return result;
}
record Art {size:u32,style:u32,width:f64,jitter:f64,seed:f64,}
fn family(spec:Art,k:f64,dark:f64)->List<r.Point> {
    let amount=wrapping_shr(spec.size,2);
    if spec.style==0 && k>0f64 {return [];}
    var lines:Buffer<r.Point>=Buffer.empty();
    var i:f64=0f64;
    for unused in buffer_fill(amount,0).freeze() {
        let mark=lineMark(i,f64_from_u32(amount),k,spec.seed,spec.jitter,spec.width,dark);
        if mark.z>0f64 {lines=lines.push(mark);}
        i=i+1f64;
    }
    return lines.freeze();
}
fn dots(spec:Art,dark:f64)->List<r.Point> {
    if spec.style!=3 {return [];}
    let amount=wrapping_shr(spec.size,2);
    var marks:Buffer<r.Point>=Buffer.empty();
    var i:f64=0f64;
    for unused in buffer_fill(amount*amount,0).freeze() {
        let mark=dotMark(i,spec.seed,spec.width,dark);
        if mark.z>0f64 {marks=marks.push(mark);}
        i=i+1f64;
    }
    return marks.freeze();
}
fn scanDots(marks:List<r.Point>,v:f64,size:f64)->List<r.Point> {
    var out:Buffer<r.Point>=Buffer.empty();
    for mark in marks {if touchesRow(mark,v,size) {out=out.push(mark);}}
    return out.freeze();
}
record Plane {values:List<f64>,mean:f64,}
record Families {a:List<r.Point>,b:List<r.Point>,c:List<r.Point>,}
fn hatch(spec:Art,phases:List<r.Point>,f:Families)->List<f64> {
    return phases.map(fn(q)=>hatchPixel(f.a,f.b,f.c,q,f64_from_u32(spec.size),spec.style==2));
}
fn dotted(spec:Art,coords:List<f64>,marks:List<r.Point>)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    let size=f64_from_u32(spec.size);
    for y in coords {
        let row=scanDots(marks,y,size);
        for x in coords {out=out.push(dotPixel(row,x,y,size));}
    }
    return out.freeze();
}
fn plane(spec:Art,coords:List<f64>,phases:List<r.Point>,tone:f64)->Plane {
    let dark=if spec.style==2 {1f64-tone} else {tone};
    let values=if spec.style==3 {dotted(spec,coords,dots(spec,dark))} else {
        hatch(spec,phases,Families{a:family(spec,0f64,dark),b:family(spec,1f64,dark),c:family(spec,2f64,dark)})
    };
    let area=f64_from_u32(spec.size*spec.size);
    var mean:f64=0f64;
    for value in values {mean=m.fround(mean+value/area);}
    return Plane{values:values,mean:mean};
}
pub fn artwork(spec:Art)->List<Plane> {
    let coords=buffer_fill(spec.size,0f64).freeze().map_indexed(fn(i)=>fn(v)=>mapCoord(f64_from_u32(i),f64_from_u32(spec.size)));
    var phases:Buffer<r.Point>=Buffer.empty();
    if spec.style!=3 {
        for y in coords {
            for x in coords {phases=phases.push(hatchPhase(x,y,spec.style==2,spec.jitter,spec.seed));}
        }
    }
    let q=phases.freeze();
    return buffer_fill(6,0f64).freeze().map_indexed(fn(i)=>fn(v)=>plane(spec,coords,q,f64_from_u32(i+1)/7f64));
}
pub fn packMap(data:List<f64>,area:u32)->List<f64> {
    var out:Buffer<f64>=buffer_fill(length(data),0f64);
    for tone in 0..8 {
        let start=wrapping_shr(tone,2)*area*4+rem_or(tone,4,0);
        var i:u32=0;
        for unused in buffer_fill(area,0).freeze() {
            out=out.set(start+i*4,data.at_or(tone*area+i,0f64));
            i=i+1;
        }
    }
    return out.freeze();
}

record Plate {channel:f64,shape:f64,lo:f64,hi:f64,gamma:f64,gain:f64,invert:Bool,enabled:Bool,
    angle:f64,frequency:f64,u:f64,v:f64,opacity:f64,over:Bool,ink:r.Point,}
record Recipe {paper:r.Point,exposure:f64,lighting:f64,blackGeneration:f64,contrast:f64,dotGain:f64,
    grain:f64,grainScale:f64,seed:f64,strength:f64,spacing:f64,plates:List<Plate>,}
pub fn plateOrder(keys:List<f64>)->List<u32> {
    var result:Buffer<u32>=buffer_fill(length(keys),0);
    var i:u32=0;
    for key in keys {
        var rank:u32=0;
        var j:u32=0;
        for other in keys {
            if other<key || (other==key && j<i) {rank=rank+1;}
            j=j+1;
        }
        result=result.set(rank,i);
        i=i+1;
    }
    return result.freeze();
}
fn exposeColor(p:Recipe,c:r.Point,light:f64)->r.Point {
    return r.point(expose(c.x,p.paper.x,p.exposure,p.lighting,light),expose(c.y,p.paper.y,p.exposure,p.lighting,light),expose(c.z,p.paper.z,p.exposure,p.lighting,light));
}
fn separatePlate(p:Recipe,q:Plate,c:r.Point)->f64 {
    if !q.enabled {return 0f64;}
    let value=channel(c,p.blackGeneration,q.channel);
    return area(value,p.contrast,q.invert,q.lo,q.hi,q.gamma,q.gain,p.dotGain);
}
pub fn separate(p:Recipe,rgb:r.Point,light:f64)->List<f64> {
    let c=exposeColor(p,rgb,light);
    return p.plates.map(fn(q)=>separatePlate(p,q,c));
}
fn compositeInk(base:r.Point,paper:r.Point,q:Plate,a:f64)->r.Point {
    return r.point(blend(base.x,paper.x,q.ink.x,a,q.opacity,q.over),blend(base.y,paper.y,q.ink.y,a,q.opacity,q.over),blend(base.z,paper.z,q.ink.z,a,q.opacity,q.over));
}
record Printed {result:r.Point,error:u32,}
pub fn printColor(p:Recipe,rgb:r.Point,u:f64,v:f64,footprint:f64,light:f64)->Printed {
    let c=exposeColor(p,r.scale(rgb,illuminate(1f64,p.lighting,light)),1f64);
    let x=u/p.spacing;
    let y=v/p.spacing;
    let width=footprint/p.spacing;
    var out:r.Point=r.scale(p.paper,grain(x,y,p.grainScale,p.seed,width,p.grain));
    var error:u32=0;
    for q in p.plates {
        let pos=plate(x,y,q.angle,q.frequency,q.u,q.v,width);
        if error==0 {
            if m.abs(pos.x)>1e12f64 || m.abs(pos.y)>1e12f64 {error=1;}
            else {if pos.z>1e6f64 {error=2;}}
        }
        let a=mark(q.shape,pos.x,pos.y,separatePlate(p,q,c),pos.z);
        out=compositeInk(out,p.paper,q,a);
    }
    let result=r.point(clamp(mix(rgb.x,out.x,p.strength)),clamp(mix(rgb.y,out.y,p.strength)),clamp(mix(rgb.z,out.z,p.strength)));
    return Printed{result:result,error:error};
}

record Command {kind:u32,a:XY,b:XY,c:XY,}
record Outline {points:List<XY>,used:u32,overflow:Bool,}
fn commandPoints(last:XY,cmd:Command,tolerance:f64)->List<XY> {
    if cmd.kind==2 {return curvePoints(last,cmd.a,cmd.a,cmd.b,false,tolerance);}
    if cmd.kind==3 {return curvePoints(last,cmd.a,cmd.b,cmd.c,true,tolerance);}
    return [cmd.a];
}
pub fn flattenLoop(commands:List<Command>,tolerance:f64,budget:u32)->Outline {
    var points:Buffer<XY>=Buffer.empty();
    var used:u32=0;
    var count:u32=0;
    var last:XY=XY{x:0f64,y:0f64};
    var overflow:Bool=false;
    for cmd in commands {
        let samples:List<XY>=if overflow {[]} else {commandPoints(last,cmd,tolerance)};
        for q in samples {
            used=used+1;
            overflow=count>=65536 || used>budget;
            if count==0 || distance(q.x,q.y,last.x,last.y)>1e-10f64 {
                points=points.push(q);
                count=count+1;
            }
            last=q;
        }
    }
    let result=points.freeze();
    let a=result.at_or(0,last);
    let b=result.at_or(if count>0 {count-1} else {0},last);
    let close=count>1 && distance(a.x,a.y,b.x,b.y)<1e-10f64;
    let size=if close {count-1} else {count};
    return Outline{points:if size>=3 {result.take(size)} else {[]},used:used,overflow:overflow};
}
