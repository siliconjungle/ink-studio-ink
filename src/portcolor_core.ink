module StudioColor;
import "portcolor_raised.ink" as k;
import "js_math.ink" as m;
import "js_number.ink" as n;

pub fn unit(x:f64)->Bool {return is_finite(x)&&x>=0f64&&x<=1f64;}
pub fn sat(x:f64)->f64 {return k.clamp(x);}
pub fn span(lo:f64,hi:f64)->f64 {return hi-lo;}
pub fn increasing(lo:f64,hi:f64)->Bool {return lo<hi&&is_finite(hi-lo);}
pub fn outside(x:f64,lo:f64,hi:f64)->Bool {
    let tolerance=3.552713678800501e-15f64*m.max(m.abs(lo),m.abs(hi));
    return x<lo-tolerance||x>hi+tolerance;
}
pub fn bound(x:f64,lo:f64,hi:f64)->f64 {return m.max(lo,m.min(hi,x));}
pub fn fraction(x:f64,lo:f64,width:f64)->f64 {return (x-lo)/width;}
pub fn scale(x:f64,lo:f64,width:f64)->f64 {return lo+width*x;}
pub fn linear(x:f64)->f64 {return k.decode(x);}
pub fn encoded(x:f64)->f64 {return k.encode(x);}
pub fn transform(r:f64,g:f64,b:f64,p3:Bool)->List<f64> {
    return if p3 {k.to_p3(r,g,b)} else {k.to_srgb(r,g,b)};
}
pub fn lab(r:f64,g:f64,b:f64)->List<f64> {
    let l=m.cbrt(0.4122214708f64*r+0.5363325363f64*g+0.0514459929f64*b);
    let mid=m.cbrt(0.2119034982f64*r+0.6806995451f64*g+0.1073969566f64*b);
    let s=m.cbrt(0.0883024619f64*r+0.2817188376f64*g+0.6299787005f64*b);
    return [0.2104542553f64*l+0.793617785f64*mid-0.0040720468f64*s,
        1.9779984951f64*l-2.428592205f64*mid+0.4505937099f64*s,
        0.0259040371f64*l+0.7827717662f64*mid-0.808675766f64*s];
}
fn rgb(light:f64,u:f64,v:f64,chroma:f64)->List<f64> {
    let a=u*chroma; let b=v*chroma;
    let l=m.pow(light+0.3963377774f64*a+0.2158037573f64*b,3f64);
    let mid=m.pow(light-0.1055613458f64*a-0.0638541728f64*b,3f64);
    let s=m.pow(light-0.0894841775f64*a-1.291485548f64*b,3f64);
    return [4.0767416621f64*l-3.3077115913f64*mid+0.2309699292f64*s,
        -1.2684380046f64*l+2.6097574011f64*mid-0.3413193965f64*s,
        -0.0041960863f64*l-0.7034186147f64*mid+1.707614701f64*s];
}
fn inside(x:f64)->Bool {return x>= -1e-8f64&&x<=1.00000001f64;}
fn valid(c:List<f64>)->Bool {
    return inside(c.at_or(0,0f64))&&inside(c.at_or(1,0f64))&&inside(c.at_or(2,0f64));
}
fn display(x:f64)->f64 {return sat(k.encode(x));}
pub fn gamut(light:f64,a:f64,b:f64)->List<f64> {
    var lo:f64=0f64; var hi:f64=1f64;
    if valid(rgb(light,a,b,hi)) {lo=hi;} else {
        for i in 0..19 {
            let middle=(lo+hi)*0.5f64;
            if valid(rgb(light,a,b,middle)) {lo=middle;} else {hi=middle;}
        }
    }
    let c=rgb(light,a,b,lo);
    return [display(c.at_or(0,0f64)),display(c.at_or(1,0f64)),display(c.at_or(2,0f64))];
}
pub fn unpack(x:u32)->List<f64> {
    return [f64_from_u32(wrapping_shr(x,16))/255f64,f64_from_u32(wrapping_shr(x,8)&255)/255f64,f64_from_u32(x&255)/255f64];
}
pub fn pack(r:f64,g:f64,b:f64)->f64 {
    return n.round(r*255f64)*65536f64+n.round(g*255f64)*256f64+n.round(b*255f64);
}
pub fn luminance(r:f64,g:f64,b:f64)->f64 {return 0.30f64*r+0.55f64*g+0.15f64*b;}
pub fn midpoint(lo:u32,hi:u32)->u32 {return wrapping_shr(lo+hi,1);}
pub fn segment(points:List<f64>,value:f64,count:u32)->u32 {
    if count==0 {return 0;}
    var lo:u32=0; var hi:u32=count-1;
    for i in 0..32 {
        if lo<hi {
            let mid=midpoint(lo,hi);
            if points.at_or(mid,0f64)<value {lo=mid+1;} else {hi=mid;}
        }
    }
    return lo;
}
pub fn weight(mode:String,t:f64)->f64 {return k.weight(mode,t);}
pub fn mix(a:f64,b:f64,t:f64)->f64 {return k.mix(a,b,t);}
pub fn premul(x:f64,a:f64)->f64 {return x*a;}
pub fn rgba(a:f64,b:f64,t:f64,coverage:f64)->f64 {
    return if coverage==0f64 {0f64} else {mix(a,b,t)/coverage};
}
pub fn cycle(value:f64,lo:f64,hi:f64,period:f64)->f64 {
    let delta=value-lo;
    let phase=if is_finite(delta) {n.remainder(delta,period)/period} else {
        n.remainder(n.remainder(value,period)/period-n.remainder(lo,period)/period,1f64)
    };
    return mix(lo,hi,if phase<0f64 {phase+1f64} else {phase});
}
fn parameter(value:f64,a:f64,b:f64)->f64 {
    var lo:f64=0f64; var hi:f64=1f64; var t:f64=value;
    for i in 0..40 {
        let q=1f64-t;
        let error=t*(3f64*q*(q*a+t*b)+t*t)-value;
        if m.abs(error)>1e-13f64 {
            if error<0f64 {lo=t;} else {hi=t;}
            let derivative=3f64*(q*q*a+2f64*q*t*(b-a)+t*t*(1f64-b));
            let guess=t-error/derivative;
            t=if guess>lo&&guess<hi {guess} else {(lo+hi)/2f64};
        }
    }
    return t;
}
pub fn bezier(x:f64,x1:f64,x2:f64,a:f64,b:f64,c:f64,d:f64)->f64 {
    return k.cubic(a,b,c,d,parameter(x,x1,x2));
}
pub fn lch(light:f64,a:f64,b:f64)->List<f64> {return [light,m.hypot(a,b),m.atan2(b,a)];}
pub fn blend(a:f64,b:f64,t:f64)->f64 {return k.lerp(a,b,t);}
pub fn polar(l1:f64,c1:f64,u:f64,l2:f64,c2:f64,v:f64,hue:String,t:f64)->List<f64> {
    let h1=if c1<1e-6f64 {v} else {u};
    let h2=if c2<1e-6f64 {u} else {v};
    let h=h1+k.angle(h1,h2,hue)*t;
    let c=blend(c1,c2,t);
    return gamut(blend(l1,l2,t),c*m.cos(h),c*m.sin(h));
}

pub fn size_ok(size:f64)->Bool {return size>=2f64&&size<=256f64&&floor(size)==size;}
pub fn rows(size:f64)->f64 {return size*size*size;}
pub fn axis(x:f64,lo:f64,width:f64,extent:f64)->f64 {return fraction(x,lo,width)*extent;}
pub fn cell(x:f64,extent:f64)->f64 {return bound(floor(x),0f64,extent-1f64);}
pub fn lattice(x:f64,y:f64,z:f64,size:f64,tri:Bool)->List<f64> {
    let extent=size-1f64;
    let r=cell(x,extent); let g=cell(y,extent); let b=cell(z,extent);
    let sr=3f64; let sg=size*sr; let sb=size*sg;
    let start=r*sr+g*sg+b*sb;
    let fx=x-r; let fy=y-g; let fz=z-b;
    if tri {return [start,fx,fy,fz,sr,sg,sb,sr+sg+sb];}
    let swap=fx<fy;
    let u=if swap {fy} else {fx}; let v=if swap {fx} else {fy};
    let first=if swap {sg} else {sr};
    let second=if v<fz {sb} else {if swap {sr} else {sg}};
    let mid=if v<fz {fz} else {v};
    let last=if v<fz {v} else {fz};
    return if u<mid {[start,mid,u,last,second,first,sb,sr+sg+sb]}
           else {[start,u,mid,last,first,second,sb,sr+sg+sb]};
}
pub fn tetra(x:f64,y:f64,z:f64,a:f64,b:f64,c:f64,d:f64)->f64 {
    return (1f64-x)*a+(x-y)*b+(y-z)*c+z*d;
}
pub fn tri_sample(x:f64,y:f64,z:f64,a:f64,b:f64,c:f64,d:f64,e:f64,f:f64,g:f64,h:f64)->f64 {
    return mix(mix(mix(a,b,x),mix(c,d,x),y),mix(mix(e,f,x),mix(g,h,x),y),z);
}

pub fn exposure(stops:f64)->f64 {return m.pow(2f64,stops);}
pub fn shift(degrees:f64)->f64 {return n.remainder(degrees,360f64)/60f64;}
pub fn rotate(r:f64,g:f64,b:f64,offset:f64)->List<f64> {
    let top=m.max(m.max(r,g),b); let low=m.min(m.min(r,g),b);
    let c=top-low;
    if c==0f64 {return [r,g,b];}
    let h=if top==r {(g-b)/c} else {if top==g {2f64+(b-r)/c} else {4f64+(r-g)/c}};
    let rotation=n.remainder(n.remainder(h+offset,6f64)+6f64,6f64);
    let mid=c*(1f64-m.abs(n.remainder(rotation,2f64)-1f64));
    let s=floor(rotation);
    let red=if s==0f64||s==5f64 {c} else {if s==1f64||s==4f64 {mid} else {0f64}};
    let green=if s==1f64||s==2f64 {c} else {if s==0f64||s==3f64 {mid} else {0f64}};
    let blue=if s==3f64||s==4f64 {c} else {if s==2f64||s==5f64 {mid} else {0f64}};
    return [low+red,low+green,low+blue];
}
pub fn channel(r:f64,g:f64,b:f64,x:f64,y:f64,z:f64,offset:f64)->f64 {
    return r*x+g*y+b*z+offset;
}
pub fn correct(light:f64,a:f64,b:f64,x:f64,y:f64,z:f64,p:f64,q:f64,r:f64,limit:f64)->List<f64> {
    let denom=m.max(0.08f64,light);
    let u=a/denom; let v=b/denom;
    let da=x+y*u+z*v; let db=p+q*u+r*v;
    let length=m.hypot(da,db);
    let gain=light*m.min(1f64,limit/(if length==0f64||is_nan(length) {1f64} else {length}));
    return gamut(light,a+da*gain,b+db*gain);
}
pub fn exact(x:f64)->Bool {
    let byte=n.round(x*255f64);
    return byte>=0f64&&byte<=255f64&&m.abs(x-byte/255f64)<1e-7f64;
}

pub fn identifier(codes:List<u32>)->Bool {
    var length:u32=0; var valid_id:Bool=true;
    for c in codes {
        let alnum=(c>=97&&c<=122)||(c>=48&&c<=57);
        if !alnum&&(length==0||(c!=95&&c!=45)) {valid_id=false;}
        length=length+1;
    }
    return valid_id&&length>=1&&length<=64;
}
pub fn magnitude(x:f64,y:f64,z:f64)->f64 {return m.hypot_all([x,y,z]);}
pub fn normal(x:f64,y:f64,z:f64)->List<f64> {
    let length=magnitude(x,y,z);
    if length==0f64||!is_finite(length) {return [];}
    return [x/length,y/length,z/length];
}
pub fn difference(x:f64,y:f64,z:f64,a:f64,b:f64,c:f64)->List<f64> {return [x-a,y-b,z-c];}
pub fn dot(x:f64,y:f64,z:f64,a:f64,b:f64,c:f64)->f64 {return x*a+y*b+z*c;}
pub fn feather(angle:f64)->f64 {return m.min(35f64,angle);}
pub fn cone(angle:f64,delta:f64)->f64 {return m.cos((angle-delta)*(3.141592653589793f64/180f64));}
fn ease(x:f64)->f64 {return k.weight("smooth",sat(x));}
fn edge(p:f64,lo:f64,hi:f64)->f64 {return m.min(p-lo,hi-p);}
pub fn region(x:f64,y:f64,z:f64,a:f64,b:f64,c:f64,u:f64,v:f64,w:f64,width:f64)->f64 {
    let d=m.min(edge(x,a,u),m.min(edge(y,b,v),edge(z,c,w)));
    if d<0f64 {return 0f64;}
    return if width==0f64 {1f64} else {ease(d/width)};
}
pub fn bucket(x:f64,width:f64)->f64 {return floor(x/width);}
pub fn aligned(distance:f64,near:f64,cosine:f64,depth:f64,spacing:f64)->Bool {
    return !(distance>=near||cosine<0.85f64||m.abs(depth)>spacing*0.25f64);
}
pub fn paint_weight(d:f64,inner:f64,outer:f64,opacity:f64)->f64 {
    return if d>=inner {opacity} else {opacity*ease((d-outer)/(inner-outer))};
}
pub fn coverage(total:f64,facing:f64)->f64 {return 0.99f64*(sat(total)*ease(facing/0.12f64));}

pub fn turn(x:f64)->f64 {return x-floor(x);}
fn hsv_channel(offset:f64,h:f64,s:f64,v:f64)->f64 {
    let t=n.remainder(offset+h,6f64);
    return v*(1f64-s*sat(m.min(t,4f64-t)));
}
pub fn hsv(hue:f64,s:f64,v:f64)->List<f64> {
    let h=turn(hue)*6f64;
    return [hsv_channel(5f64,h,s,v),hsv_channel(3f64,h,s,v),hsv_channel(1f64,h,s,v)];
}
pub fn disk(u:f64,v:f64,start:f64,inner:f64,outer:f64)->List<f64> {
    let x=u*2f64-1f64; let y=v*2f64-1f64;
    let radius=m.hypot(x,y);
    if radius>1f64 {return [];}
    return [start+m.atan2(y,x)/6.283185307179586f64,blend(inner,outer,radius)];
}
pub fn pixel(x:f64,size:f64)->f64 {return (x+0.5f64)/size;}
pub fn coords(x:f64,y:f64,w:f64,h:f64,round_field:Bool)->List<f64> {
    if round_field {
        let d=m.min(w,h);
        return [0.5f64+(x+0.5f64-w/2f64)/d,0.5f64+(h/2f64-y-0.5f64)/d];
    }
    return [pixel(x,w),1f64-pixel(y,h)];
}
pub fn byte(x:f64)->f64 {return n.round(x*255f64);}
fn square(x:f64)->f64 {return x*x;}
fn metric(r:f64,g:f64,b:f64,x:f64,y:f64,z:f64)->f64 {
    return square(r-x)*0.30f64+square(g-y)*0.55f64+square(b-z)*0.15f64;
}
pub fn gray_error(t:f64,x:f64,y:f64,z:f64)->f64 {return sqrt(metric(t,t,t,x,y,z));}
pub fn distance(x:f64,y:f64)->f64 {return m.abs(x-y);}
pub fn nearest(r:f64,g:f64,b:f64,colors:List<f64>,count:u32)->u32 {
    var best:u32=0; var error:f64=4f64;
    for i in 0..48 {
        if i<count {
            let base=i*3;
            let d=metric(r,g,b,colors.at_or(base,0f64),colors.at_or(base+1,0f64),colors.at_or(base+2,0f64));
            if i==0||d<error {best=i;error=d;}
        }
    }
    return best;
}
pub fn playback(t:f64,duration:f64,mode:String)->f64 {
    if mode=="clamp" {return bound(t,0f64,duration);}
    let period=if mode=="loop" {duration} else {duration*2f64};
    let rem=n.remainder(t,period);
    let time=if rem<0f64 {rem+period} else {rem};
    return if time>duration {period-time} else {time};
}
pub fn turns(a:f64,b:f64)->f64 {return n.round(b-a);}
pub fn step_index(t:f64,count:f64,accent:Bool)->f64 {
    let value=floor(t*count);
    return if accent {bound(value,1f64,count-2f64)} else {m.min(count-1f64,value)};
}

pub fn basis_weights()->List<f64> {return [sqrt(0.30f64),sqrt(0.55f64),sqrt(0.15f64)];}
pub fn inverse_normal(x:f64,y:f64,z:f64,u:f64,v:f64)->f64 {
    let length=m.hypot(u,v);
    return if length>1e-12f64*magnitude(x,y,z) {0.5f64/length} else {0f64};
}
pub fn plane(origin:f64,a:f64,b:f64,x:f64,y:f64)->f64 {return origin+a*x+b*y;}
pub fn squared(x:f64,y:f64,z:f64,a:f64,b:f64,c:f64)->f64 {
    return square(x-a)+square(y-b)+square(z-c);
}
pub fn boundary(current:f64,d:f64,best:f64,inverse:f64)->f64 {
    return m.min(current,(d-best)*inverse);
}
pub fn root(x:f64)->f64 {return sqrt(x);}
pub fn diagnostic(x:f64,low:f64,width:f64,bands:f64)->f64 {
    return n.round(sat(fraction(x,low,width))*bands);
}
pub fn opposite(light:f64,a:f64,b:f64)->List<f64> {return gamut(light,-a,-b);}
pub fn band(t:f64,count:f64)->f64 {return step_index(t,count,false)/(count-1f64);}
pub fn route(a:f64,b:f64,x:f64,y:f64,reverse:Bool)->List<f64> {
    let ca=m.hypot(a,b); let cb=m.hypot(x,y);
    let ha=if ca>1e-6f64 {m.atan2(b,a)} else {m.atan2(y,x)};
    let hb=if cb>1e-6f64 {m.atan2(y,x)} else {ha};
    let phase=turn((hb-ha)/6.283185307179586f64);
    let forward=if phase<1e-8f64||phase>1f64-1e-8f64 {0f64} else {phase};
    let delta=if reverse&&forward>0f64 {forward-1f64} else {forward};
    return [ha,delta*6.283185307179586f64,ca,cb];
}
pub fn chroma(light:f64,end:f64,ha:f64,delta:f64,ca:f64,cb:f64,t:f64)->List<f64> {
    let h=ha+delta*t; let c=blend(ca,cb,t);
    return [blend(light,end,t),c*m.cos(h),c*m.sin(h)];
}

pub fn within(x:f64,lo:f64,hi:f64)->Bool {return is_finite(x)&&x>=lo&&x<=hi;}
pub fn grain(angle:f64,strength:f64,x:f64,y:f64)->f64 {
    let theta=n.remainder(angle,180f64)*3.141592653589793f64/180f64;
    let axis=x*m.cos(theta)+y*m.sin(theta);
    let norm=if x!=0f64&&y!=0f64 {1.4142135623730951f64} else {1f64};
    return (1f64+4f64*strength*square(axis)/(x*x+y*y))/norm;
}
fn axis_view(v:List<f64>,i:u32,x:f64,y:f64,z:f64)->f64 {
    return dot(v.at_or(i,0f64),v.at_or(i+4,0f64),v.at_or(i+8,0f64),x,y,z)+v.at_or(i+12,0f64);
}
pub fn project(v:List<f64>,x:f64,y:f64,z:f64,w:f64,h:f64,tangent:f64,ortho:Bool,lo:f64,hi:f64)->List<f64> {
    let depth= -axis_view(v,2,x,y,z);
    if !within(depth,lo,hi) {return [];}
    let factor=h/(2f64*tangent*(if ortho {1f64} else {depth}));
    return [w*0.5f64+factor*axis_view(v,0,x,y,z),h*0.5f64-factor*axis_view(v,1,x,y,z),factor,depth];
}
pub fn grain_weights(angle:f64,strength:f64)->List<f64> {
    let theta=n.remainder(angle,180f64)*3.141592653589793f64/180f64;
    let u=m.cos(theta);let v=m.sin(theta);
    let x=1f64+4f64*strength*square(u);
    let y=1f64+4f64*strength*square(v);
    let same=(1f64+4f64*strength*square(u+v)/2f64)/1.4142135623730951f64;
    let opposite=(1f64+4f64*strength*square(u-v)/2f64)/1.4142135623730951f64;
    return [x,x,y,y,same,opposite,opposite,same];
}
