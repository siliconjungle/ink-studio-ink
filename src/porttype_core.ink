module StudioPrint;
import "porttype_raised.ink" as raised;
import "porttype_font.ink" as sf;
import "porttype_assets.ink" as assets;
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

record StrokePoint {source:u32,coords:List<f64>,}
record Stroke {loop:u32,points:List<StrokePoint>,}
record Drawn {points:List<StrokePoint>,remaining:f64,}
fn length2(a:List<f64>,b:List<f64>)->f64 {
    return m.hypot(a.at_or(0,f64_from_bits(9221120237041090560))-b.at_or(0,f64_from_bits(9221120237041090560)),a.at_or(1,f64_from_bits(9221120237041090560))-b.at_or(1,f64_from_bits(9221120237041090560)));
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
    var points:Buffer<StrokePoint>=Buffer.empty();
    var left:f64=remaining;
    var i:u32=0;
    for a in loop {
        if i==0 {points=points.push(StrokePoint{source:i,coords:a});}
        if left>0f64 {
            let b=loop.at_or(rem_or(i+1,length(loop),0),a);
            let len=length2(b,a);
            if len>0f64 {
                let t=m.min(1f64,left/len);
                let coords=a.map_indexed(fn(k)=>fn(v)=>interpolate(v,b.at_or(k,f64_from_bits(9221120237041090560)),t));
                points=points.push(StrokePoint{source:i,coords:coords});
                left=left-len*t;
            }
        }
        i=i+1;
    }
    return Drawn{points:points.freeze(),remaining:left};
}
pub fn strokes(loops:List<List<List<f64>>>,progress:f64)->List<Stroke> {
    var total:f64=0f64;
    for loop in loops {total=total+perimeter(loop);}
    var left:f64=total*progress;
    var out:Buffer<Stroke>=Buffer.empty();
    var index:u32=0;
    for loop in loops {
        if !(left<=0f64) {
            let result=drawLoop(loop,left);
            if length(result.points)>1 {out=out.push(Stroke{loop:index,points:result.points});}
            left=result.remaining;
        }
        index=index+1;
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
record LoopState {used:u32,count:u32,last:XY,overflow:Bool,}
pub fn flattenLoop(commands:List<Command>,tolerance:f64,budget:u32)->Outline {
    var points:Buffer<XY>=Buffer.empty();
    var state:LoopState=LoopState{used:0,count:0,last:XY{x:0f64,y:0f64},overflow:false};
    for cmd in commands {
        let samples:List<XY>=if state.overflow {[]} else {commandPoints(state.last,cmd,tolerance)};
        for q in samples {
            if !state.overflow {
                let full=state.count>=65536 || state.used>=budget;
                let add=!full && (state.count==0 || distance(q.x,q.y,state.last.x,state.last.y)>1e-10f64);
                if add {points=points.push(q);}
                state=LoopState{last:q,count:if add {state.count+1} else {state.count},used:state.used+1,overflow:full};
            }
        }
    }
    return finishLoop(points.freeze(),state.last,state.count,state.used,state.overflow);
}
fn finishLoop(result:List<XY>,last:XY,count:u32,used:u32,overflow:Bool)->Outline {
    let a=result.at_or(0,last);
    let b=result.at_or(if count>0 {count-1} else {0},last);
    let close=count>1 && distance(a.x,a.y,b.x,b.y)<1e-10f64;
    let size=if close {count-1} else {count};
    return Outline{points:if size>=3 {result.take(size)} else {[]},used:used,overflow:overflow};
}

record Metric {advance:f64,kern:f64,tab:Bool,}
record GlyphPosition {x:f64,y:f64,advance:f64,line:u32,}
record Line {width:f64,baseline:f64,}
record Layout {glyphs:List<GlyphPosition>,lines:List<Line>,width:f64,height:f64,}
record TextSpec {scale:f64,tracking:f64,align:f64,leading:f64,ascender:f64,descender:f64,}
record TextRow {positions:List<GlyphPosition>,metrics:Line,}
fn placeRow(row:List<Metric>,p:TextSpec,line:u32)->TextRow {
    let baseline=-f64_from_u32(line)*p.leading;
    var x:f64=0f64;
    var out:Buffer<GlyphPosition>=Buffer.empty();
    for g in row {
        x=x+g.kern*p.scale;
        let step=advance(g.advance,p.scale,g.tab);
        out=out.push(GlyphPosition{x:x,y:baseline,advance:step,line:line});
        x=cursor(x,step,p.tracking);
    }
    let result=lineMetrics(x,if length(row)==0 {0f64} else {p.tracking},p.align,f64_from_u32(line),p.leading);
    let positioned=out.freeze().map(fn(g)=>GlyphPosition{..g,x:g.x+result.y});
    return TextRow{positions:positioned,metrics:Line{width:result.x,baseline:result.z}};
}
pub fn placeText(rows:List<List<Metric>>,p:TextSpec)->Layout {
    var lines:Buffer<Line>=Buffer.empty();
    var glyphs:Buffer<GlyphPosition>=Buffer.empty();
    var line:u32=0;
    var widest:f64=0f64;
    for row in rows {
        let placed=placeRow(row,p,line);
        for g in placed.positions {glyphs=glyphs.push(g);}
        lines=lines.push(placed.metrics);
        widest=m.max(widest,placed.metrics.width);
        line=line+1;
    }
    return Layout{glyphs:glyphs.freeze(),lines:lines.freeze(),width:widest,
        height:height(p.ascender,p.descender,p.scale,f64_from_u32(line)-1f64,p.leading)};
}
record Animation {time:f64,start:f64,stagger:f64,duration:f64,reverse:Bool,enabled:Bool,}
record Scramble {start:f64,stagger:f64,duration:f64,rate:f64,seed:f64,count:f64,}
record GlyphInput {index:f64,x:f64,y:f64,advance:f64,}
record Stage {global:r.Matrix,origin:r.Point,scale:f64,factor:f64,anchor:f64,offset:f64,path:f64,wrap:Bool,}
record Placement {progress:f64,substitute:f64,distance:f64,sample:f64,visible:Bool,}
pub fn textStage(angles:r.Point,origin:r.Point,scale:f64,width:f64,offset:f64,path:f64,wrapPath:Bool,fitted:Bool,xs:List<f64>)->Stage {
    var anchor:f64=xs.at_or(0,0f64);
    if fitted {for x in xs {anchor=m.min(anchor,x);}}
    let factor=if fitted {fit(path,width)} else {1f64};
    return Stage{global:rotation(angles),origin:origin,scale:scale,factor:factor,anchor:if fitted {anchor} else {0f64},
        offset:offset,path:path,wrap:wrapPath};
}
pub fn planGlyphs(glyphs:List<GlyphInput>,p:Stage,w:Animation,s:Scramble)->List<Placement> {
    let total=f64_from_u32(length(glyphs));
    var output:Buffer<Placement>=Buffer.empty();
    for g in glyphs {
        let reveal=if w.enabled {progress(g.index,total,w.reverse,w.time,w.start,w.stagger,w.duration)} else {1f64};
        let substitute=if s.count>0f64 {scrambleIndex(g.index,w.time,s.start,s.stagger,s.duration,s.rate,s.seed,s.count)} else {-1f64};
        let d=travel(p.offset,g.x,p.anchor,g.advance,p.factor);
        let sample=if p.wrap && p.path>0f64 {wrap(d,p.path)} else {d};
        output=output.push(Placement{progress:reveal,substitute:substitute,distance:d,sample:sample,visible:p.path==0f64 || p.wrap || within(d,0f64,p.path)});
    }
    return output.freeze();
}
record Adjust {delta:r.Point,turn:r.Point,scales:r.Point,}
pub fn glyphFrame(stage:Stage,basis:r.Matrix,base:r.Point,adjust:Adjust)->r.Transform {
    let local=r.add(base,shift(basis,adjust.delta));
    return r.Transform{axes:glyphAxes(stage.global,basis,adjust.turn,adjust.scales,stage.scale,stage.factor),
        offset:position(stage.global,local,stage.origin,stage.scale)};
}
pub fn plainFrames(stage:Stage,glyphs:List<GlyphInput>)->List<r.Transform> {
    let adjust=Adjust{delta:r.zero(),turn:r.zero(),scales:r.point(1f64,1f64,1f64)};
    return glyphs.map(fn(g)=>glyphFrame(stage,r.identity(),r.point(g.x*stage.factor,g.y*stage.factor,0f64),adjust));
}

record Raster {lo:XY,hi:XY,width:f64,height:f64,k:f64,padding:f64,samples:f64,valid:Bool,bounds:List<f64>,}
record ScanEdge {a:XY,b:XY,}
fn combineLoops(loops:List<List<XY>>)->List<XY> {
    var out:Buffer<XY>=Buffer.empty();
    for loop in loops {for p in loop {out=out.push(p);}}
    return out.freeze();
}
pub fn rasterSpec(loops:List<List<XY>>,k:f64,padding:f64,samples:f64)->Raster {
    let points=combineLoops(loops);
    let count=f64_from_u32(length(points));
    let first=points.at_or(0,XY{x:0f64,y:0f64});
    var x0:f64=first.x;
    var x1:f64=first.x;
    var y0:f64=first.y;
    var y1:f64=first.y;
    for p in points {
        x0=m.min(x0,p.x);
        x1=m.max(x1,p.x);
        y0=m.min(y0,p.y);
        y1=m.max(y1,p.y);
    }
    let lo=XY{x:rasterLow(x0,k),y:rasterLow(y0,k)};
    let hi=if count==0f64 {XY{x:1f64,y:1f64}} else {XY{x:rasterHigh(x1,k),y:rasterHigh(y1,k)}};
    let w=rasterSize(hi.x,lo.x,padding);
    let h=rasterSize(hi.y,lo.y,padding);
    let bounds=[(lo.x-padding)/k,(lo.y-padding)/k,(hi.x+padding)/k,(hi.y+padding)/k];
    return Raster{lo:lo,hi:hi,width:w,height:h,k:k,padding:padding,samples:samples,valid:rasterBudget(w,h,samples,count),bounds:bounds};
}
fn scanEdges(loops:List<List<XY>>)->List<ScanEdge> {
    var edges:Buffer<ScanEdge>=Buffer.empty();
    for loop in loops {
        var prev:XY=loop.at_or(length(loop)-1,XY{x:0f64,y:0f64});
        for p in loop {
            if p.y!=prev.y {edges=edges.push(ScanEdge{a:p,b:prev});}
            prev=p;
        }
    }
    return edges.freeze();
}
// Quantization and clipping are monotone, so sort subpixel offsets as integers.
// Each crossing changes at most two entries of the pixel coverage difference row.
fn events(edges:List<ScanEdge>,p:Raster,y:f64)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    for edge in edges {
        let a=edge.a;
        let b=edge.b;
        if (a.y>y)!=(b.y>y) {
            let x=crossing(a.x,a.y,b.x,b.y,y,p.k,p.lo.x,p.padding,p.samples);
            let at=m.min(p.width*p.samples,m.max(0f64,ceil(x-0.5f64)));
            out=out.push(n.uint32(at));
        }
    }
    return out.freeze().sort();
}
fn addEvents(difference:Buffer<f64>,offsets:List<u32>,samples:f64)->Buffer<f64> {
    var delta:Buffer<f64>=difference;
    var sign:f64=1f64;
    for pos in offsets {
        let x=floor(f64_from_u32(pos)/samples);
        let j=n.uint32(x);
        let off=f64_from_u32(pos)-x*samples;
        let now=delta.at_or(j,0f64)+sign*(samples-off);
        let next=delta.at_or(j+1,0f64)+sign*off;
        delta=delta.set(j,now);
        delta=delta.set(j+1,next);
        sign= -sign;
    }
    return delta;
}
fn coverageRow(edges:List<ScanEdge>,p:Raster,y:f64)->List<u32> {
    var delta:Buffer<f64>=buffer_fill(n.uint32(p.width)+2,0f64);
    for sy in 0..4 {
        if f64_from_u32(sy)<p.samples {
            let py=scanY(p.hi.y,y,p.padding,f64_from_u32(sy),p.samples,p.k);
            delta=addEvents(delta,events(edges,p,py),p.samples);
        }
    }
    var hits:f64=0f64;
    var result:Buffer<u32>=Buffer.empty();
    for d in delta.freeze().take(n.uint32(p.width)) {
        hits=hits+d;
        result=result.push(n.uint32(alpha(hits,p.samples)));
    }
    return result.freeze();
}
pub fn rasterBand(loops:List<List<XY>>,p:Raster,start:f64,rows:u32,color:f64)->List<u32> {
    let edges=scanEdges(loops);
    let rgb=rgbBytes(color);
    var output:Buffer<u32>=Buffer.empty();
    var y:f64=start;
    for unused in buffer_fill(rows,0).freeze() {
        for value in coverageRow(edges,p,y) {
            let mask:u32=if value==0 {0} else {1};
            output=output.push(n.uint32(rgb.x)*mask);
            output=output.push(n.uint32(rgb.y)*mask);
            output=output.push(n.uint32(rgb.z)*mask);
            output=output.push(value);
        }
        y=y+1f64;
    }
    return output.freeze();
}

record Boundary {a:u32,b:u32,}
record Trace {op:u32,x:f64,y:f64,}
fn boundary(bits:List<u32>,width:u32)->List<Boundary> {
    let stride=width+1;
    var edges:Buffer<Boundary>=Buffer.empty();
    var i:u32=0;
    for occupied in bits {
        if occupied!=0 {
            let x=rem_or(i,width,0);
            let a=i+n.uint32(floor(f64_from_u32(i)/f64_from_u32(width)));
            let b=a+stride;
            if bits.at_or(i+width,0)==0 {edges=edges.push(Boundary{a:b,b:b+1});}
            if x+1==width || bits.at_or(i+1,0)==0 {edges=edges.push(Boundary{a:b+1,b:a+1});}
            if i<width || bits.at_or(i-width,0)==0 {edges=edges.push(Boundary{a:a+1,b:a});}
            if x==0 || bits.at_or(i-1,0)==0 {edges=edges.push(Boundary{a:a,b:b});}
        }
        i=i+1;
    }
    return edges.freeze();
}
record Starts {first:List<u32>,second:List<u32>,}
fn starts(edges:List<Boundary>,size:u32)->Starts {
    let none=length(edges);
    var first:Buffer<u32>=buffer_fill(size,none);
    var second:Buffer<u32>=buffer_fill(size,none);
    var index:u32=0;
    for edge in edges {
        if first.at_or(edge.a,none)==none {first=first.set(edge.a,index);}
        else {second=second.set(edge.a,index);}
        index=index+1;
    }
    return Starts{first:first.freeze(),second:second.freeze()};
}
fn tracePoint(op:u32,vertex:u32,stride:u32,baseline:f64)->Trace {
    return Trace{op:op,x:f64_from_u32(rem_or(vertex,stride,0)),y:baseline-floor(f64_from_u32(vertex)/f64_from_u32(stride))};
}
record Walk {used:Buffer<u32>,result:Buffer<Trace>,cursor:u32,next:u32,start:u32,}
// At a shared corner select the earliest surviving directed edge.
fn stepWalk(s:Walk,edges:List<Boundary>,index:Starts,stride:u32,baseline:f64)->Walk {
    let none=length(edges);
    let opening=s.next==none;
    let id=if opening {s.cursor} else {s.next};
    let cursor=if opening {s.cursor+1} else {s.cursor};
    if s.used.at_or(id,1)!=0 {return Walk{..s,cursor:cursor};}
    let edge=edges.at_or(id,Boundary{a:0,b:0});
    let start=if opening {edge.a} else {s.start};
    var result:Buffer<Trace>=s.result;
    if opening {result=result.push(tracePoint(0,start,stride,baseline));}
    result=result.push(tracePoint(1,edge.b,stride,baseline));
    let used=s.used.set(id,1);
    let first=index.first.at_or(edge.b,none);
    let follow=if used.at_or(first,1)==0 {first} else {index.second.at_or(edge.b,none)};
    if edge.b==start {result=result.push(Trace{op:2,x:0f64,y:0f64});}
    return Walk{used:used,result:result,cursor:cursor,next:if edge.b==start {none} else {follow},start:start};
}
pub fn traceBitmap(bits:List<u32>,width:u32,height:u32,baseline:f64)->List<Trace> {
    let edges=boundary(bits,width);
    let none=length(edges);
    let index=starts(edges,(width+1)*(height+1));
    var state:Walk=Walk{used:buffer_fill(none,0),result:Buffer.empty(),cursor:0,next:none,start:0};
    // Each iteration consumes one edge or skips a used one.
    for unused in buffer_fill(none*2,0).freeze() {
        state=stepWalk(state,edges,index,width+1,baseline);
    }
    return state.result.freeze();
}

// Portable outline commands use M=0, L=1, Q=2, C=3, Z=4. The fixed
// arity constructors make the unused coordinates inaccessible to readers.
pub fn xy(x:f64,y:f64)->XY {return XY{x:x,y:y};}
pub fn move(x:f64,y:f64)->Command {return Command{kind:0,a:xy(x,y),b:xy(0f64,0f64),c:xy(0f64,0f64)};}
pub fn line(x:f64,y:f64)->Command {return Command{..move(x,y),kind:1};}
pub fn quadratic(a:XY,b:XY)->Command {return Command{kind:2,a:a,b:b,c:xy(0f64,0f64)};}
pub fn cubic(a:XY,b:XY,c:XY)->Command {return Command{kind:3,a:a,b:b,c:c};}
pub fn close()->Command {return Command{..move(0f64,0f64),kind:4};}
fn boundedPoint(p:XY)->Bool {return within(p.x,-1e9f64,1e9f64) && within(p.y,-1e9f64,1e9f64);}
fn commandError(cs:List<Command>)->String {
    if length(cs)>65536 {return "expected bounded M/L/Q/C/Z command arrays";}
    let code=sf.commands(cs.map(fn(c)=>c.kind));
    if code==1 {return "invalid outline command";}
    if code==2 {return "close each contour with Z";}
    if code==3 {return "outline must start with M";}
    var bad:Bool=false;
    for c in cs {
        bad=bad || (c.kind!=4 && !boundedPoint(c.a)) ||
            ((c.kind==2 || c.kind==3) && !boundedPoint(c.b)) || (c.kind==3 && !boundedPoint(c.c));
    }
    return if bad {"invalid outline command"} else {""};
}
pub fn flatten(cs:List<Command>,tolerance:f64)->Result<List<List<XY>>,String> {
    if !within(tolerance,1e-5f64,1e6f64) {return Err("invalid outline tolerance");}
    let issue=commandError(cs);
    if issue!="" {return Err(issue);}
    // Z ends the current contour. The overall budget counts even discarded
    // duplicates and degenerate loops, while each loop has its own point cap.
    var contours:Buffer<List<XY>>=Buffer.empty();
    var current:Buffer<Command>=Buffer.empty();
    var used:u32=0;
    var failed:Bool=false;
    for c in cs {
        if !failed {
            if c.kind==4 {
                let chain=flattenLoop(current.freeze(),tolerance,200000-used);
                failed=chain.overflow;
                used=used+chain.used;
                if length(chain.points)>0 {contours=contours.push(chain.points);}
                current=Buffer.empty();
            } else {current=current.push(c);}
        }
    }
    if failed {return Err("outline subdivision budget exceeded");}
    return Ok(contours.freeze());
}
pub fn strokePath(loops:List<List<List<f64>>>,amount:f64)->Result<List<Stroke>,String> {
    if !within(amount,0f64,1f64) {return Err("write-on progress must be 0..1");}
    return Ok(strokes(loops,amount));
}
pub fn checkedStrokes(loops:List<List<XY>>,amount:f64)->Result<List<Stroke>,String> {
    return strokePath(loops.map(fn(l)=>l.map(fn(p)=>[p.x,p.y])),amount);
}


// Ink strings use byte offsets. Advance by a complete scalar so a supplementary
// character occupies one position in the run and one animation delay.
fn byteWidth(s:String,i:u32)->u32 {
    let c=string_byte_at(s,i).fold(fn(v)=>v,fn(e)=>0);
    return choose(c<128,1,choose(c<224,2,choose(c<240,3,4)));
}
pub fn single(ch:String)->Bool {return string_byte_len(ch)==byteWidth(ch,0);}
pub fn characters(s:String)->List<String> {
    var out:Buffer<String>=Buffer.empty();
    var i:u32=0;
    for unused in buffer_fill(string_byte_len(s),0).freeze() {
        if i<string_byte_len(s) {
            let end=i+byteWidth(s,i);
            out=out.push(string_slice(s,i,end).fold(fn(v)=>v,fn(e)=>""));
            i=end;
        }
    }
    return out.freeze();
}
record FontMetrics {name:String,unitsPerEm:f64,ascender:f64,descender:f64,lineGap:f64,fallback:String,}
record Glyph {ch:String,id:String,numericId:Option<f64>,advance:f64,commands:List<Command>,}
record Pair {left:String,right:String,value:f64,}
record BitmapSource {bitmaps:List<Bitmap>,options:BitmapOptions,}
enum Provider {Dictionary,Atlas,Sans,Cells(BitmapSource),TrueType(sf.Face),}
record Font {provider:Provider,metrics:FontMetrics,glyphs:List<Glyph>,pairs:List<Pair>,}
pub fn metrics(units:f64,asc:f64,desc:f64)->FontMetrics {
    return FontMetrics{name:"Outline font",unitsPerEm:units,ascender:asc,descender:desc,lineGap:0f64,fallback:"?"};
}
pub fn letter(ch:String,advance:f64,commands:List<Command>)->Glyph {
    return Glyph{ch:ch,id:ch,numericId:None,advance:advance,commands:commands};
}
pub fn pair(left:String,right:String,value:f64)->Pair {return Pair{left:left,right:right,value:value};}
fn metricError(p:FontMetrics)->String {
    if !sf.validFont(p.unitsPerEm,p.ascender,p.descender) {return "invalid font metrics";}
    if !within(p.lineGap,0f64,1e6f64) {return "invalid line gap";}
    return "";
}
// Snapshot authored commands at construction. Advance, ID and pair values
// are checked on use, including when a glyph is selected as a fallback.
pub fn font(p:FontMetrics,glyphs:List<Glyph>,pairs:List<Pair>)->Result<Font,String> {
    var issue:String=metricError(p);
    for g in glyphs {if issue=="" {issue=commandError(g.commands);}}
    if issue!="" {return Err(issue);}
    return Ok(Font{provider:Provider.Dictionary,metrics:p,glyphs:glyphs,pairs:pairs});
}
// Pure function parameters cannot escape into a stored Font. Resolve the
// requested text, fallback and extra animation alphabet to a reusable value.
// Only pairs adjacent in this text are sampled, with breaks clearing context.
fn requested(chars:List<String>,extra:String,fallback:String)->List<String> {
    var keys:List<String>=[];
    let visible=chars.filter(fn(ch)=>ch!="\r" && ch!="\n");
    let space:List<String>=if length(visible.filter(fn(ch)=>ch=="\t"))>0 {[" "]} else {[]};
    for ch in visible.concat(space).concat(characters(extra)).concat([fallback]) {
        if length(keys.filter(fn(key)=>key==ch))==0 {keys=keys.concat([ch]);}
    }
    return keys;
}
fn requestedPairs(chars:List<String>)->List<Pair> {
    var out:Buffer<Pair>=Buffer.empty();
    var previous:String="";
    for ch in chars {
        if ch=="\r" || ch=="\n" {previous="";}
        else {
            if previous!="" {out=out.push(pair(previous,ch,0f64));}
            previous=ch;
        }
    }
    return out.freeze();
}
fn supplied(keys:List<String>,items:List<Option<Glyph>>)->List<Glyph> {
    var out:Buffer<Glyph>=Buffer.empty();
    var i:u32=0;
    for item in items {
        out=match item {
            Some(g)=>out.push(Glyph{..g,ch:keys.at_or(i,g.ch)}),
            None=>out,
        };
        i=i+1;
    }
    return out.freeze();
}
pub fn fontFor(text:String,extra:String,p:FontMetrics,provide:fn(String)->Option<Glyph>,
    adjust:fn(String,String)->f64)->Result<Font,String> {
    if string_byte_len(text)>16384 {return Err("expected a font and at most 4096 characters");}
    let chars=characters(text);
    if length(chars)>4096 {return Err("expected a font and at most 4096 characters");}
    let issue=metricError(p);
    if issue!="" {return Err(issue);}
    let keys=requested(chars,extra,p.fallback);
    let items=keys.map(fn(ch)=>provide(ch));
    let pairs=requestedPairs(chars).map(fn(k)=>pair(k.left,k.right,adjust(k.left,k.right)));
    return font(p,supplied(keys,items),pairs);
}
fn authoredGlyph(g:Glyph)->Result<Option<Glyph>,String> {
    if !within(g.advance,0f64,1e7f64) {return Err("invalid glyph advance");}
    if g.numericId.fold(fn(id)=>!within(id,-9007199254740991f64,9007199254740991f64) || floor(id)!=id,fn(e)=>false) {
        return Err("invalid glyph ID");
    }
    return Ok(Some(g));
}
fn dictionary(f:Font,ch:String)->Result<Option<Glyph>,String> {
    var found:Option<Glyph>=None;
    for g in f.glyphs {if g.ch==ch {found=Some(g);}}
    return found.fold(fn(g)=>authoredGlyph(g),fn(e)=>Ok(None));
}
// Keep the parsed face immutable. Decode glyphs on demand so unsupported
// characters can follow the same fallback path as dictionary-based fonts.
fn imported(face:sf.Face,name:String,overrides:List<Pair>)->Result<Font,String> {
    let p=FontMetrics{..metrics(face.unitsPerEm,face.ascender,face.descender),name:name,lineGap:face.lineGap};
    return Ok(Font{provider:Provider.TrueType(face),metrics:p,glyphs:[],pairs:overrides});
}
pub fn trueTypeWith(bytes:List<u32>,name:String,overrides:List<Pair>)->Result<Font,String> {
    return sf.read(bytes).fold(fn(face)=>imported(face,name,overrides),fn(e)=>Err(e));
}
pub fn trueType(bytes:List<u32>)->Result<Font,String> {return trueTypeWith(bytes,"TrueType",[]);}
fn trueTypeLetter(ch:String,shape:sf.Shape)->Result<Option<Glyph>,String> {
    var path:Buffer<Command>=Buffer.empty();
    for chain in sf.outlines(shape) {
        // The segment that closes the ring ends at the first on-curve point.
        let end=chain.at_or(length(chain)-1,sf.Segment{kind:0,x:0f64,y:0f64,u:0f64,v:0f64});
        let start=if end.kind==1 {move(end.x,end.y)} else {move(end.u,end.v)};
        path=path.push(start);
        for q in chain {
            let cmd=if q.kind==1 {line(q.x,q.y)} else {quadratic(xy(q.x,q.y),xy(q.u,q.v))};
            path=path.push(cmd);
        }
        path=path.push(close());
    }
    let cs=path.freeze();
    let issue=commandError(cs);
    if issue!="" {return Err(issue);}
    let g=Glyph{..letter(ch,shape.advance,cs),numericId:Some(f64_from_u32(shape.id))};
    return Ok(Some(g));
}
fn importedGlyph(face:sf.Face,ch:String,id:u32)->Result<Option<Glyph>,String> {
    if id==0 {return Ok(None);}
    return sf.readGlyph(face,id).fold(fn(shape)=>trueTypeLetter(ch,shape),fn(e)=>Err(e));
}
fn findGlyph(f:Font,ch:String)->Result<Option<Glyph>,String> {
    return match f.provider {
        Provider.Dictionary=>dictionary(f,ch),
        Provider.Atlas=>Ok(bitmapEntry(ch)),
        Provider.Sans=>Ok(Some(sansEntry(f,ch))),
        Provider.Cells(sheet)=>cellGlyph(sheet,ch),
        Provider.TrueType(face)=>sf.glyphId(face,ch).fold(fn(id)=>importedGlyph(face,ch,id),fn(e)=>Err(e)),
    };
}
pub fn canRead(f:Font,ch:String)->Result<Bool,String> {
    return findGlyph(f,ch).fold(fn(v)=>Ok(v!=None),fn(e)=>Err(e));
}
pub fn has(f:Font,ch:String)->Bool {return canRead(f,ch)==Ok(true);}
fn fallback(f:Font)->Result<Glyph,String> {
    let missing=letter(".notdef",f.metrics.unitsPerEm*0.6f64,[]);
    return findGlyph(f,f.metrics.fallback).fold(fn(found)=>Ok(found.fold(fn(g)=>g,fn(e)=>missing)),fn(e)=>Err(e));
}
pub fn glyph(f:Font,ch:String)->Result<Glyph,String> {
    if !single(ch) {return Err("expected one Unicode code point");}
    return findGlyph(f,ch).fold(fn(v)=>v.fold(fn(g)=>Ok(g),fn(e)=>fallback(f)),fn(e)=>Err(e));
}
fn kernValue(f:Font,left:String,right:String)->Result<f64,String> {
    var override:Option<f64>=None;
    for p in f.pairs {if p.left==left && p.right==right {override=Some(p.value);}}
    if override!=None {return Ok(override.fold(fn(v)=>v,fn(e)=>0f64));}
    return match f.provider {
        Provider.TrueType(face)=>sf.horizontal(face,left,right),
        Provider.Dictionary=>Ok(0f64),Provider.Atlas=>Ok(0f64),Provider.Sans=>Ok(0f64),Provider.Cells(sheet)=>Ok(0f64),
    };
}
pub fn kerning(f:Font,left:String,right:String)->Result<f64,String> {
    let value=kernValue(f,left,right);
    if value.fold(fn(v)=>!within(v,-1e9f64,1e9f64),fn(e)=>false) {return Err("invalid kerning");}
    return value;
}
pub fn outline(f:Font,ch:String,tolerance:Option<f64>)->Result<List<List<XY>>,String> {
    let tol=tolerance.fold(fn(v)=>v,fn(e)=>f.metrics.unitsPerEm/512f64);
    return glyph(f,ch).fold(fn(g)=>flatten(g.commands,tol),fn(e)=>Err(e));
}

record LayoutOptions {size:f64,tracking:f64,lineHeight:Option<f64>,align:String,kerning:Bool,}
record PlacedGlyph {index:u32,ch:String,glyph:Glyph,x:f64,y:f64,advance:f64,scale:f64,line:u32,}
record TextRun {font:Font,text:String,size:f64,glyphs:List<PlacedGlyph>,lines:List<Line>,width:f64,height:f64,}
pub fn layoutDefaults()->LayoutOptions {
    return LayoutOptions{size:1f64,tracking:0f64,lineHeight:None,align:"left",kerning:true};
}
fn positioned(index:u32,ch:String,g:Glyph,position:GlyphPosition,scale:f64)->PlacedGlyph {
    return PlacedGlyph{index:index,ch:ch,glyph:g,x:position.x,y:position.y,
        advance:position.advance,scale:scale,line:position.line};
}
pub fn layout(text:String,f:Font,o:LayoutOptions)->Result<TextRun,String> {
    if string_byte_len(text)>16384 {return Err("expected a font and at most 4096 characters");}
    let chars=characters(text);
    if length(chars)>4096 {return Err("expected a font and at most 4096 characters");}
    if !within(o.size,1e-5f64,1e5f64) || !within(o.tracking,-1e9f64,1e9f64) ||
        (o.align!="left" && o.align!="center" && o.align!="right") {return Err("invalid layout settings");}
    let p=f.metrics;
    let scale=textScale(o.size,p.unitsPerEm);
    let spacing=o.lineHeight.fold(fn(v)=>v,fn(e)=>leading(p.ascender,p.descender,p.lineGap,scale));
    if !within(spacing,1e-5f64,1e6f64) {return Err("invalid line height");}
    let align=choose(o.align=="center",1f64,choose(o.align=="right",2f64,0f64));
    let spec=TextSpec{scale:scale,tracking:o.tracking,align:align,leading:spacing,ascender:p.ascender,descender:p.descender};
    return arrange(chars,text,f,o,spec);
}
record Word {
    rows:Buffer<List<Metric>>,row:Buffer<Metric>,labels:Buffer<String>,entries:Buffer<Glyph>,
    previous:String,cr:Bool,issue:String,
}
fn letterMetric(f:Font,o:LayoutOptions,ch:String,state:Word)->Word {
    let tab=ch=="\t";
    let item=glyph(f,choose(tab," ",ch));
    let adjustment:Result<f64,String>=if state.previous!="" && o.kerning {kerning(f,state.previous,ch)} else {Ok(0f64)};
    let issue=item.fold(fn(v)=>adjustment.fold(fn(k)=>"",fn(e)=>e),fn(e)=>e);
    let g=item.fold(fn(v)=>v,fn(e)=>letter("",0f64,[]));
    let kern=adjustment.fold(fn(v)=>v,fn(e)=>0f64);
    let metric=Metric{advance:g.advance,tab:tab,kern:kern};
    return Word{rows:state.rows,row:state.row.push(metric),labels:state.labels.push(ch),
        entries:state.entries.push(g),previous:ch,cr:false,issue:issue};
}
fn arrange(chars:List<String>,text:String,f:Font,o:LayoutOptions,spec:TextSpec)->Result<TextRun,String> {
    var state:Word=Word{rows:Buffer.empty(),row:Buffer.empty(),labels:Buffer.empty(),entries:Buffer.empty(),
        previous:"",cr:false,issue:""};
    for ch in chars {
        if state.issue=="" {
            if ch=="\r" || ch=="\n" {
                if ch=="\n" && state.cr {state=Word{..state,cr:false};}
                else {
                    state=Word{rows:state.rows.push(state.row.freeze()),row:Buffer.empty(),labels:state.labels,
                        entries:state.entries,previous:"",cr:ch=="\r",issue:""};
                }
            } else {state=letterMetric(f,o,ch,state);}
        }
    }
    if state.issue!="" {return Err(state.issue);}
    let result=placeText(state.rows.push(state.row.freeze()).freeze(),spec);
    return Ok(finishRun(text,f,o,spec.scale,result,state.labels.freeze(),state.entries.freeze()));
}
fn finishRun(text:String,f:Font,o:LayoutOptions,scale:f64,result:Layout,names:List<String>,glyphs:List<Glyph>)->TextRun {
    let empty=letter("",0f64,[]);
    let placed=result.glyphs.map_indexed(fn(i)=>fn(v)=>positioned(i,names.at_or(i,""),glyphs.at_or(i,empty),v,scale));
    return TextRun{font:f,text:text,size:o.size,glyphs:placed,lines:result.lines,width:result.width,height:result.height};
}


record Bitmap {ch:String,bits:List<u32>,}
record BitmapOptions {name:String,width:u32,height:u32,baseline:f64,}
pub fn bitmapDefaults()->BitmapOptions {
    return BitmapOptions{name:"Bitmap",width:6,height:8,baseline:7f64};
}
fn traceCommand(point:Trace)->Command {
    if point.op==0 {return move(point.x,point.y);}
    return if point.op==1 {line(point.x,point.y)} else {close()};
}
fn tracedGlyph(b:Bitmap,o:BitmapOptions)->Glyph {
    let commands=traceBitmap(b.bits,o.width,o.height,o.baseline).map(fn(p)=>traceCommand(p));
    return letter(b.ch,f64_from_u32(o.width),commands);
}
pub fn bitmapFont(bitmaps:List<Bitmap>,o:BitmapOptions)->Result<Font,String> {
    let h=f64_from_u32(o.height);
    if o.width==0 || o.width>256 || o.height==0 || o.height>256 || !within(o.baseline,0f64,h) {
        return Err("invalid bitmap font");
    }
    let spec=FontMetrics{..metrics(h,o.baseline,o.baseline-h),name:o.name};
    let sheet=BitmapSource{bitmaps:bitmaps,options:o};
    return Ok(Font{provider:Provider.Cells(sheet),metrics:spec,glyphs:[],pairs:[]});
}
fn readCell(b:Bitmap,o:BitmapOptions)->Result<Option<Glyph>,String> {
    if length(b.bits)!=o.width*o.height {return Err("invalid bitmap glyph");}
    let shape=tracedGlyph(b,o);
    let issue=commandError(shape.commands);
    if issue!="" {return Err(issue);}
    return Ok(Some(shape));
}
fn cellGlyph(sheet:BitmapSource,ch:String)->Result<Option<Glyph>,String> {
    var found:Option<Bitmap>=None;
    for b in sheet.bitmaps {if b.ch==ch {found=Some(b);}}
    return found.fold(fn(b)=>readCell(b,sheet.options),fn(e)=>Ok(None));
}

record RasterOptions {pixelsPerEm:f64,padding:u32,samples:u32,color:u32,}
record Image {width:u32,height:u32,rgba:List<u32>,bounds:List<f64>,pixelsPerEm:f64,}
pub fn rasterDefaults()->RasterOptions {
    return RasterOptions{pixelsPerEm:32f64,padding:1,samples:1,color:0xffffff};
}
fn rasterize(loops:List<List<XY>>,k:f64,o:RasterOptions)->Result<Image,String> {
    let p=rasterSpec(loops,k,f64_from_u32(o.padding),f64_from_u32(o.samples));
    if !p.valid {return Err("glyph raster budget exceeded");}
    let height=n.uint32(p.height);
    let rgba=rasterBand(loops,p,0f64,height,f64_from_u32(o.color));
    return Ok(Image{width:n.uint32(p.width),height:height,rgba:rgba,bounds:p.bounds,pixelsPerEm:o.pixelsPerEm});
}
pub fn raster(f:Font,ch:String,o:RasterOptions)->Result<Image,String> {
    if !within(o.pixelsPerEm,1f64,2048f64) || o.padding>32 || o.color>0xffffff ||
        (o.samples!=1 && o.samples!=2 && o.samples!=4) {return Err("invalid glyph raster options");}
    let units=f.metrics.unitsPerEm;
    let tolerance=units/(o.pixelsPerEm*8f64);
    return outline(f,ch,Some(tolerance)).fold(fn(loops)=>rasterize(loops,o.pixelsPerEm/units,o),fn(e)=>Err(e));
}


// The inspection atlas stores two 24-bit words per 6 by 8 cell. Decode only
// requested glyphs, keeping the same row order and missing-character fallback.
pub fn bitmap()->Font {
    let spec=FontMetrics{..metrics(8f64,7f64,-1f64),name:"Bitmap"};
    return Font{provider:Provider.Atlas,metrics:spec,glyphs:[],pairs:[]};
}
fn bitmapIndex(code:u32)->u32 {
    if code>=32 && code<=126 {return code-32;}
    let codes=assets.codes();
    let end=length(codes);
    return repeat_until(end,end,fn(id)=>id!=end,fn(i)=>fn(id)=>choose(codes.at_or(i,0)==code,i,id));
}
fn bitmapEntry(ch:String)->Option<Glyph> {
    let index=bitmapIndex(sf.codepoint(ch));
    let lo=assets.lo();
    if index>=length(lo) {return None;}
    let a=lo.at_or(index,0);
    let b=assets.hi().at_or(index,0);
    var bits:Buffer<u32>=Buffer.empty();
    for i in 0..48 {
        let word=choose(i<24,a,b);
        bits=bits.push(wrapping_shr(word,rem_or(i,24,0))&1);
    }
    return Some(tracedGlyph(Bitmap{ch:ch,bits:bits.freeze()},bitmapDefaults()));
}

// Ink Sans design grid and pair metrics from p91-typography.js. Lowercase
// letters share the capital outlines but keep their original IDs and pairs.
fn polygon(coords:List<u32>)->List<Command> {
    var path:Buffer<Command>=Buffer.empty();
    var x:f64=0f64;
    var odd:Bool=false;
    for v in coords {
        if odd {
            let y=f64_from_u32(v);
            let cmd=if path.len()==0 {move(x,y)} else {line(x,y)};
            path=path.push(cmd);
        } else {x=f64_from_u32(v);}
        odd=!odd;
    }
    return path.push(close()).freeze();
}
fn arcTo(x:f64,y:f64,u:f64,v:f64)->Command {return quadratic(xy(x,y),xy(u,v));}
fn roundBox(x:f64,y:f64,w:f64,h:f64,radius:f64)->List<Command> {
    let right=x+w;
    let top=y+h;
    return [move(x+radius,y),line(right-radius,y),arcTo(right,y,right,y+radius),
        line(right,top-radius),arcTo(right,top,right-radius,top),line(x+radius,top),
        arcTo(x,top,x,top-radius),line(x,y+radius),arcTo(x,y,x+radius,y),close()];
}
fn sansCurves(ch:String)->List<Command> {
    if ch=="C" {
        return [move(580f64,545f64),arcTo(535f64,700f64,320f64,700f64),arcTo(0f64,700f64,0f64,350f64),
            arcTo(0f64,0f64,320f64,0f64),arcTo(535f64,0f64,580f64,155f64),line(470f64,195f64),
            arcTo(440f64,110f64,320f64,110f64),arcTo(115f64,110f64,115f64,350f64),
            arcTo(115f64,590f64,320f64,590f64),arcTo(440f64,590f64,470f64,505f64),close()];
    }
    if ch=="G" {
        return [move(580f64,545f64),arcTo(535f64,700f64,320f64,700f64),arcTo(0f64,700f64,0f64,350f64),
            arcTo(0f64,0f64,320f64,0f64),arcTo(485f64,0f64,580f64,90f64),line(580f64,365f64),
            line(315f64,365f64),line(315f64,260f64),line(470f64,260f64),line(470f64,155f64),
            arcTo(410f64,110f64,320f64,110f64),arcTo(115f64,110f64,115f64,350f64),
            arcTo(115f64,590f64,320f64,590f64),arcTo(440f64,590f64,470f64,505f64),close()];
    }
    if ch=="J" {
        return [move(470f64,700f64),line(580f64,700f64),line(580f64,210f64),arcTo(580f64,0f64,300f64,0f64),
            arcTo(0f64,0f64,0f64,230f64),line(110f64,230f64),arcTo(110f64,110f64,300f64,110f64),
            arcTo(470f64,110f64,470f64,230f64),close()];
    }
    if ch=="S" {
        return [move(570f64,550f64),arcTo(550f64,700f64,300f64,700f64),arcTo(0f64,700f64,0f64,500f64),
            arcTo(0f64,350f64,270f64,300f64),arcTo(470f64,265f64,470f64,200f64),arcTo(470f64,105f64,290f64,105f64),
            arcTo(115f64,105f64,110f64,215f64),line(0f64,215f64),arcTo(0f64,0f64,290f64,0f64),
            arcTo(580f64,0f64,580f64,205f64),arcTo(580f64,365f64,300f64,410f64),arcTo(110f64,440f64,110f64,510f64),
            arcTo(110f64,595f64,300f64,595f64),arcTo(450f64,595f64,460f64,550f64),close()];
    }
    return [move(0f64,700f64),line(110f64,700f64),line(110f64,230f64),arcTo(110f64,110f64,290f64,110f64),
        arcTo(470f64,110f64,470f64,230f64),line(470f64,700f64),line(580f64,700f64),
        line(580f64,230f64),arcTo(580f64,0f64,290f64,0f64),arcTo(0f64,0f64,0f64,230f64),close()];
}

pub fn sans()->Font {
    let spec=FontMetrics{..metrics(1000f64,750f64,-150f64),name:"Ink Sans",lineGap:150f64};
    let o=roundBox(0f64,0f64,580f64,700f64,260f64).concat(roundBox(115f64,110f64,350f64,480f64,160f64));
    let bowl=roundBox(110f64,400f64,350f64,190f64,60f64);
    let dot=polygon([0,0,110,0,110,110,0,110]);
    let letters=[
        letter(" ",330f64,[]),
        letter("A",680f64,polygon([0,0,230,700,350,700,580,0,460,0,410,160,170,160,120,0])
            .concat(polygon([200,265,380,265,290,555]))),
        letter("B",680f64,roundBox(0f64,0f64,580f64,700f64,170f64)
            .concat(roundBox(110f64,110f64,345f64,195f64,65f64)).concat(roundBox(110f64,405f64,345f64,185f64,65f64))),
        letter("C",680f64,sansCurves("C")),
        letter("D",680f64,roundBox(0f64,0f64,580f64,700f64,250f64).concat(roundBox(110f64,110f64,345f64,480f64,150f64))),
        letter("E",680f64,polygon([0,0,0,700,560,700,560,590,110,590,110,410,490,410,490,300,110,300,110,110,560,110,560,0])),
        letter("F",680f64,polygon([0,0,0,700,560,700,560,590,110,590,110,410,480,410,480,300,110,300,110,0])),
        letter("G",680f64,sansCurves("G")),
        letter("H",680f64,polygon([0,0,0,700,110,700,110,410,470,410,470,700,580,700,580,0,470,0,470,300,110,300,110,0])),
        letter("I",230f64,polygon([0,0,110,0,110,700,0,700])),
        letter("J",680f64,sansCurves("J")),
        letter("K",680f64,polygon([0,0,0,700,110,700,110,360,430,700,580,700,300,400,600,0,455,0,220,315,110,200,110,0])),
        letter("L",680f64,polygon([0,0,0,700,110,700,110,110,560,110,560,0])),
        letter("M",720f64,polygon([0,0,0,700,120,700,310,335,500,700,620,700,620,0,510,0,510,485,310,125,110,485,110,0])),
        letter("N",680f64,polygon([0,0,0,700,120,700,470,190,470,700,580,700,580,0,460,0,110,510,110,0])),
        letter("O",680f64,o),
        letter("P",680f64,polygon([0,0,0,700,380,700,580,590,580,400,380,290,110,290,110,0]).concat(bowl)),
        letter("Q",680f64,o.concat([move(360f64,160f64),line(460f64,170f64),line(635f64,-100f64),line(510f64,-100f64),close()])),
        letter("R",680f64,polygon([0,0,0,700,380,700,580,590,580,400,385,290,610,0,470,0,250,290,110,290,110,0]).concat(bowl)),
        letter("S",680f64,sansCurves("S")),
        letter("T",680f64,polygon([0,590,0,700,600,700,600,590,355,590,355,0,245,0,245,590])),
        letter("U",680f64,sansCurves("U")),
        letter("V",680f64,polygon([0,700,120,700,290,155,460,700,580,700,350,0,230,0])),
        letter("W",920f64,polygon([0,700,115,700,225,180,355,700,465,700,595,180,705,700,820,700,650,0,535,0,410,510,285,0,170,0])),
        letter("X",680f64,polygon([0,0,220,350,0,700,135,700,290,445,445,700,580,700,360,350,580,0,445,0,290,255,135,0])),
        letter("Y",680f64,polygon([0,700,130,700,300,405,470,700,600,700,355,290,355,0,245,0,245,290])),
        letter("Z",680f64,polygon([0,0,0,95,430,590,0,590,0,700,580,700,580,605,150,110,580,110,580,0])),
        letter("-",460f64,polygon([0,290,360,290,360,390,0,390])),
        letter(".",230f64,dot),letter(":",230f64,dot.concat(polygon([0,390,110,390,110,500,0,500]))),
        letter("/",560f64,[move(0f64,-60f64),line(115f64,-60f64),line(480f64,760f64),line(365f64,760f64),close()])
    ];
    let pairs=[pair("A","V",-95f64),pair("A","W",-70f64),pair("A","Y",-95f64),pair("V","A",-95f64),
        pair("W","A",-70f64),pair("Y","A",-95f64),pair("T","A",-55f64),pair("L","T",-65f64),
        pair("L","V",-75f64),pair("L","Y",-80f64),pair("F","A",-35f64)];
    return Font{provider:Provider.Sans,metrics:spec,glyphs:letters,pairs:pairs};
}
fn upper(ch:String)->String {
    let code=sf.codepoint(ch);
    if code>=97 && code<=122 {
        return string_slice("ABCDEFGHIJKLMNOPQRSTUVWXYZ",code-97,code-96).fold(fn(v)=>v,fn(e)=>ch);
    }
    if ch=="ı" {return "I";}
    if ch=="ſ" {return "S";}
    return ch;
}
fn sansFallback(ch:String)->Glyph {
    let b=bitmapEntry(ch).fold(fn(v)=>v,fn(e)=>bitmapEntry("?").fold(fn(v)=>v,fn(missing)=>letter("?",6f64,[])));
    let cs=b.commands.map(fn(c)=>Command{..c,a:xy(c.a.x*100f64,c.a.y*100f64)});
    return letter(ch,b.advance*110f64,cs);
}
fn sansEntry(f:Font,ch:String)->Glyph {
    let key=upper(ch);
    var found:Option<Glyph>=None;
    for g in f.glyphs {if g.ch==key {found=Some(Glyph{..g,ch:ch,id:ch});}}
    return found.fold(fn(g)=>g,fn(missing)=>sansFallback(ch));
}
pub fn kitLayout(text:String,face:Option<Font>,options:LayoutOptions)->Result<TextRun,String> {
    return layout(text,face.fold(fn(f)=>f,fn(e)=>sans()),options);
}
