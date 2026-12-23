module StudioGraphImages;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "geometry_math.ink" as g;
import "rig.ink" as r;

pub fn bounded(x:f64,lo:f64,hi:f64)->f64 { return m.max(lo,m.min(hi,x)); }
pub fn unit(x:f64)->f64 { return bounded(x,0f64,1f64); }
pub fn quantize(x:f64,scale:f64)->f64 { return n.round(x*scale); }
pub fn decode(x:f64,scale:f64)->f64 { return x/scale; }
pub fn mul(a:f64,b:f64)->f64 { return a*b; }
pub fn indexAt(pixel:f64,stride:f64,c:f64)->f64 { return pixel*stride+c; }
pub fn gain(scale:f64,a:f64,associated:Bool)->f64 {
    if !associated { return 1f64/scale; }
    if a==0f64 { return 0f64; }
    return 1f64/(scale*a);
}
pub fn straight(x:f64,scale:f64,a:f64)->f64 {
    if a==0f64 { return 0f64; }
    return x/scale/a;
}
pub fn luminance(red:f64,green:f64,blue:f64)->f64 {
    return 0.2126f64*red+0.7152f64*green+0.0722f64*blue;
}
pub fn relief(x:f64,scale:f64,offset:f64)->f64 { return x*scale+offset; }
pub fn validSample(x:f64,integer:f64,opacity:Bool,limited:Bool,signed:Bool)->Bool {
    if integer>0f64 { return x>=0f64 && x<=integer && x==floor(x); }
    if opacity || limited { return x>=0f64 && x<=1f64; }
    return !signed || (x>=-1f64 && x<=1f64);
}
pub fn validAssociation(x:f64,a:f64,limited:Bool)->Bool {
    return (a!=0f64 || x==0f64) && (!limited || x<=a);
}

// Operator numbers correspond to the two ordered tables in the adapter.
fn overlay(a:f64,b:f64)->f64 {
    if a<0.5f64 { return 2f64*a*b; }
    return 1f64-2f64*(1f64-a)*(1f64-b);
}
pub fn combine(op:u32,a:f64,b:f64)->f64 {
    if op==0 { return a+b; }
    if op==1 { return a-b; }
    if op==2 { return a*b; }
    if op==3 { return a/b; }
    if op==4 { return m.min(a,b); }
    if op==5 { return m.max(a,b); }
    if op==6 { return m.abs(a-b); }
    if op==7 { return m.pow(a,b); }
    if op==8 { return if a>b {1f64} else {0f64}; }
    if op==9 { return if a<b {1f64} else {0f64}; }
    if op==10 { return if a==b {1f64} else {0f64}; }
    if op==11 { return b; }
    if op==12 { return a+b-a*b; }
    if op==13 { return overlay(a,b); }
    if op==14 { return overlay(b,a); }
    if op==15 {
        if b<=0.5f64 { return a-(1f64-2f64*b)*a*(1f64-a); }
        let d=if a<=0.25f64 {((16f64*a-12f64)*a+4f64)*a} else {sqrt(a)};
        return a+(2f64*b-1f64)*(d-a);
    }
    if op==16 { return a+(b-0.5f64); }
    if op==17 {
        if b==0f64 { return if a==0f64 {0f64} else {a/0f64}; }
        return a/b;
    }
    return a+b-2f64*a*b;
}
pub fn cropEdge(edge:f64,size:f64)->f64 { return -floor(0.5f64-edge*size); }
pub fn weight(opacity:f64,mask:f64,scale:f64,a:f64)->f64 { return opacity*(mask/scale)*a; }
pub fn coverage(a:f64,w:f64)->f64 { return a+w*(1f64-a); }
pub fn composite(op:u32,back:f64,front:f64,a:f64,w:f64,outAlpha:f64,ignore:Bool,
                 clampMode:Bool,clampOutput:Bool,limited:Bool)->f64 {
    if w==0f64 { return back; }
    let mixed=if ignore || a!=0f64 {combine(op,back,front)} else {front};
    // A bounded divide saturates infinities before interpolation.
    let saturate=clampMode || (clampOutput && op==17 && m.abs(mixed)==m.infinity());
    let tile=if saturate {unit(mixed)} else {mixed};
    let result=if ignore {mix(back,tile,w)} else {
        (back*a*(1f64-w)+w*(front*(1f64-a)+tile*a))/outAlpha
    };
    return if clampOutput || (limited && clampMode) {unit(result)} else {result};
}

// Address modes apply to integer tap coordinates, including negative offsets.
pub fn address(mode:u32,x:f64,size:f64)->f64 {
    if mode==0 { return bounded(x,0f64,size-1f64); }
    if mode==1 { return if x>=0f64 && x<size {x} else {-1f64}; }
    let span=if mode==2 {size} else {2f64*size};
    let p=x-floor(x/span)*span;
    return if p<size {p} else {span-1f64-p};
}
pub fn center(i:f64,size:f64)->f64 { return (i+0.5f64)/size; }
pub fn pivot(x:f64,size:f64,old:f64)->f64 { return x*size/old; }
record Taps { x:f64,y:f64,tl:f64,tr:f64,bl:f64,br:f64, }
pub fn taps(x:f64,y:f64,w:f64)->Taps {
    let u=floor(x);
    let v=floor(y);
    let fx=x-u;
    let fy=y-v;
    return Taps{x:u,y:v,tl:w*(1f64-fx)*(1f64-fy),tr:w*fx*(1f64-fy),bl:w*(1f64-fx)*fy,br:w*fx*fy,};
}
pub fn accumulate(sum:f64,w:f64,x:f64,a:f64)->f64 { return sum+w*x*a; }
pub fn mix(a:f64,b:f64,t:f64)->f64 { return a*(1f64-t)+b*t; }
pub fn gaussian(d:f64,sigma:f64)->f64 {
    let x=d/sigma;
    return m.exp(-0.5f64*(x*x));
}
pub fn detail(x:f64,a:f64,y:f64,b:f64)->f64 {
    let base=if a==0f64 {0f64} else {x/a};
    return base-(if b==0f64 {base} else {y/b});
}
pub fn sharpen(x:f64,d:f64,active:f64,bias:f64,a:f64,signed:Bool)->f64 {
    let delta=active*d;
    return if signed {(bias+delta)*a} else {x+delta*a};
}
pub fn sobel(a:f64,b:f64,c:f64,d:f64,e:f64,f:f64)->f64 {
    return a+2f64*b+c-d-2f64*e-f;
}
pub fn diagonal(x:f64,y:f64,intensity:f64)->f64 {
    let hi=m.max(m.abs(x),m.abs(y));
    if hi==0f64 { return 0f64; }
    return intensity*(m.min(m.abs(x),m.abs(y))/hi);
}
pub fn magnitude(x:f64,y:f64)->f64 { return m.hypot(x,y); }
pub fn radial(centerValue:f64,x:f64,y:f64,a:f64,b:f64)->f64 { return centerValue+x*a+y*b; }
pub fn normalRead(raw:f64,scale:f64,associated:Bool,a:f64,fallback:f64)->f64 {
    if associated && a==0f64 { return fallback; }
    let value=straight(raw,scale,if associated {a} else {1f64});
    return if scale>1f64 {2f64*value-1f64} else {value};
}
pub fn normalWrite(x:f64,gainValue:f64,integer:Bool)->f64 {
    let v=bounded(x,-1f64,1f64);
    return gainValue*(if integer {(v+1f64)/2f64} else {v});
}
pub fn normalize(v:r.Point,fallback:r.Point)->r.Point { return g.norm(v,fallback); }
pub fn invert(v:r.Point,signs:r.Point)->r.Point { return r.point(v.x*signs.x,v.y*signs.y,v.z*signs.z); }
pub fn rotation(axis:r.Point,degrees:f64)->r.Matrix {
    let angle=n.remainder(degrees,360f64)*3.141592653589793f64/180f64;
    let c=m.cos(angle);
    let s=m.sin(angle);
    let t=1f64-c;
    let x=axis.x;
    let y=axis.y;
    let z=axis.z;
    return r.axes(
        r.point(t*x*x+c,t*x*y-s*z,t*x*z+s*y),
        r.point(t*x*y+s*z,t*y*y+c,t*y*z-s*x),
        r.point(t*x*z-s*y,t*y*z+s*x,t*z*z+c));
}
pub fn rotate(matrix:r.Matrix,v:r.Point)->r.Point { return r.apply(matrix,v); }
pub fn derivative(a:f64,b:f64,c:f64,d:f64,e:f64,f:f64,scharr:Bool)->f64 {
    let side=if scharr {0.09375f64} else {0.125f64};
    let mid=if scharr {0.3125f64} else {0.25f64};
    return side*a+mid*b+side*c-(side*d+mid*e+side*f);
}
pub fn central(a:f64,b:f64)->f64 { return 0.5f64*a-0.5f64*b; }
pub fn slope(x:f64,spacing:f64,strength:f64)->f64 { return x/spacing*strength; }
pub fn direction(x:f64,y:f64)->r.Point {
    let scale=m.max(1f64,m.max(m.abs(x),m.abs(y)));
    let v=r.point(x/scale,y/scale,1f64/scale);
    return g.divide(v,g.len(v));
}

fn reorient(a:r.Point,b:r.Point)->r.Point {
    if 1f64+a.z<=1e-10f64 { return r.point(b.x,-b.y,-b.z); }
    let t=r.point(a.x,a.y,1f64+a.z);
    let u=r.point(-b.x,-b.y,b.z);
    return r.sub(r.scale(t,r.dot(t,u)/t.z),u);
}
pub fn mixNormals(base:r.Point,layer:r.Point,method:u32,w:f64)->r.Point {
    let flat=r.point(0f64,0f64,1f64);
    let a=g.norm(base,flat);
    if w==0f64 { return a; }
    let b=g.norm(layer,flat);
    let v=if method==0 {reorient(a,b)} else {if method==1 {r.point(a.x+b.x,a.y+b.y,a.z*b.z)} else {b}};
    return g.norm(g.lerp(a,g.norm(v,a),w),a);
}
pub fn length3(v:r.Point)->f64 { return g.len(v); }
pub fn orthogonal(v:r.Point,t:r.Point)->r.Point { return g.mad(t,v,-r.dot(v,t)); }
pub fn basis(v:r.Point,t:r.Point,sign:f64)->r.Matrix {
    let b=r.scale(r.cross(v,t),sign);
    return r.axes(r.point(t.x,b.x,v.x),r.point(t.y,b.y,v.y),r.point(t.z,b.z,v.z));
}
pub fn transpose(v:r.Matrix)->r.Matrix {
    return r.axes(r.point(v.x.x,v.y.x,v.z.x),r.point(v.x.y,v.y.y,v.z.y),r.point(v.x.z,v.y.z,v.z.z));
}
pub fn heightWeight(a:f64,b:f64,bias:f64,softness:f64,opacity:f64)->f64 {
    let d=b-a+bias;
    if softness==0f64 { return if d>=0f64 {opacity} else {0f64}; }
    let t=unit(0.5f64+0.5f64*d/softness);
    return opacity*(t*t*(3f64-2f64*t));
}
pub fn tapOffset(i:f64,middle:f64,spacing:f64,d:f64)->f64 { return (i-middle)*spacing*d; }
pub fn radialStep(i:f64,samples:f64,radius:f64,reach:f64)->f64 {
    return (2f64*i/(samples-1f64)-1f64)*radius/reach;
}
pub fn cosine(x:f64)->f64 { return m.cos(x); }
pub fn sine(x:f64)->f64 { return m.sin(x); }
pub fn radians(angle:f64)->f64 { return n.remainder(angle,360f64)*(3.141592653589793f64/180f64); }
pub fn peak(x:f64,y:f64)->f64 { return m.max(x,m.abs(y)); }

// Color correction and histogram transforms operate on straight samples.
pub fn fade(distance:f64,softness:f64)->f64 {
    if distance<=0f64 { return 1f64; }
    if softness==0f64 { return 0f64; }
    let t=unit(distance/softness);
    return 1f64-t*t*(3f64-2f64*t);
}
pub fn mask(gate:f64,w:f64,flip:Bool)->f64 { return gate*(if flip {1f64-w} else {w}); }
fn fraction(x:f64,low:f64,high:f64)->f64 { return (x-low)/(high-low); }
pub fn histIndex(x:f64,low:f64,high:f64,bins:f64,interp:Bool)->f64 {
    let v=fraction(x,low,high)*bins;
    if interp { return bounded(v-0.5f64,0f64,bins-1f64); }
    return m.min(bins-1f64,floor(v));
}
pub fn levels(x:f64,a:f64,b:f64,lo:f64,hi:f64,exponent:f64)->f64 {
    return mix(lo,hi,m.pow(unit(fraction(x,a,b)),exponent));
}
pub fn posterize(x:f64,a:f64,b:f64,steps:f64)->f64 {
    let k=steps-1f64;
    return mix(a,b,n.round(unit(fraction(x,a,b))*k)/k);
}
pub fn shift(x:f64,a:f64,b:f64,offset:f64)->f64 {
    if offset==0f64 || x<a || x>b { return x; }
    let period=b-a;
    let phase=n.remainder(fraction(x,a,b)+n.remainder(offset,period)/period,1f64);
    return mix(a,b,if phase<0f64 {phase+1f64} else {phase});
}
pub fn interval(x:f64,start:f64,end:f64,softness:f64)->f64 {
    return fade(m.max(start-x,x-end),softness);
}
pub fn cumulative(total:f64,first:f64,span:f64)->f64 { return unit((total-first)/span); }
pub fn contrast(x:f64,p:f64,f:f64)->f64 { return p+(x-p)*f; }
pub fn flip(x:f64,p:f64)->f64 { return p+(p-x); }
pub fn stops(x:f64)->f64 { return m.pow(2f64,x); }
pub fn hueShift(degrees:f64)->f64 { return n.remainder(degrees,360f64)/60f64; }
fn saturationBase(hsl:Bool,x:f64)->f64 {
    return if hsl {1f64-m.abs(2f64*x-1f64)} else {x};
}
fn hue(red:f64,green:f64,blue:f64,hi:f64,chroma:f64)->f64 {
    if chroma==0f64 {return 0f64;}
    if hi==red {return (green-blue)/chroma;}
    if hi==green {return 2f64+(blue-red)/chroma;}
    return 4f64+(red-green)/chroma;
}
pub fn grade(red:f64,green:f64,blue:f64,hsl:Bool,delta:f64,saturation:f64,lightness:f64,factor:f64)->r.Point {
    let hi=m.max(red,m.max(green,blue));
    let lo=m.min(red,m.min(green,blue));
    let chroma=hi-lo;
    let level=if hsl {(hi+lo)/2f64} else {hi};
    let den=saturationBase(hsl,level);
    let sat=if den==0f64 {0f64} else {unit(chroma/den*saturation)};
    let value=unit(if hsl {level+lightness} else {level*factor});
    let strength=saturationBase(hsl,value)*sat;
    let angle=n.remainder(n.remainder(hue(red,green,blue,hi,chroma)+delta,6f64)+6f64,6f64);
    let sector=floor(angle);
    let mid=strength*(1f64-m.abs(n.remainder(angle,2f64)-1f64));
    let base=value-strength/(if hsl {2f64} else {1f64});
    let a=base+strength;
    let b=base+mid;
    if sector==0f64 {return r.point(a,b,base);}
    if sector==1f64 {return r.point(b,a,base);}
    if sector==2f64 {return r.point(base,a,b);}
    if sector==3f64 {return r.point(base,b,a);}
    if sector==4f64 {return r.point(b,base,a);}
    return r.point(a,base,b);
}
pub fn colorWeight(p:r.Point,target:r.Point,chroma:Bool,tolerance:f64,softness:f64)->f64 {
    let d=r.sub(p,target);
    let distance=g.len(if chroma {r.point(0f64,d.y,d.z)} else {d});
    let error=1.7763568394002505e-15f64*m.max(1f64,g.largest(target));
    return fade(distance-tolerance-error,softness);
}
pub fn paletteDistance(p:r.Point,target:r.Point)->f64 {
    let d=r.sub(p,target);
    return d.x*d.x*0.30f64+d.y*d.y*0.55f64+d.z*d.z*0.15f64;
}
pub fn pixelCoordinate(u:f64,size:f64)->f64 { return u*size-0.5f64; }
pub fn sampleStep(radius:f64,count:f64)->f64 { return 2f64*radius/(count-1f64); }
pub fn radiusReach(x:f64,y:f64,width:f64,height:f64)->f64 {
    let dx=m.max(m.abs(x),m.abs(width-1f64-x));
    let dy=m.max(m.abs(y),m.abs(height-1f64-y));
    return m.max(0.5f64,m.hypot(dx,dy));
}
pub fn zoom(t:f64)->f64 {return 1f64+m.max(-1f64,t);}
pub fn snap(x:f64)->f64 {return if m.abs(x)<1e-15f64 {0f64} else {x};}
