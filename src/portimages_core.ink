module StudioGraphImages;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "geometry_math.ink" as g;
import "rig.ink" as r;
import "geometry_distance.ink" as edt;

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

pub fn extent(width:f64,height:f64)->Bool {
    return width<=8192f64 && height<=8192f64 && width*height<=16777216f64;
}
pub fn rasterShape(width:f64,height:f64,channels:f64,size:f64)->Bool {
    if width<=0f64 || height<=0f64 || width*height>9007199254740991f64 { return false; }
    return channels>=1f64 && channels<=4f64 && floor(channels)==channels && width*height*channels==size;
}

// Exact unit-spacing Euclidean distance. Each crossing separates two
// parabolas of a one-dimensional lower envelope. Ties go to the earlier site.
pub fn crossing(p:f64,q:f64,a:f64,b:f64)->f64 {
    return edt.crossing(p,q,a,b,1f64);
}
pub fn cost(value:f64,p:f64,q:f64)->f64 { return edt.cost(value,p,q,1f64); }
pub fn distance(value:f64,inside:Bool)->f64 { return if inside {-sqrt(value)} else {sqrt(value)}; }
pub fn occupied(x:f64,threshold:f64,flip:Bool)->Bool { return (x>=threshold)!=flip; }
pub fn exterior(value:f64,x:f64,y:f64,width:f64,height:f64,h:Bool,v:Bool)->f64 {
    let u=if h {m.min(x+1f64,width-x)} else {m.infinity()};
    let t=if v {m.min(y+1f64,height-y)} else {m.infinity()};
    return -m.min(-value,m.min(u,t));
}
pub fn radiusTest(value:f64,scale:f64,radius:f64,erode:Bool)->Bool {
    return if erode {value/scale < -radius} else {value/scale<=radius};
}
fn smooth(t:f64)->f64 { return t*t*(3f64-2f64*t); }
pub fn outline(d:f64,scale:f64,width:f64,feather:f64)->f64 {
    let x=m.abs(d)/scale;
    if width==0f64 || x==m.infinity() {return 0f64;}
    if feather==0f64 {return if x>width {0f64} else {1f64};}
    return 1f64-smooth(unit(0.5f64+(x-width)/feather));
}
pub fn edge(value:f64,threshold:f64,softness:f64)->f64 {
    if softness==0f64 {return if value>=threshold {1f64} else {0f64};}
    return smooth(unit((value-threshold)/softness));
}
pub fn owner(x:f64,y:f64,width:f64,height:f64,p:f64)->f64 {
    if x== -1f64 && y== -1f64 {return p;}
    if x<0f64 || y<0f64 || x>=width || y>=height || floor(x)!=x || floor(y)!=y {return -1f64;}
    return y*width+x;
}

// Sampling and inverse coordinate maps.
record UV { x:f64,y:f64, }
fn uv(x:f64,y:f64)->UV {return UV{x:x,y:y,};}
pub fn area(left:f64,right:f64,i:f64,size:f64)->f64 {
    return (m.min(right,i+1f64)-m.max(left,i))/size;
}
pub fn coordinate(x:f64,mode:u32)->f64 {
    if mode==0 {return unit(x);}
    if mode==1 {return bounded(x,-1f64,2f64);}
    if m.abs(x)<=2f64 {return x;}
    return n.remainder(x,if mode==2 {1f64} else {2f64});
}
pub fn reflected(x:f64,size:f64)->f64 {
    return if m.abs(n.remainder(floor(x/size),2f64))==1f64 {-1f64} else {1f64};
}
pub fn stepUV(x:f64,extentValue:f64,unwrap:Bool)->f64 {
    return (if unwrap {x-n.round(x)} else {x})*extentValue;
}
pub fn longer(ax:f64,ay:f64,bx:f64,by:f64)->Bool {return ax*ax+ay*ay>bx*bx+by*by;}
pub fn footprint(x:f64,y:f64,u:f64,v:f64)->f64 {
    let a=x*x+y*y;
    let b=u*u+v*v;
    let cross=x*u+y*v;
    return 0.5f64*m.log2(m.max(1f64,(a+b+m.hypot(a-b,2f64*cross))*0.5f64));
}
pub fn lod(level:f64,bias:f64,maximum:f64)->f64 {
    let value=bounded(level+bias,0f64,maximum);
    let rounded=n.round(value);
    return if m.abs(value-rounded)<1e-10f64 {rounded} else {value};
}
pub fn merge(a:f64,b:f64,count:f64,mode:u32)->f64 {
    if mode==1 {return m.min(a,b);}
    if mode==2 {return m.max(a,b);}
    return a+b/count;
}
pub fn cropPivot(x:f64,origin:f64,size:f64,scale:f64)->f64 {return (x-origin*size)/scale;}
pub fn symmetry(x:f64,p:f64,sign:f64)->f64 {return p+sign*m.abs(x-p);}
fn tau()->f64 {return 6.283185307179586f64;}
pub fn phase(degrees:f64)->f64 {return n.remainder(degrees,360f64)/360f64;}
pub fn polar(u:f64,v:f64,cx:f64,cy:f64,sx:f64,sy:f64,radius:f64,shiftValue:f64,toPolar:Bool)->UV {
    if toPolar {
        let angle=tau()*(u+shiftValue);
        let len=radius*v;
        return uv(cx+sx*len*m.cos(angle),cy+sy*len*m.sin(angle));
    }
    let x=(u-cx)/sx;
    let y=(v-cy)/sy;
    let turn=(if x==0f64 && y==0f64 {0f64} else {m.atan2(y,x)/tau()})-shiftValue;
    return uv(turn-floor(turn),m.hypot(x,y)/radius);
}
pub fn affine(a:r.Point,b:r.Point,fx:f64,fy:f64,px:f64,py:f64,ox:f64,oy:f64,sx:f64,sy:f64,degrees:f64)->r.Matrix {
    let rad=n.remainder(degrees,360f64)*3.141592653589793f64/180f64;
    let co=snap(m.cos(rad));
    let si=snap(m.sin(rad));
    let x=r.sub(r.scale(a,co*fx),r.scale(b,si*fy));
    let y=r.add(r.scale(a,si*fx),r.scale(b,co*fy));
    let tx=x.z+px+ox-x.x*px-x.y*py;
    let ty=y.z+py+oy-y.x*px-y.y*py;
    return r.axes(r.point(x.x,x.y*sy/sx,tx/sx),r.point(y.x*sx/sy,y.y,ty/sy),r.point(0f64,0f64,1f64));
}
pub fn convex(x:f64,y:f64,u:f64,v:f64)->Bool {
    return x*v-y*u>1e-12f64*m.hypot(x,y)*m.hypot(u,v);
}
pub fn quad(a:UV,b:UV,c:UV,d:UV)->r.Matrix {
    let dx=b.x-c.x;
    let ex=d.x-c.x;
    let dy=b.y-c.y;
    let ey=d.y-c.y;
    let ax=a.x-b.x+c.x-d.x;
    let ay=a.y-b.y+c.y-d.y;
    let det=dx*ey-ex*dy;
    let k=(ax*ey-ex*ay)/det;
    let h=(dx*ay-ax*dy)/det;
    return r.axes(r.point(b.x-a.x+k*b.x,d.x-a.x+h*d.x,a.x),
        r.point(b.y-a.y+k*b.y,d.y-a.y+h*d.y,a.y),r.point(k,h,1f64));
}
pub fn inverse(matrix:r.Matrix)->r.Matrix {
    let a=r.cross(matrix.y,matrix.z);
    let b=r.cross(matrix.z,matrix.x);
    let c=r.cross(matrix.x,matrix.y);
    return r.transpose(r.axes(a,b,c));
}
pub fn singular(row:r.Point,adj:r.Matrix)->Bool {
    let a=row.x*adj.x.x;
    let b=row.y*adj.y.x;
    let c=row.z*adj.z.x;
    return m.abs(a+b+c)<=1e-12f64*(m.abs(a)+m.abs(b)+m.abs(c));
}
pub fn project(matrix:r.Matrix,u:f64,v:f64)->UV {
    let p=r.apply(matrix,r.point(u,v,1f64));
    let z=matrix.z;
    if m.abs(p.z)<=2.220446049250313e-16f64*(m.abs(z.x*u)+m.abs(z.y*v)+m.abs(z.z)) {
        return uv(1e10f64,1e10f64);
    }
    return uv(p.x/p.z,p.y/p.z);
}
pub fn heading(degrees:f64)->UV {
    let a=n.remainder(degrees,360f64)*tau()/360f64;
    return uv(snap(m.cos(a)),snap(m.sin(a)));
}
pub fn turns(turn:f64,scale:f64,angle:f64)->f64 {return 360f64*n.remainder(turn*scale,1f64)+angle;}
pub fn driver(x:f64,centerValue:f64,gainValue:f64)->f64 {return (x-centerValue)*gainValue;}
pub fn displace(u:f64,strength:f64,scale:f64,x:f64)->f64 {return u-strength*scale*x;}
pub fn gradient(a:f64,b:f64,size:f64,target:f64)->f64 {return (a-b)*0.5f64*size/target;}

// Layer transforms use the forward map for flow and inverse transpose for normals.
pub fn determinant(a:f64,b:f64,c:f64,d:f64)->f64 {return a*d-b*c;}
pub fn flow(a:f64,b:f64,c:f64,d:f64,u:f64,v:f64)->UV {return uv(a*u+b*v,c*u+d*v);}
pub fn tangent(a:f64,b:f64,c:f64,d:f64,u:f64,v:f64)->UV {return uv(a*u-c*v,-b*u+d*v);}
pub fn layerGate(amount:f64,bounds:f64,extentValue:f64,local:Bool)->f64 {
    return unit(amount)*(if local {m.min(1f64,bounds/extentValue)} else {unit(bounds)});
}
pub fn strength(alpha:f64,gate:f64,opacity:f64,channel:f64)->f64 {
    return unit(alpha)*gate*opacity*channel;
}
pub fn elevation(top:f64,offset:f64,base:f64,bias:f64)->f64 {return top+offset-base+bias;}
pub fn layerColor(op:u32,old:f64,x:f64,a:f64,w:f64,alpha:f64,limited:Bool)->f64 {
    if alpha==0f64 {return 0f64;}
    let blended=if w!=0f64 && a!=0f64 {combine(op,old,x)} else {x};
    let target=if limited && w!=0f64 {unit(blended)} else {blended};
    return (old*a*(1f64-w)+w*(x*(1f64-a)+target*a))/alpha;
}
pub fn layerValue(op:u32,old:f64,x:f64,offset:f64,w:f64,limited:Bool)->f64 {
    if w==0f64 {return old;}
    let value=combine(op,old,x+offset);
    return mix(old,if limited {unit(value)} else {value},w);
}

// Interleaved filter passes. Samples enter in associated working space.
// Preserve tap order across fractional footprints and transparent borders.
record Grid {width:u32,height:u32,channels:u32,u:u32,v:u32,}
record Tap {x:f64,y:f64,w:f64,}
record Plan {items:List<Tap>,linear:Bool,visits:u32,radial:Bool,cx:f64,cy:f64,}
fn seq(count:u32)->List<u32> {
    return buffer_fill(count,0).freeze().map_indexed(fn(i)=>fn(x)=>i);
}
fn tap(x:f64,y:f64,w:f64)->Tap {return Tap{x:x,y:y,w:w};}
pub fn weights(radius:u32,sigma:f64)->List<f64> {
    let row=seq(2*radius+1).map(fn(i)=>gaussian(f64_from_u32(i)-f64_from_u32(radius),sigma));
    var total:f64=0f64;
    for x in row {total=total+x;}
    let divisor=total;
    return row.map(fn(x)=>x/divisor);
}
pub fn linePlan(row:List<f64>,middle:f64,x:f64,y:f64,spacing:f64)->Plan {
    var tapsOut:Buffer<Tap>=Buffer.empty();
    var count:u32=0;
    var i:f64=0f64;
    var linear:Bool=false;
    for w in row {
        if w!=0f64 {
            let dx=tapOffset(i,middle,spacing,x);
            let dy=tapOffset(i,middle,spacing,y);
            linear=linear || floor(dx)!=dx || floor(dy)!=dy;
            tapsOut=tapsOut.push(tap(dx,dy,w));
            count=count+1;
        }
        i=i+1f64;
    }
    return Plan{items:tapsOut.freeze(),linear:linear,visits:if linear {count*4} else {count},radial:false,cx:0f64,cy:0f64};
}
pub fn crossPlan(d:f64)->Plan {
    let w=0.25f64;
    return Plan{items:[tap(-d,0f64,w),tap(d,0f64,w),tap(0f64,-d,w),tap(0f64,d,w)],linear:false,visits:4,radial:false,cx:0f64,cy:0f64};
}
pub fn spinPlan(width:f64,height:f64,u:f64,v:f64,radius:f64,samples:u32,spin:Bool)->Plan {
    let x=pixelCoordinate(u,width);
    let y=pixelCoordinate(v,height);
    let reach=radiusReach(x,y,width,height);
    let count=f64_from_u32(samples);
    var row:Buffer<Tap>=Buffer.empty();
    for i in seq(samples) {
        let t=radialStep(f64_from_u32(i),count,radius,reach);
        let a=if spin {m.cos(t)} else {zoom(t)};
        let b=if spin {m.sin(t)} else {0f64};
        row=row.push(tap(a,b,1f64/count));
    }
    return Plan{items:row.freeze(),linear:true,visits:samples*4,radial:true,cx:x,cy:y};
}
fn pixelIndex(grid:Grid,x:f64,y:f64,c:u32)->u32 {
    let w=f64_from_u32(grid.width);
    let h=f64_from_u32(grid.height);
    let u=if x>=0f64 && x<w { x } else { address(grid.u,x,w) };
    let v=if y>=0f64 && y<h { y } else { address(grid.v,y,h) };
    if u<0f64 || v<0f64 {return grid.width*grid.height*grid.channels;}
    return (g.unsigned(v)*grid.width+g.unsigned(u))*grid.channels+c;
}
fn addTap(data:List<f64>,grid:Grid,c:u32,x:f64,y:f64,w:f64,total:f64)->f64 {
    if w==0f64 {return total;}
    let i=pixelIndex(grid,x,y,c);
    if i>=grid.width*grid.height*grid.channels {return total;}
    return total+data.at_or(i,0f64)*w;
}
fn bilinear(data:List<f64>,grid:Grid,c:u32,x:f64,y:f64,w:f64,total:f64)->f64 {
    let t=taps(x,y,w);
    let a=addTap(data,grid,c,t.x,t.y,t.tl,total);
    let b=addTap(data,grid,c,t.x+1f64,t.y,t.tr,a);
    let d=addTap(data,grid,c,t.x,t.y+1f64,t.bl,b);
    return addTap(data,grid,c,t.x+1f64,t.y+1f64,t.br,d);
}
fn filtered(data:List<f64>,grid:Grid,plan:Plan,c:u32,x:f64,y:f64)->f64 {
    var total:f64=0f64;
    for t in plan.items {
        if plan.radial {
            let a=radial(plan.cx,x-plan.cx,y-plan.cy,t.x,-t.y);
            let b=radial(plan.cy,y-plan.cy,x-plan.cx,t.x,t.y);
            total=bilinear(data,grid,c,a,b,t.w,total);
        } else {
            if plan.linear {total=bilinear(data,grid,c,x+t.x,y+t.y,t.w,total);}
            else {total=addTap(data,grid,c,x+t.x,y+t.y,t.w,total);}
        }
    }
    return total;
}
pub fn convolve(data:List<f64>,grid:Grid,plan:Plan)->List<f64> {
    let columns=seq(grid.width);
    let lanes=seq(grid.channels);
    var result:Buffer<f64>=Buffer.empty();
    for y in seq(grid.height) {
        for x in columns {
            for c in lanes {result=result.push(filtered(data,grid,plan,c,f64_from_u32(x),f64_from_u32(y)));}
        }
    }
    return result.freeze();
}
pub fn blendPass(original:List<f64>,soft:List<f64>,amount:f64)->List<f64> {
    return original.map_indexed(fn(i)=>fn(x)=>mix(x,soft.at_or(i,0f64),amount));
}
pub fn detailPass(data:List<f64>,soft:List<f64>,grid:Grid,alpha:Bool,threshold:f64,intensity:f64,bias:f64,signed:Bool)->List<f64> {
    let components=if alpha {grid.channels-1} else {grid.channels};
    let lanes=seq(components);
    let out:Buffer<f64>=Buffer.empty();
    let pixels=grid.width*grid.height;
    return repeat_until(pixels,out,fn(s)=>false,fn(p)=>fn(s)=>detailPixel(data,soft,grid.channels,lanes,alpha,threshold,intensity,bias,signed,p,s)).freeze();
}
fn detailPixel(data:List<f64>,soft:List<f64>,stride:u32,lanes:List<u32>,alpha:Bool,threshold:f64,intensity:f64,bias:f64,signed:Bool,p:u32,output:Buffer<f64>)->Buffer<f64> {
    let i=p*stride;
    let a=if alpha {data.at_or(i+3,1f64)} else {1f64};
    let b=if alpha {soft.at_or(i+3,1f64)} else {1f64};
    var largest:f64=0f64;
    let differences=lanes.map(fn(c)=>detail(data.at_or(i+c,0f64),a,soft.at_or(i+c,0f64),b));
    for d in differences {largest=peak(largest,d);}
    let active=if largest>threshold {intensity} else {0f64};
    var out:Buffer<f64>=output;
    for c in lanes {out=out.push(sharpen(data.at_or(i+c,0f64),differences.at_or(c,0f64),active,bias,a,signed));}
    if alpha {out=out.push(a);}
    return out;
}

record RadiusMap {full:u32,part:u32,valid:Bool,}
pub fn countRadii(values:List<f64>,scale:f64)->RadiusMap {
    var full:u32=0;
    var part:u32=0;
    var valid:Bool=true;
    for x in values {
        let v=x/scale;
        valid=valid && v>=0f64 && v<=1f64;
        if v==1f64 {full=full+1;} else {if v>0f64 {part=part+1;}}
    }
    return RadiusMap{full:full,part:part,valid:valid};
}
fn variablePixel(data:List<f64>,grid:Grid,c:u32,x:f64,y:f64,row:List<f64>,radius:f64,amount:f64)->f64 {
    if amount==0f64 {return addTap(data,grid,c,x,y,1f64,0f64);}
    var sum:f64=0f64;
    var j:f64=0f64;
    for b in row {
        let v=y+(j-radius)*amount;
        var i:f64=0f64;
        for a in row {
            let u=x+(i-radius)*amount;
            if amount==1f64 {sum=addTap(data,grid,c,u,v,a*b,sum);}
            else {sum=bilinear(data,grid,c,u,v,a*b,sum);}
            i=i+1f64;
        }
        j=j+1f64;
    }
    return sum;
}
pub fn varying(data:List<f64>,grid:Grid,row:List<f64>,radius:f64,values:List<f64>,scale:f64)->List<f64> {
    let columns=seq(grid.width);
    let lanes=seq(grid.channels);
    var result:Buffer<f64>=Buffer.empty();
    for y in seq(grid.height) {
        for x in columns {
            let amount=values.at_or(y*grid.width+x,0f64)/scale;
            for c in lanes {result=result.push(variablePixel(data,grid,c,f64_from_u32(x),f64_from_u32(y),row,radius,amount));}
        }
    }
    return result.freeze();
}
fn lookup(data:List<f64>,grid:Grid,c:u32,x:f64,y:f64)->f64 {return data.at_or(pixelIndex(grid,x,y,c),0f64);}
fn edgeVector(data:List<f64>,grid:Grid,lanes:List<u32>,x:f64,y:f64,threshold:f64,radius:f64,intensity:f64)->Tap {
    var best:f64=threshold*4f64;
    var sx:f64=0f64;
    var sy:f64=0f64;
    for k in lanes {
        let a=lookup(data,grid,k,x-1f64,y-1f64);
        let b=lookup(data,grid,k,x,y-1f64);
        let c=lookup(data,grid,k,x+1f64,y-1f64);
        let d=lookup(data,grid,k,x-1f64,y);
        let f=lookup(data,grid,k,x+1f64,y);
        let g0=lookup(data,grid,k,x-1f64,y+1f64);
        let h=lookup(data,grid,k,x,y+1f64);
        let i=lookup(data,grid,k,x+1f64,y+1f64);
        let gx=sobel(c,f,i,a,d,g0);
        let gy=sobel(g0,h,i,a,b,c);
        let len=m.hypot(gx,gy);
        if len>best {best=len; sx=gx; sy=gy;}
    }
    if best==0f64 {return tap(0f64,0f64,0f64);}
    return tap(sx/best*radius,sy/best*radius,diagonal(sx,sy,intensity));
}
pub fn antialias(data:List<f64>,grid:Grid,threshold:f64,radius:f64,intensity:f64)->List<f64> {
    let columns=seq(grid.width);
    let lanes=seq(grid.channels);
    var result:Buffer<f64>=Buffer.empty();
    for j in seq(grid.height) {
        for i in columns {
            let x=f64_from_u32(i);
            let y=f64_from_u32(j);
            let d=edgeVector(data,grid,lanes,x,y,threshold,radius,intensity);
            for c in lanes {
                let value=lookup(data,grid,c,x,y)*(1f64-d.w);
                let a=bilinear(data,grid,c,x-d.x,y-d.y,d.w/2f64,value);
                result=result.push(bilinear(data,grid,c,x+d.x,y+d.y,d.w/2f64,a));
            }
        }
    }
    return result.freeze();
}
pub fn decoded(data:List<f64>,divisor:f64)->List<f64> {return data.map(fn(x)=>x/divisor);}
pub fn associated(data:List<f64>,stride:u32)->List<f64> {
    if stride!=4 {return data;}
    return data.map_indexed(fn(i)=>fn(x)=>if word_and(i,3)==3 {x} else {x*data.at_or(word_or(i,3),1f64)});
}
pub fn displayChannels(data:List<f64>,stride:u32,scale:f64,asFloat:Bool)->List<f64> {
    if stride!=4 {return data;}
    return data.map_indexed(fn(i)=>fn(x)=>displayChannel(x,word_and(i,3),unit(data.at_or(word_or(i,3),1f64)),scale,asFloat));
}
fn displayChannel(x:f64,c:u32,a:f64,scale:f64,asFloat:Bool)->f64 {
    if c==3 {return a;}
    let stored=if scale>0f64 {quantize(a,scale)} else {if asFloat {m.fround(a)} else {a}};
    return if stored>0f64 {x/a} else {0f64};
}

// Height analysis uses the same addressed field as convolution.
fn slopes(data:List<f64>,grid:Grid,x:f64,y:f64,method:u32)->UV {
    let a=lookup(data,grid,0,x-1f64,y);
    let b=lookup(data,grid,0,x+1f64,y);
    let c=lookup(data,grid,0,x,y-1f64);
    let d=lookup(data,grid,0,x,y+1f64);
    if method==0 {return uv(central(b,a),central(d,c));}
    let tl=lookup(data,grid,0,x-1f64,y-1f64);
    let tr=lookup(data,grid,0,x+1f64,y-1f64);
    let bl=lookup(data,grid,0,x-1f64,y+1f64);
    let br=lookup(data,grid,0,x+1f64,y+1f64);
    return uv(derivative(tr,b,br,tl,a,bl,method==2),derivative(bl,d,br,tl,c,tr,method==2));
}
pub fn normals(data:List<f64>,grid:Grid,method:u32,sx:f64,sy:f64,strengthValue:f64)->List<f64> {
    let columns=seq(grid.width);
    var result:Buffer<f64>=Buffer.empty();
    for y in seq(grid.height) {
        for x in columns {
            let grad=if strengthValue==0f64 {uv(0f64,0f64)} else {slopes(data,grid,f64_from_u32(x),f64_from_u32(y),method)};
            let v=direction(-grad.x/sx*strengthValue,grad.y/sy*strengthValue);
            result=result.push(v.x).push(v.y).push(v.z);
        }
    }
    return result.freeze();
}
fn bevelAt(sample:f64,inside:f64,outside:f64,h:f64,profile:u32)->f64 {
    let d=m.sign(sample)*m.max(0f64,m.abs(sample)-0.5f64);
    let t=unit((outside-d)/(inside+outside));
    if profile==1 {return h*sqrt(t*(2f64-t));}
    return if profile==2 {h*smooth(t)} else {h*t};
}
pub fn bevel(data:List<f64>,width:f64,h:f64,profile:u32,side:u32)->List<f64> {
    let a=if side==1 {0f64} else {width};
    let b=if side==0 {0f64} else {width};
    return data.map(fn(x)=>bevelAt(x,a,b,h,profile));
}
fn angleRad(degrees:f64)->f64 {return n.remainder(degrees,360f64)*3.141592653589793f64/180f64;}
pub fn emboss(data:List<f64>,count:u32,azimuth:f64,elevationValue:f64,gainValue:f64,bias:f64)->List<f64> {
    let a=angleRad(azimuth);
    let e=angleRad(elevationValue);
    let x=m.cos(a)*m.cos(e);
    let y= -m.sin(a)*m.cos(e);
    let z=m.sin(e);
    return buffer_fill(count,0f64).freeze().map_indexed(fn(p)=>fn(v)=>unit(bias+gainValue*(data.at_or(p*3,0f64)*x+data.at_or(p*3+1,0f64)*y+data.at_or(p*3+2,0f64)*z-z)));
}
pub fn band(data:List<f64>,a:List<f64>,b:List<f64>,fine:f64,mid:f64,coarse:f64,part:u32)->List<f64> {
    if part==3 {return b;}
    if part==1 {return data.map_indexed(fn(i)=>fn(x)=>x-a.at_or(i,0f64));}
    if part==2 {return a.map_indexed(fn(i)=>fn(x)=>x-b.at_or(i,0f64));}
    if fine==1f64 && mid==1f64 && coarse==1f64 {return data;}
    return data.map_indexed(fn(i)=>fn(x)=>fine*(x-a.at_or(i,0f64))+mid*(a.at_or(i,0f64)-b.at_or(i,0f64))+coarse*b.at_or(i,0f64));
}
fn wearValue(h:f64,lo:f64,gate:f64,threshold:f64,softness:f64,amount:f64,mode:u32)->f64 {
    let epsilon=3.552713678800501e-15f64*m.max(1f64,m.max(m.abs(h),m.abs(lo)));
    let d=h-lo;
    let v=if mode==0 {d} else {if mode==1 {-d} else {m.abs(d)}};
    let response=v-m.max(threshold,epsilon);
    let w=if softness>0f64 {smooth(unit(response/softness))} else {if response>0f64 {1f64} else {0f64}};
    return amount*w*gate;
}
pub fn wear(data:List<f64>,low:List<f64>,selection:List<f64>,scale:f64,threshold:f64,softness:f64,amount:f64,mode:u32)->List<f64> {
    return data.map_indexed(fn(i)=>fn(x)=>wearValue(x,low.at_or(i,0f64),selection.at_or(i,scale)/scale,threshold,softness,amount,mode));
}
pub fn removeWear(data:List<f64>,selection:List<f64>,depth:f64)->List<f64> {
    return data.map_indexed(fn(i)=>fn(x)=>x-selection.at_or(i,0f64)*depth);
}
record Light {x:f64,y:f64,low:f64,high:f64,}
pub fn light(azimuth:f64,elevationValue:f64,softness:f64,sx:f64,sy:f64)->Light {
    let angle=angleRad(azimuth);
    let x=m.cos(angle);
    let y=m.sin(angle);
    let pitch=m.hypot(x*sx,y*sy);
    let low=m.tan(angleRad(m.max(0f64,elevationValue-softness)))*pitch;
    let high=m.tan(angleRad(m.min(89.9f64,elevationValue+softness)))*pitch;
    return Light{x:x,y:y,low:low,high:high};
}
fn weighted(data:List<f64>,grid:Grid,x:f64,y:f64,w:f64,s:UV)->UV {
    let i=pixelIndex(grid,x,y,0);
    if w<=0f64 || i>=grid.width*grid.height {return s;}
    return uv(s.x+data.at_or(i,0f64)*w,s.y+w);
}
fn heightSample(data:List<f64>,grid:Grid,x:f64,y:f64,linear:Bool,missing:f64)->f64 {
    let w=f64_from_u32(grid.width);
    let h=f64_from_u32(grid.height);
    let a=center(x,w)*w;
    let b=center(y,h)*h;
    if !linear {return data.at_or(pixelIndex(grid,floor(a),floor(b),0),missing);}
    let t=taps(a-0.5f64,b-0.5f64,1f64);
    let s=weighted(data,grid,t.x,t.y,t.tl,uv(0f64,0f64));
    let q=weighted(data,grid,t.x+1f64,t.y,t.tr,s);
    let d=weighted(data,grid,t.x,t.y+1f64,t.bl,q);
    let e=weighted(data,grid,t.x+1f64,t.y+1f64,t.br,d);
    return if e.y>0f64 {e.x/e.y} else {missing};
}
fn horizon(data:List<f64>,grid:Grid,x:f64,y:f64,base:f64,linear:Bool,bias:f64,t:Tap,prev:f64)->f64 {
    let z=heightSample(data,grid,x+t.x,y+t.y,linear,-m.infinity());
    return m.max(prev,(z-base-bias)/t.w);
}
fn ray(l:Light,d:f64)->Tap {return tap(l.x*d,l.y*d,d);}
pub fn shadow(data:List<f64>,grid:Grid,l:Light,reach:f64,step:f64,count:u32,linear:Bool,bias:f64,opacity:f64)->List<f64> {
    let rays=seq(count).map(fn(i)=>ray(l,m.min(reach,f64_from_u32(i+1)*step)));
    let columns=seq(grid.width);
    var output:Buffer<f64>=Buffer.empty();
    for y in seq(grid.height) {
        for x in columns {
            let base=data.at_or(y*grid.width+x,0f64);
            let z=repeat_until(count,-m.infinity(),fn(v)=>v>l.high,fn(i)=>fn(v)=>horizon(data,grid,f64_from_u32(x),f64_from_u32(y),base,linear,bias,rays.at_or(i,tap(0f64,0f64,1f64)),v));
            let value=if l.high>l.low {smooth(unit((z-l.low)/(l.high-l.low)))} else {if z>l.high {1f64} else {0f64}};
            output=output.push(opacity*value);
        }
    }
    return output.freeze();
}

// Native raster decoding, shared by resize and gradient sampling.
record Native {grid:Grid,linear:Bool,straight:Bool,alpha:Bool,maximum:f64,domain:u32,}
fn rawTap(data:List<f64>,spec:Native,c:u32,x:f64,y:f64,w:f64,total:f64)->f64 {
    if w==0f64 {return total;}
    let grid=spec.grid;
    let start=pixelIndex(grid,x,y,0);
    if start>=grid.width*grid.height*grid.channels {return total;}
    let last=grid.channels-1;
    let a=if spec.straight && c!=last {data.at_or(start+last,0f64)/m.max(1f64,spec.maximum)} else {1f64};
    return total+w*data.at_or(start+c,0f64)*a;
}
fn rawLane(data:List<f64>,spec:Native,c:u32,u:f64,v:f64)->f64 {
    let x=u*f64_from_u32(spec.grid.width);
    let y=v*f64_from_u32(spec.grid.height);
    if !spec.linear {return lookup(data,spec.grid,c,floor(x),floor(y));}
    let t=taps(x-0.5f64,y-0.5f64,1f64);
    let a=rawTap(data,spec,c,t.x,t.y,t.tl,0f64);
    let b=rawTap(data,spec,c,t.x+1f64,t.y,t.tr,a);
    let d=rawTap(data,spec,c,t.x,t.y+1f64,t.bl,b);
    return rawTap(data,spec,c,t.x+1f64,t.y+1f64,t.br,d);
}
fn nativeLane(data:List<f64>,spec:Native,c:u32,u:f64,v:f64,a:f64)->f64 {
    let sample=rawLane(data,spec,c,u,v);
    if spec.straight && spec.linear && a>0f64 {return sample/a;}
    return sample;
}
fn resized(data:List<f64>,spec:Native,c:u32,u:f64,v:f64,a:f64)->f64 {
    let opacity=spec.alpha && c+1==spec.grid.channels;
    let value=if opacity {a} else {nativeLane(data,spec,c,u,v,a/m.max(1f64,spec.maximum))};
    if spec.maximum>0f64 {return n.round(bounded(value,0f64,spec.maximum));}
    if opacity || spec.domain==1 {return unit(value);}
    return if spec.domain==2 {bounded(value,-1f64,1f64)} else {value};
}
pub fn resize(data:List<f64>,spec:Native,width:u32,height:u32)->List<f64> {
    let columns=seq(width);
    let lanes=seq(spec.grid.channels);
    var out:Buffer<f64>=Buffer.empty();
    for y in seq(height) {
        let v=center(f64_from_u32(y),f64_from_u32(height));
        for x in columns {
            let u=center(f64_from_u32(x),f64_from_u32(width));
            let a=if spec.alpha {rawLane(data,spec,spec.grid.channels-1,u,v)} else {1f64};
            for c in lanes {out=out.push(resized(data,spec,c,u,v,a));}
        }
    }
    return out.freeze();
}
record Route {data:List<f64>,stride:u32,index:u32,scale:f64,value:f64,}
pub fn route(routes:List<Route>,count:u32)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for p in seq(count) {
        for item in routes {
            out=out.push(item.data.at_or(p*item.stride+item.index,item.value)/item.scale);
        }
    }
    return out.freeze();
}
pub fn channelOp(left:List<f64>,right:List<f64>,stride:u32,count:u32,scalar:f64,op:u32,a:f64,b:f64,broadcast:Bool)->List<f64> {
    let lanes=seq(stride);
    var out:Buffer<f64>=Buffer.empty();
    for p in seq(count) {
        for c in lanes {
            let i=p*stride+c;
            let y=right.at_or(if broadcast {p} else {i},scalar)/b;
            out=out.push(combine(op,left.at_or(i,0f64)/a,y));
        }
    }
    return out.freeze();
}
record Segment {x:f64,y:f64,dx:f64,dy:f64,squared:f64,}
pub fn segment(x:f64,y:f64,u:f64,v:f64,width:f64,height:f64)->Segment {
    let dx=(u-x)*width;
    let dy=(v-y)*height;
    return Segment{x:x*width,y:y*height,dx:dx,dy:dy,squared:dx*dx+dy*dy};
}
pub fn gradientLine(s:Segment,width:u32,y:f64)->List<f64> {
    return seq(width).map(fn(x)=>((f64_from_u32(x)+0.5f64-s.x)*s.dx+(y+0.5f64-s.y)*s.dy)/s.squared);
}
pub fn rampValues(data:List<f64>,scale:f64,low:f64,high:f64)->List<f64> {
    return data.map(fn(x)=>fraction(x/scale,low,high));
}
record Pin {at:f64,red:f64,green:f64,blue:f64,alpha:f64,}
fn pinLane(data:List<f64>,spec:Native,c:u32,u:f64,v:f64,a:f64)->f64 {
    let x=nativeLane(data,spec,c,u,v,a);
    let y=straight(x,m.max(1f64,spec.maximum),if spec.alpha && !spec.straight {a} else {1f64});
    return if spec.domain==1 {unit(y)} else {y};
}
fn pin(data:List<f64>,spec:Native,at:f64,u:f64,v:f64)->Pin {
    let a=if spec.alpha {unit(rawLane(data,spec,3,u,v)/m.max(1f64,spec.maximum))} else {1f64};
    return Pin{at:at,red:pinLane(data,spec,0,u,v,a),green:pinLane(data,spec,1,u,v,a),blue:pinLane(data,spec,2,u,v,a),alpha:a};
}
pub fn pinPath(data:List<f64>,spec:Native,path:List<UV>,size:u32,count:u32)->List<Pin> {
    var length:f64=0f64;
    var lengths:Buffer<f64>=Buffer.empty();
    lengths=lengths.push(0f64);
    var previous:UV=path.at_or(0,uv(0f64,0f64));
    var valid:Bool=true;
    for index in seq(size-1) {
        let next=path.at_or(index+1,previous);
        let step=m.hypot((next.x-previous.x)*f64_from_u32(spec.grid.width),(next.y-previous.y)*f64_from_u32(spec.grid.height));
        if length+step==length {valid=false;}
        length=length+step;
        lengths=lengths.push(length);
        previous=next;
    }
    let distances=lengths.freeze();
    if !valid {return [];}
    return pins(data,spec,path,size,count,distances,length);
}
fn pins(data:List<f64>,spec:Native,path:List<UV>,size:u32,count:u32,distances:List<f64>,length:f64)->List<Pin> {
    return seq(count).map(fn(i)=>pinAlong(data,spec,path,size,distances,length,f64_from_u32(i)/f64_from_u32(count-1)));
}
fn pinAlong(data:List<f64>,spec:Native,path:List<UV>,size:u32,distances:List<f64>,length:f64,at:f64)->Pin {
    let d=length*at;
    let first:u32=1;
    let k=repeat_until(size-2,first,fn(j)=>d<=distances.at_or(j,0f64),fn(j)=>fn(s)=>s+1);
    let t=fraction(d,distances.at_or(k-1,0f64),distances.at_or(k,0f64));
    let a=path.at_or(k-1,uv(0f64,0f64));
    let b=path.at_or(k,a);
    return pin(data,spec,at,a.x+(b.x-a.x)*t,a.y+(b.y-a.y)*t);
}

// Working samples from the color callback stay unassociated until weighted.
// Weighting before association preserves the operation order at soft seams.
record Working {grid:Grid,alpha:Bool,associated:Bool,}
fn workingTap(data:List<f64>,spec:Working,c:u32,x:f64,y:f64,w:f64,total:f64)->f64 {
    if w<=0f64 {return total;}
    let grid=spec.grid;
    let i=pixelIndex(grid,x,y,0);
    if i>=grid.width*grid.height*grid.channels {return total;}
    let a=if spec.alpha && !spec.associated && c+1<grid.channels {data.at_or(i+grid.channels-1,0f64)} else {1f64};
    return total+w*a*data.at_or(i+c,0f64);
}
fn workingAt(data:List<f64>,spec:Working,c:u32,x:f64,y:f64,linear:Bool)->f64 {
    let width=f64_from_u32(spec.grid.width);
    let height=f64_from_u32(spec.grid.height);
    let u=center(x,width)*width;
    let v=center(y,height)*height;
    if !linear {return workingTap(data,spec,c,floor(u),floor(v),1f64,0f64);}
    let t=taps(u-0.5f64,v-0.5f64,1f64);
    let a=workingTap(data,spec,c,t.x,t.y,t.tl,0f64);
    let b=workingTap(data,spec,c,t.x+1f64,t.y,t.tr,a);
    let d=workingTap(data,spec,c,t.x,t.y+1f64,t.bl,b);
    return workingTap(data,spec,c,t.x+1f64,t.y+1f64,t.br,d);
}
fn seamWeight(x:f64,size:f64,limit:f64,strengthValue:f64)->f64 {
    if limit==0f64 || size<=1f64 {return 0f64;}
    let d=m.min(x,size-1f64-x);
    let t=m.min(1f64,d/m.min(limit,floor(size/2f64)));
    return 0.5f64*strengthValue*(1f64-smooth(t));
}
fn seamLane(data:List<f64>,spec:Working,c:u32,x:f64,y:f64,wx:f64,wy:f64)->f64 {
    let right=f64_from_u32(spec.grid.width)-1f64;
    let bottom=f64_from_u32(spec.grid.height)-1f64;
    let u=if wx==0.5f64 {m.min(x,right-x)} else {x};
    let v=if wy==0.5f64 {m.min(y,bottom-y)} else {y};
    let a=workingTap(data,spec,c,u,v,(1f64-wx)*(1f64-wy),0f64);
    let b=workingTap(data,spec,c,right-u,v,wx*(1f64-wy),a);
    let d=workingTap(data,spec,c,u,bottom-v,(1f64-wx)*wy,b);
    return workingTap(data,spec,c,right-u,bottom-v,wx*wy,d);
}
// Each row in a patch begins with a write flag. Untouched pixels keep
// native samples verbatim, including hidden RGB under zero coverage.
pub fn seams(data:List<f64>,spec:Working,du:f64,dv:f64,strengthValue:f64)->List<f64> {
    let grid=spec.grid;
    let columns=seq(grid.width);
    let lanes=seq(grid.channels);
    var out:Buffer<f64>=Buffer.empty();
    for j in seq(grid.height) {
        let y=f64_from_u32(j);
        let wy=seamWeight(y,f64_from_u32(grid.height),dv,strengthValue);
        for i in columns {
            let x=f64_from_u32(i);
            let wx=seamWeight(x,f64_from_u32(grid.width),du,strengthValue);
            if wx==0f64 && wy==0f64 {out=out.push(0f64);}
            else {
                out=out.push(1f64);
                for c in lanes {out=out.push(seamLane(data,spec,c,x,y,wx,wy));}
            }
        }
    }
    return out.freeze();
}
record Trail {map:Grid,sx:f64,sy:f64,gain:f64,step:f64,}
fn zAt(values:List<f64>,trail:Trail,x:f64,y:f64)->f64 {
    return heightSample(values,trail.map,(x+0.5f64)*trail.sx-0.5f64,(y+0.5f64)*trail.sy-0.5f64,true,0f64);
}
fn trailStep(values:List<f64>,trail:Trail,x:f64,y:f64)->Tap {
    let dx=central(zAt(values,trail,x+1f64,y),zAt(values,trail,x-1f64,y))*trail.gain;
    let dy=central(zAt(values,trail,x,y+1f64),zAt(values,trail,x,y-1f64))*trail.gain;
    let len=m.hypot(dx,dy);
    if !(len<m.infinity()) {return tap(x,y,-1f64);}
    if len<1e-12f64 {return tap(x,y,0f64);}
    let advance=trail.step/m.max(1f64,len);
    return tap(x+dx*advance,y+dy*advance,1f64);
}
fn trailPath(values:List<f64>,trail:Trail,x:f64,y:f64,count:u32)->List<Tap> {
    var path:Buffer<Tap>=Buffer.empty();
    var point:Tap=tap(x,y,1f64);
    for j in seq(count) {
        if point.w>0f64 {
            path=path.push(point);
            if j+1<count {point=trailStep(values,trail,point.x,point.y);}
        }
    }
    if point.w<0f64 {return [];}
    return path.freeze();
}
fn trailLane(data:List<f64>,spec:Working,path:List<Tap>,count:f64,c:u32,linear:Bool,mode:u32)->f64 {
    var sum:f64=if mode==1 {m.infinity()} else {if mode==2 {-m.infinity()} else {0f64}};
    var last:f64=0f64;
    for point in path {
        last=workingAt(data,spec,c,point.x,point.y,linear);
        sum=merge(sum,last,count,mode);
    }
    let missing=count-f64_from_u32(length(path));
    return if mode==0 && missing>0f64 {sum+last*(missing/count)} else {sum};
}
fn appendTrail(data:List<f64>,spec:Working,path:List<Tap>,lanes:List<u32>,count:f64,linear:Bool,mode:u32,output:Buffer<f64>)->Buffer<f64> {
    if length(path)==0 {return output.push(-1f64);}
    if length(path)==1 {return output.push(0f64);}
    var out:Buffer<f64>=output.push(1f64);
    for c in lanes {out=out.push(trailLane(data,spec,path,count,c,linear,mode));}
    return out;
}
pub fn trailBlur(data:List<f64>,spec:Working,values:List<f64>,driverGrid:Grid,travel:f64,count:u32,linear:Bool,mode:u32,gainValue:f64)->List<f64> {
    let grid=spec.grid;
    let sx=f64_from_u32(driverGrid.width)/f64_from_u32(grid.width);
    let sy=f64_from_u32(driverGrid.height)/f64_from_u32(grid.height);
    let trail=Trail{map:driverGrid,sx:sx,sy:sy,gain:gainValue,step: -travel/f64_from_u32(count-1)};
    let lanes=seq(grid.channels);
    let columns=seq(grid.width);
    var out:Buffer<f64>=Buffer.empty();
    for j in seq(grid.height) {
        for i in columns {
            let path=trailPath(values,trail,f64_from_u32(i),f64_from_u32(j),count);
            out=appendTrail(data,spec,path,lanes,f64_from_u32(count),linear,mode,out);
        }
    }
    return out.freeze();
}

// Scan cleanup. Address once per axis, retaining each reflected site only
// once. Sort finite measurements by numeric order, then by raster index.
fn neighbors(size:u32,mode:u32,radius:u32,centerIndex:u32)->List<u32> {
    let ids=seq(radius*2+1).map(fn(j)=>address(mode,f64_from_u32(centerIndex+j)-f64_from_u32(radius),f64_from_u32(size)));
    let valid=ids.filter(fn(x)=>x>=0f64).map(fn(x)=>g.unsigned(x)).sort();
    return seq(length(valid)).filter(fn(i)=>i==0 || valid.at_or(i,size)!=valid.at_or(i-1,size)).map(fn(i)=>valid.at_or(i,size));
}
fn nearby(grid:Grid,us:List<u32>,vs:List<u32>,p:u32,coverageValues:List<f64>)->List<u32> {
    var out:Buffer<u32>=buffer_fill(0,grid.width);
    for v in vs {
        for u in us {
            let i=v*grid.width+u;
            if i!=p && coverageValues.at_or(i,0f64)>0f64 {out=out.push(i);}
        }
    }
    return out.freeze();
}
fn orderedKey(x:f64)->u64 {
    let sign:u64=9223372036854775808;
    if x==0f64 {return sign;}
    if x<0f64 {return f64_bits(x)^18446744073709551615;}
    return f64_bits(x)^sign;
}
fn medianSite(values:List<f64>,ids:List<u32>)->u32 {
    let keys=ids.map(fn(i)=>orderedKey(values.at_or(i,0f64))).sort();
    let k=quot_or(length(keys),2,0);
    let target=keys.at_or(k,0);
    let lower=length(keys.filter(fn(x)=>x<target));
    let ties=ids.filter(fn(i)=>orderedKey(values.at_or(i,0f64))==target).sort();
    return ties.at_or(k-lower,0);
}
record Cleanup {threshold:f64,support:f64,amount:f64,radius:u32,reference:f64,illumination:f64,}
record Scan {values:List<f64>,coverage:List<f64>,gate:List<f64>,gain:List<f64>,}
record Repair {site:u32,amount:f64,gain:f64,}
fn repairSite(values:List<f64>,ids:List<u32>,p:u32,options:Cleanup,amount:f64,gainValue:f64)->Repair {
    let original=Repair{site:p,amount:0f64,gain:gainValue};
    if length(ids)<3 {return original;}
    let mid=medianSite(values,ids);
    let x=values.at_or(p,0f64);
    let d=x-values.at_or(mid,0f64);
    if m.abs(d)<=options.threshold {return original;}
    let agree=length(ids.filter(fn(i)=>m.sign(d)*(x-values.at_or(i,0f64))>options.threshold));
    if f64_from_u32(agree)<options.support*f64_from_u32(length(ids)) {return original;}
    return Repair{site:mid,amount:amount,gain:gainValue};
}
fn scanSite(scan:Scan,grid:Grid,us:List<u32>,vs:List<u32>,p:u32,options:Cleanup)->Repair {
    let gate=scan.gate.at_or(p,1f64);
    if gate==0f64 || scan.coverage.at_or(p,0f64)==0f64 {return Repair{site:p,amount:0f64,gain:1f64};}
    let observed=scan.gain.at_or(p,options.reference);
    if options.illumination>0f64 && (observed<0.03125f64 || observed>32f64) {return Repair{site:p,amount:0f64,gain: -1f64};}
    let scale=if options.illumination>0f64 {1f64+options.illumination*gate*(options.reference/observed-1f64)} else {1f64};
    if options.amount==0f64 {return Repair{site:p,amount:0f64,gain:scale};}
    return repairSite(scan.values,nearby(grid,us,vs,p,scan.coverage),p,options,options.amount*gate,scale);
}
fn repairPixel(data:List<f64>,spec:Working,scan:Scan,p:u32,lanes:List<u32>,repair:Repair,batch:Buffer<f64>)->Buffer<f64> {
    if repair.gain<0f64 {return batch.push(-1f64);}
    if repair.amount==0f64 && repair.gain==1f64 {return batch.push(0f64);}
    let a=scan.coverage.at_or(p,1f64);
    let b=scan.coverage.at_or(repair.site,1f64);
    let stride=spec.grid.channels;
    var output:Buffer<f64>=batch.push(1f64).push(repair.amount);
    for c in lanes {
        let old=data.at_or(p*stride+c,0f64)*(if spec.associated {1f64} else {a});
        let donor=data.at_or(repair.site*stride+c,0f64)*(if spec.associated {1f64} else {b});
        let value=if repair.amount>0f64 {mix(old,donor*(a/b),repair.amount)} else {old};
        output=output.push(value*repair.gain);
    }
    if spec.alpha {output=output.push(a);}
    return output;
}
pub fn cleanup(data:List<f64>,spec:Working,scan:Scan,options:Cleanup)->List<f64> {
    let grid=spec.grid;
    let columns=seq(grid.width);
    let us=columns.map(fn(i)=>neighbors(grid.width,grid.u,options.radius,i));
    let lanes=seq(if spec.alpha {grid.channels-1} else {grid.channels});
    var out:Buffer<f64>=Buffer.empty();
    for y in seq(grid.height) {
        let vs=neighbors(grid.height,grid.v,options.radius,y);
        for x in columns {
            let p=y*grid.width+x;
            let repair=scanSite(scan,grid,us.at_or(x,[]),vs,p,options);
            out=repairPixel(data,spec,scan,p,lanes,repair,out);
        }
    }
    return out.freeze();
}

// Horizontal and vertical lanes share the geometry distance envelope.
record Line {costs:List<f64>,owners:List<f64>,}
pub fn sweep(values:List<f64>,owners:List<f64>,count:u32,wrap:Bool)->Line {
    let result=edt.sweep(values,owners,count,wrap,1f64);
    return Line{costs:result.costs,owners:result.owners};
}

record Field {costs:Buffer<f64>,owners:Buffer<f64>,}
fn sweepLane(data:Line,items:List<u32>,base:u32,stride:u32,wrap:Bool,dest:Field)->Field {
    let values=items.map(fn(i)=>data.costs.at_or(base+i*stride,0f64));
    let indices:List<f64>=if length(data.owners)==0 {[]} else {items.map(fn(i)=>data.owners.at_or(base+i*stride,-1f64))};
    let line=sweep(values,indices,length(items),wrap);
    var costs:Buffer<f64>=dest.costs;
    var owners:Buffer<f64>=dest.owners;
    for i in items {
        let index=base+i*stride;
        costs=costs.set(index,line.costs.at_or(i,0f64));
        if length(indices)>0 {owners=owners.set(index,line.owners.at_or(i,-1f64));}
    }
    return Field{costs:costs,owners:owners};
}
fn sweepAxis(data:Line,rows:u32,columns:u32,step:u32,stride:u32,wrap:Bool)->Line {
    let items=seq(columns);
    let empty=Field{costs:buffer_fill(rows*columns,0f64),owners:buffer_fill(length(data.owners),0f64)};
    let result=repeat_until(rows,empty,fn(z)=>false,fn(i)=>fn(z)=>sweepLane(data,items,i*step,stride,wrap,z));
    return Line{costs:result.costs.freeze(),owners:result.owners.freeze()};
}
fn transformMask(maskValues:List<f64>,grid:Grid,inside:Bool,owners:Bool)->Line {
    let values=maskValues.map(fn(x)=>if (x==0f64)==inside {0f64} else {m.infinity()});
    let indices:List<f64>=if owners {values.map_indexed(fn(i)=>fn(x)=>if x==0f64 {f64_from_u32(i)} else {-1f64})} else {[]};
    let rows=sweepAxis(Line{costs:values,owners:indices},grid.height,grid.width,grid.width,1,grid.u==2);
    return sweepAxis(rows,grid.width,grid.height,1,grid.width,grid.v==2);
}
fn signedAt(i:u32,grid:Grid,maskValue:f64,inside:List<f64>,outside:List<f64>)->f64 {
    if maskValue==0f64 || length(inside)==0 {return sqrt(outside.at_or(i,0f64));}
    let d= -sqrt(inside.at_or(i,0f64));
    return exterior(d,f64_from_u32(rem_or(i,grid.width,0)),f64_from_u32(quot_or(i,grid.width,0)),
        f64_from_u32(grid.width),f64_from_u32(grid.height),grid.u==1,grid.v==1);
}
record Distances {distance:List<f64>,nearest:List<f64>,}
pub fn euclidean(values:List<f64>,grid:Grid,threshold:f64,flip:Bool,signed:Bool,owners:Bool)->Distances {
    let binary=values.map(fn(x)=>if occupied(x,threshold,flip) {1f64} else {0f64});
    let outside=transformMask(binary,grid,false,owners);
    let inside:List<f64>=if signed {transformMask(binary,grid,true,false).costs} else {[]};
    let distances=binary.map_indexed(fn(i)=>fn(x)=>signedAt(i,grid,x,inside,outside.costs));
    return Distances{distance:distances,nearest:outside.owners};
}
pub fn limitDistances(data:List<f64>,cap:f64,scale:f64)->List<f64> {
    return data.map(fn(x)=>bounded(x/scale,-cap,cap));
}
pub fn radiusMask(data:List<f64>,scale:f64,radius:f64,erode:Bool)->List<f64> {
    return data.map(fn(x)=>if radiusTest(x,scale,radius,erode) {1f64} else {0f64});
}
pub fn outlines(data:List<f64>,scale:f64,inner:f64,outer:f64,feather:f64)->List<f64> {
    return data.map(fn(x)=>outline(x,scale,if x<0f64 {inner} else {outer},feather));
}
record Sites {coords:List<f64>,valid:List<f64>,}
pub fn siteCoords(owners:List<f64>,width:f64)->Sites {
    var coords:Buffer<f64>=Buffer.empty();
    var valid:Buffer<f64>=Buffer.empty();
    for site in owners {
        let y=floor(site/width);
        let x=if site<0f64 {-1f64} else {site-y*width};
        coords=coords.push(x).push(y);
        valid=valid.push(if site<0f64 {0f64} else {1f64});
    }
    return Sites{coords:coords.freeze(),valid:valid.freeze()};
}
record Edges {magnitude:List<f64>,coverage:List<f64>,}
pub fn edgeField(data:List<f64>,grid:Grid,method:u32,threshold:f64,softness:f64)->Edges {
    let columns=seq(grid.width);
    var values:Buffer<f64>=Buffer.empty();
    var coverageValues:Buffer<f64>=Buffer.empty();
    for j in seq(grid.height) {
        for i in columns {
            let grad=slopes(data,grid,f64_from_u32(i),f64_from_u32(j),method);
            let mag=m.hypot(grad.x,grad.y);
            values=values.push(mag);
            coverageValues=coverageValues.push(edge(mag,threshold,softness));
        }
    }
    return Edges{magnitude:values.freeze(),coverage:coverageValues.freeze()};
}
record Propagated {invalid:f64,data:List<f64>,}
pub fn propagate(data:List<f64>,coords:List<f64>,grid:Grid)->Propagated {
    let lanes=seq(grid.channels);
    var out:Buffer<f64>=Buffer.empty();
    var invalid:f64= -1f64;
    for i in seq(grid.height*grid.width) {
        let site=owner(coords.at_or(i*2,0f64),coords.at_or(i*2+1,0f64),f64_from_u32(grid.width),f64_from_u32(grid.height),f64_from_u32(i));
        if site<0f64 && invalid<0f64 {invalid=f64_from_u32(i);}
        let base=g.unsigned(site)*grid.channels;
        for c in lanes {out=out.push(data.at_or(base+c,0f64));}
    }
    return Propagated{invalid:invalid,data:out.freeze()};
}

// The host checks JS value types before passing a whole run of finite samples.
record Contract {stride:u32,alpha:Bool,premul:Bool,color:Bool,maximum:f64,limited:Bool,signed:Bool,single:Bool,serialized:Bool,}
fn validAt(data:List<f64>,spec:Contract,i:u32)->Bool {
    let x=data.at_or(i,0f64);
    let last=i-rem_or(i,spec.stride,0)+spec.stride-1;
    let opacity=spec.alpha && i==last;
    if spec.single && (m.abs(m.fround(x))==m.infinity() || (spec.serialized && m.fround(x)!=x)) {return false;}
    if spec.premul && !opacity && !validAssociation(x,data.at_or(last,0f64),spec.color && spec.limited) {return false;}
    return validSample(x,spec.maximum,opacity,spec.limited,spec.signed);
}
pub fn validRun(data:List<f64>,spec:Contract)->Bool {
    return repeat_until(length(data),true,fn(ok)=>!ok,fn(i)=>fn(ok)=>validAt(data,spec,i));
}
record Paint {data:List<f64>,channels:u32,scale:f64,premul:Bool,alpha:Bool,}
record Blend {op:u32,opacity:f64,gateScale:f64,ignore:Bool,clampMode:Bool,clampOutput:Bool,limited:Bool,premul:Bool,
    copy:Bool,maximum:f64,single:Bool,channels:u32,colors:u32,left:f64,right:f64,top:f64,bottom:f64,}
record BlendRow {samples:List<f64>,error:f64,failed:Bool,}
fn paintAlpha(paint:Paint,i:u32)->f64 {
    return if paint.alpha {paint.data.at_or(i*paint.channels+paint.channels-1,0f64)/paint.scale} else {1f64};
}
fn paintSample(paint:Paint,i:u32,c:u32,a:f64)->f64 {
    return straight(paint.data.at_or(i*paint.channels+c,0f64),paint.scale,if paint.premul {a} else {1f64});
}
fn storedAlpha(spec:Blend,a:f64)->f64 {
    if spec.maximum>0f64 {return quantize(unit(a),spec.maximum);}
    return if spec.single {m.fround(unit(a))} else {unit(a)};
}
fn blendValue(spec:Blend,back:Paint,front:Paint,x:u32,c:u32,a:f64,b:f64,w:f64,outAlpha:f64)->f64 {
    let u=paintSample(back,x,c,a);
    let v=if w==0f64 {0f64} else {paintSample(front,x,c,b)};
    return composite(spec.op,u,v,a,w,outAlpha,spec.ignore,spec.clampMode,spec.clampOutput,spec.limited);
}
fn gainFor(spec:Blend,alpha:f64)->f64 {
    if !spec.premul {return 1f64;}
    return if storedAlpha(spec,alpha)==0f64 {0f64} else {alpha};
}
fn blendWeight(spec:Blend,maskValues:List<f64>,x:u32,y:f64,b:f64)->f64 {
    let u=f64_from_u32(x);
    if u<spec.left || u>=spec.right || y<spec.top || y>=spec.bottom {return 0f64;}
    return weight(spec.opacity,maskValues.at_or(x,1f64),spec.gateScale,if spec.ignore {1f64} else {b});
}
record CompositeRow {samples:Buffer<f64>,error:f64,failed:Bool,}
record Pair {back:Paint,front:Paint,mask:List<f64>,}
fn appendPixel(pair:Pair,spec:Blend,x:u32,y:f64,output:CompositeRow)->CompositeRow {
    let a=paintAlpha(pair.back,x);
    let b=paintAlpha(pair.front,x);
    let w=blendWeight(spec,pair.mask,x,y,b);
    if w==0f64 && spec.copy {
        let values=repeat_until(spec.channels,output.samples,fn(s)=>false,fn(c)=>fn(s)=>s.push(pair.back.data.at_or(x*spec.channels+c,0f64)/pair.back.scale));
        return CompositeRow{samples:values,error:output.error,failed:output.failed};
    }
    let alpha=if spec.ignore {a} else {coverage(a,w)};
    return appendComponents(pair,spec,x,a,b,w,alpha,output);
}
fn appendComponents(pair:Pair,spec:Blend,x:u32,a:f64,b:f64,w:f64,alpha:f64,output:CompositeRow)->CompositeRow {
    let strict=spec.limited && !spec.clampOutput && !spec.clampMode;
    let factor=gainFor(spec,alpha);
    var out:Buffer<f64>=output.samples;
    var error:f64=output.error;
    var failed:Bool=output.failed;
    for c in seq(spec.colors) {
        let value=blendValue(spec,pair.back,pair.front,x,c,a,b,w,alpha);
        if strict && !failed && (value< -3.552713678800501e-15f64 || value>1.0000000000000036f64) {
            failed=true;
            error=value;
        }
        let result=if strict {unit(value)} else {value};
        out=out.push(if factor==0f64 {0f64} else {result*factor});
    }
    if spec.channels>spec.colors {out=out.push(alpha);}
    return CompositeRow{samples:out,error:error,failed:failed};
}
pub fn blendRow(back:Paint,front:Paint,maskValues:List<f64>,spec:Blend,width:u32,y:f64)->BlendRow {
    let pair=Pair{back:back,front:front,mask:maskValues};
    let start=CompositeRow{samples:Buffer.empty(),error:0f64,failed:false};
    let row=repeat_until(width,start,fn(s)=>s.failed,fn(x)=>fn(s)=>appendPixel(pair,spec,x,y,s));
    return BlendRow{samples:row.samples.freeze(),error:row.error,failed:row.failed};
}
pub fn gaussianPlans(radius:u32,sigma:f64)->List<Plan> {
    if radius==0 {return [];}
    let row=weights(radius,sigma);
    let mid=f64_from_u32(radius);
    return [linePlan(row,mid,1f64,0f64,1f64),linePlan(row,mid,0f64,1f64,1f64)];
}
fn blurVector(angle:f64)->UV {
    let rad=radians(angle);
    return uv(snap(m.cos(rad)),snap(m.sin(rad)));
}
pub fn directionalPlan(radius:f64,samples:u32,angle:f64)->Plan {
    let v=blurVector(angle);
    let count=f64_from_u32(samples);
    let row=buffer_fill(samples,1f64/count).freeze();
    return linePlan(row,(count-1f64)/2f64,v.x,v.y,sampleStep(radius,count));
}
pub fn anisotropicPlans(a:u32,b:u32,sx:f64,sy:f64,angle:f64)->List<Plan> {
    let v=blurVector(angle);
    var plans:Buffer<Plan>=Buffer.empty();
    if a>0 {plans=plans.push(linePlan(weights(a,sx),f64_from_u32(a),v.x,v.y,1f64));}
    if b>0 {plans=plans.push(linePlan(weights(b,sy),f64_from_u32(b),-v.y,v.x,1f64));}
    return plans.freeze();
}
pub fn filterPasses(data:List<f64>,grid:Grid,plans:List<Plan>,amount:f64)->List<f64> {
    var samples:List<f64>=data;
    for plan in plans {samples=convolve(samples,grid,plan);}
    return if amount==1f64 {samples} else {blendPass(data,samples,amount)};
}

// Normal transforms batch native channel decoding and vector operations.
// Signed orientation is undone before mixing. The host writes the target ABI.
record NormalPlane {data:List<f64>,stride:u32,scale:f64,sign:f64,premul:Bool,alpha:Bool,}
record NormalPixel {vector:r.Point,fourth:f64,}
record NormalOp {op:u32,axis:r.Point,degrees:f64,method:u32,amount:f64,}
fn normalPixel(source:NormalPlane,p:u32)->NormalPixel {
    let i=p*source.stride;
    let a=if source.stride==4 {source.data.at_or(i+3,0f64)/source.scale} else {1f64};
    let x=normalRead(source.data.at_or(i,0f64),source.scale,source.premul,a,0f64);
    let y=normalRead(source.data.at_or(i+1,0f64),source.scale,source.premul,a,0f64);
    let z=normalRead(source.data.at_or(i+2,0f64),source.scale,source.premul,a,1f64);
    return NormalPixel{vector:r.point(x,y*source.sign,z),fourth:a};
}
fn normalTransform(v:r.Point,other:NormalPlane,p:u32,gate:f64,plan:NormalOp,matrix:r.Matrix)->r.Point {
    if plan.op==0 {return v;}
    if plan.op==1 {return g.norm(v,plan.axis);}
    if plan.op==2 {return invert(v,plan.axis);}
    if plan.op==3 {return rotate(matrix,g.norm(v,r.point(0f64,0f64,1f64)));}
    let layer=normalPixel(other,p);
    if !(g.largest(layer.vector)<m.infinity()) {return layer.vector;}
    let w=gate*plan.amount*(if other.alpha {layer.fourth} else {1f64});
    return mixNormals(v,layer.vector,plan.method,w);
}
pub fn normalBatch(source:NormalPlane,other:NormalPlane,plan:NormalOp,maskValues:List<f64>,count:u32)->List<f64> {
    let matrix=rotation(plan.axis,plan.degrees);
    var out:Buffer<f64>=Buffer.empty();
    for p in seq(count) {
        let pixel=normalPixel(source,p);
        let gate=maskValues.at_or(p,1f64);
        let v=if g.largest(pixel.vector)<m.infinity() {normalTransform(pixel.vector,other,p,gate,plan,matrix)} else {pixel.vector};
        out=out.push(v.x).push(v.y).push(v.z).push(pixel.fourth);
    }
    return out.freeze();
}
pub fn heightBatch(base:List<f64>,layer:List<f64>,maskValues:List<f64>,offset:f64,bias:f64,softness:f64,opacity:f64,linear:Bool)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    var p:u32=0;
    for a in base {
        let b=layer.at_or(p,0f64)+offset;
        let gate=maskValues.at_or(p,1f64)*opacity;
        let w=if linear {gate} else {heightWeight(a,b,bias,softness,gate)};
        out=out.push(b).push(w).push(mix(a,b,w));
        p=p+1;
    }
    return out.freeze();
}
pub fn repeatPixel(pixel:List<f64>,count:u32)->List<f64> {
    let channels=length(pixel);
    return buffer_fill(count*channels,0f64).freeze().map_indexed(fn(i)=>fn(x)=>pixel.at_or(rem_or(i,channels,0),0f64));
}
pub fn reliefBatch(data:List<f64>,divisor:f64,scale:f64,offset:f64)->List<f64> {
    return data.map(fn(x)=>relief(x/divisor,scale,offset));
}
pub fn displayBatch(data:List<f64>,stride:u32,maximum:f64)->List<f64> {
    return data.map_indexed(fn(i)=>fn(x)=>quantize(x,if stride==4 && word_and(i,3)==3 {maximum} else {1f64}));
}

// Stream decoded lanes in bounded batches. The histogram retains the
// observed range independently of the clipped domain used for binning.
record Statistics {count:u32,below:u32,above:u32,min:f64,max:f64,inMin:f64,inMax:f64,counts:List<u32>,}
pub fn statistics(values:List<f64>,previous:Statistics,low:f64,high:f64)->Statistics {
    let bins=length(previous.counts);
    var counts:Buffer<u32>=Buffer.empty();
    for c in previous.counts {counts=counts.push(c);}
    var stats:Statistics=previous;
    for x in values {
        let inside=stats.count-stats.below-stats.above;
        let current=Statistics{..stats,count:stats.count+1,
            min:if stats.count==0 {x} else {m.min(stats.min,x)},max:if stats.count==0 {x} else {m.max(stats.max,x)}};
        if x<low {stats=Statistics{..current,below:current.below+1};}
        else {
            if x>high {stats=Statistics{..current,above:current.above+1};}
            else {
                stats=Statistics{..current,inMin:if inside==0 {x} else {m.min(stats.inMin,x)},
                    inMax:if inside==0 {x} else {m.max(stats.inMax,x)}};
                if bins>0 {
                    let i=g.unsigned(histIndex(x,low,high,f64_from_u32(bins),false));
                    let k=counts.at_or(i,0);
                    counts=counts.set(i,k+1);
                }
            }
        }
    }
    return Statistics{..stats,counts:counts.freeze()};
}
pub fn distribution(counts:List<u32>)->List<f64> {
    var first:u32=0;
    var total:u32=0;
    for k in counts {
        if first==0 {first=k;}
        total=total+k;
    }
    if first==total {return [];}
    var sum:u32=0;
    var output:Buffer<f64>=Buffer.empty();
    for k in counts {
        sum=sum+k;
        output=output.push(cumulative(f64_from_u32(sum),f64_from_u32(first),f64_from_u32(total-first)));
    }
    return output.freeze();
}
pub fn equalize(value:f64,low:f64,high:f64,left:f64,right:f64,cdf:List<f64>)->f64 {
    if value<low || value>high {return value;}
    if value<=left {return low;}
    if value>=right {return high;}
    let bin=histIndex(value,low,high,f64_from_u32(length(cdf)),true);
    let a=cdf.at_or(g.unsigned(floor(bin)),0f64);
    let b=cdf.at_or(g.unsigned(0f64-floor(0f64-bin)),0f64);
    return mix(low,high,mix(a,b,bin-floor(bin)));
}

// A box mip is a weighted area average, with alpha applied to each
// individual tap before multiplying its straight linear color.
record MipGrid {width:u32,height:u32,outWidth:u32,outHeight:u32,channels:u32,straight:Bool,}
record MipSpan {left:f64,right:f64,size:f64,start:u32,count:u32,}
fn mipSpan(index:u32,src:u32,dst:u32)->MipSpan {
    let size=f64_from_u32(src)/f64_from_u32(dst);
    let left=f64_from_u32(index)*size;
    let right=f64_from_u32(index+1)*size;
    let start=g.unsigned(floor(left));
    let end=g.unsigned(m.min(f64_from_u32(src),0f64-floor(0f64-right)));
    return MipSpan{left:left,right:right,size:size,start:start,count:end-start};
}
pub fn mipRows(start:u32,count:u32,grid:MipGrid)->List<u32> {
    let a=mipSpan(start,grid.height,grid.outHeight);
    let b=mipSpan(start+count-1,grid.height,grid.outHeight);
    return [a.start,b.start+b.count];
}
fn mipWeight(span:MipSpan,i:u32)->f64 {return area(span.left,span.right,f64_from_u32(i),span.size);}
fn mipPixel(data:List<f64>,grid:MipGrid,x:MipSpan,y:MipSpan,row:u32,c:u32)->f64 {
    var sum:f64=0f64;
    for j in seq(y.count) {
        let wy=mipWeight(y,j+y.start);
        for i in seq(x.count) {
            let base=((j+y.start-row)*grid.width+x.start+i)*grid.channels;
            let w=mipWeight(x,i+x.start)*wy;
            let gain=if grid.straight && c+1<grid.channels {w*data.at_or(base+grid.channels-1,0f64)} else {w};
            sum=sum+gain*data.at_or(base+c,0f64);
        }
    }
    return sum;
}
pub fn mipBatch(data:List<f64>,grid:MipGrid,start:u32,count:u32,row:u32)->List<f64> {
    let xs=seq(grid.outWidth).map(fn(i)=>mipSpan(i,grid.width,grid.outWidth));
    let channels=seq(grid.channels);
    var output:Buffer<f64>=Buffer.empty();
    for j in seq(count) {
        let y=mipSpan(start+j,grid.height,grid.outHeight);
        for x in xs {
            for c in channels {output=output.push(mipPixel(data,grid,x,y,row,c));}
        }
    }
    return output.freeze();
}
pub fn centers(size:u32)->List<f64> {
    return seq(size).map(fn(i)=>center(f64_from_u32(i),f64_from_u32(size)));
}

record Adjustment {mode:u32,args:List<f64>,cdf:List<f64>,palette:List<r.Point>,}
fn adjustLane(value:f64,op:Adjustment)->f64 {
    let a=op.args.at_or(0,0f64);
    let b=op.args.at_or(1,0f64);
    let c=op.args.at_or(2,0f64);
    let d=op.args.at_or(3,0f64);
    if op.mode==0 {return levels(value,a,b,c,d,op.args.at_or(4,1f64));}
    if op.mode==1 {return shift(value,a,b,c);}
    if op.mode==2 {return fade(a-value,b);}
    if op.mode==3 {return interval(value,a,b,c);}
    if op.mode==4 {return equalize(value,a,b,c,d,op.cdf);}
    if op.mode==5 {return value*a;}
    if op.mode==6 {return contrast(value,a,b);}
    if op.mode==7 {return flip(value,a);}
    return posterize(value,a,b,c);
}
fn nearestSwatch(p:r.Point,colors:List<r.Point>)->r.Point {
    var selected:r.Point=colors.at_or(0,p);
    var best:f64=paletteDistance(p,selected);
    for entry in colors {
        let d=paletteDistance(p,entry);
        if d<best {best=d;selected=entry;}
    }
    return selected;
}
// Material planes are sampled in linear light and unassociated space.
// Kinds: numeric, bounded scalar, flow, tangent normal, world normal, color.
record MaterialPlane {grid:Grid,samples:NormalPlane,kind:u32,linear:Bool,}
record MaterialValue {x:f64,y:f64,z:f64,w:f64,a:f64,bounds:f64,error:u32,}
record MaterialStack {back:MaterialPlane,front:MaterialPlane,mask:MaterialPlane,below:MaterialPlane,above:MaterialPlane,}
record MaterialRule {matrix:r.Matrix,vector:List<f64>,mode:u32,opacity:f64,amount:f64,local:Bool,limited:Bool,
    height:Bool,offset:f64,bias:f64,softness:f64,neutral:f64,rgba:Bool,}
fn materialEmpty()->MaterialValue {
    return MaterialValue{x:0f64,y:0f64,z:0f64,w:0f64,a:0f64,bounds:0f64,error:0};
}
fn materialDefault(rule:MaterialRule,kind:u32)->MaterialValue {
    let x=rule.neutral;
    return MaterialValue{x:x,y:x,z:x,w:if kind==3 || kind==4 {1f64} else {x},a:if rule.rgba {0f64} else {1f64},bounds:0f64,error:0};
}
fn materialLane(s:NormalPlane,i:u32,c:u32)->f64 {
    return if c<s.stride {s.data.at_or(i+c,0f64)/s.scale} else {0f64};
}
fn materialRead(plane:MaterialPlane,i:u32)->MaterialValue {
    let s=plane.samples;
    if plane.kind==3 || plane.kind==4 {
        let p=normalPixel(s,quot_or(i,s.stride,0));
        let v=p.vector;
        return MaterialValue{x:v.x,y:v.y,z:v.z,w:p.fourth,a:if s.alpha {p.fourth} else {1f64},bounds:1f64,
            error:if g.largest(v)<m.infinity() {0} else {2}};
    }
    let x=materialLane(s,i,0);
    if s.stride==1 {
        let bad=plane.kind==1 && (x<0f64 || x>1f64);
        return MaterialValue{x:x,y:0f64,z:0f64,w:0f64,a:1f64,bounds:1f64,error:if bad {1} else {0}};
    }
    let y=materialLane(s,i,1);
    let z=materialLane(s,i,2);
    let w=materialLane(s,i,3);
    let bad=plane.kind==1 && (unit(x)!=x || unit(y)!=y || unit(z)!=z || unit(w)!=w);
    return MaterialValue{x:x,y:y,z:z,w:w,a:if plane.kind==5 {w} else {1f64},bounds:1f64,error:if bad {1} else {0}};
}
fn materialTap(plane:MaterialPlane,t:Tap,sum:MaterialValue)->MaterialValue {
    if t.w<=0f64 || sum.error!=0 {return sum;}
    let grid=plane.grid;
    let i=pixelIndex(grid,t.x,t.y,0);
    if i>=length(plane.samples.data) {return sum;}
    let p=materialRead(plane,i);
    let signed=plane.kind==2 || plane.kind==3;
    let u=if signed && grid.u==3 {reflected(t.x,f64_from_u32(grid.width))} else {1f64};
    let v=if signed && grid.v==3 {reflected(t.y,f64_from_u32(grid.height))} else {1f64};
    let a=t.w*p.a;
    return MaterialValue{x:sum.x+a*(p.x*u),y:sum.y+a*(p.y*v),z:sum.z+a*p.z,w:sum.w+a*p.w,
        a:sum.a+a,bounds:sum.bounds+t.w,error:p.error};
}
fn materialSample(plane:MaterialPlane,q:UV)->MaterialValue {
    let grid=plane.grid;
    let x=coordinate(q.x,grid.u)*f64_from_u32(grid.width);
    let y=coordinate(q.y,grid.v)*f64_from_u32(grid.height);
    if !plane.linear {
        let hit=materialTap(plane,tap(floor(x),floor(y),1f64),materialEmpty());
        return normalizedMaterial(hit);
    }
    let t=taps(x-0.5f64,y-0.5f64,1f64);
    let a=materialTap(plane,tap(t.x,t.y,t.tl),materialEmpty());
    if t.tr==0f64 && t.bl==0f64 && t.br==0f64 { return normalizedMaterial(a); }
    let b=materialTap(plane,tap(t.x+1f64,t.y,t.tr),a);
    let c=materialTap(plane,tap(t.x,t.y+1f64,t.bl),b);
    return normalizedMaterial(materialTap(plane,tap(t.x+1f64,t.y+1f64,t.br),c));
}
fn normalizedMaterial(p:MaterialValue)->MaterialValue {
    if p.a==0f64 {return p;}
    return MaterialValue{..p,x:p.x/p.a,y:p.y/p.a,z:p.z/p.a,w:p.w/p.a};
}
fn present(plane:MaterialPlane)->Bool {return length(plane.samples.data)>0;}
fn materialWeight(stack:MaterialStack,rule:MaterialRule,p:MaterialValue,q:UV,t:UV)->MaterialValue {
    if p.error!=0 || p.a==0f64 {return p;}
    var gate:f64=1f64;
    if present(stack.mask) {
        let maskValue=materialSample(stack.mask,if rule.local {t} else {q});
        if maskValue.error!=0 {return MaterialValue{..p,error:3};}
        gate=layerGate(maskValue.x,maskValue.bounds,p.bounds,rule.local);
    }
    let weight=strength(p.a,gate,rule.opacity,rule.amount);
    if weight==0f64 || !present(stack.above) {return MaterialValue{..p,a:weight};}
    // The foreground height already uses the same grid and sampling as the gate.
    let high=if rule.height {p} else {materialSample(stack.above,t)};
    if high.a==0f64 {return MaterialValue{..p,a:0f64};}
    let difference=elevation(high.x,rule.offset,materialSample(stack.below,q).x,rule.bias);
    if !(m.abs(difference)<m.infinity()) {return MaterialValue{..p,error:4};}
    return MaterialValue{..p,a:weight*heightWeight(0f64,difference,0f64,rule.softness,1f64)};
}
fn materialVector(matrix:List<f64>,p:MaterialValue,normal:Bool)->UV {
    let a=matrix.at_or(0,0f64);
    let b=matrix.at_or(1,0f64);
    let c=matrix.at_or(2,0f64);
    let d=matrix.at_or(3,0f64);
    return if normal {tangent(a,b,c,d,p.x,p.y)} else {flow(a,b,c,d,p.x,p.y)};
}
fn materialNormal(kind:u32,rule:MaterialRule,base:MaterialValue,p:MaterialValue,alpha:f64)->MaterialValue {
    let flat=r.point(0f64,0f64,1f64);
    let basis=if base.a!=0f64 && base.bounds>0f64 {r.point(base.x,base.y,base.z)} else {flat};
    let xy=if kind==3 {materialVector(rule.vector,p,true)} else {uv(p.x,p.y)};
    let weight=if alpha==0f64 {0f64} else {p.a/alpha};
    let v=if p.a==0f64 {flat} else {mixNormals(basis,r.point(xy.x,xy.y,p.z),rule.mode,weight)};
    return MaterialValue{..p,x:v.x,y:v.y,z:v.z,w:if rule.rgba {alpha} else {base.w},a:alpha};
}
fn materialBlend(kind:u32,rule:MaterialRule,base:MaterialValue,p:MaterialValue)->MaterialValue {
    if base.error!=0 {return base;}
    let alpha=coverage(base.a,p.a);
    if kind==3 || kind==4 {return materialNormal(kind,rule,base,p,alpha);}
    if kind==5 {
        return MaterialValue{..p,x:layerColor(rule.mode,base.x,p.x,base.a,p.a,alpha,rule.limited),
            y:layerColor(rule.mode,base.y,p.y,base.a,p.a,alpha,rule.limited),
            z:layerColor(rule.mode,base.z,p.z,base.a,p.a,alpha,rule.limited),a:alpha};
    }
    let xy=if kind==2 {materialVector(rule.vector,p,false)} else {uv(p.x,p.y)};
    let offset=if rule.height {rule.offset} else {0f64};
    return MaterialValue{..p,x:layerValue(rule.mode,base.x,xy.x,offset,p.a,kind==1),
        y:layerValue(rule.mode,base.y,xy.y,offset,p.a,kind==1),z:layerValue(rule.mode,base.z,p.z,offset,p.a,kind==1),
        w:layerValue(rule.mode,base.w,p.w,offset,p.a,kind==1)};
}
fn materialPixel(stack:MaterialStack,rule:MaterialRule,grid:Grid,i:u32)->MaterialValue {
    let u=center(f64_from_u32(rem_or(i,grid.width,0)),f64_from_u32(grid.width));
    let v=center(f64_from_u32(quot_or(i,grid.width,0)),f64_from_u32(grid.height));
    let t=project(rule.matrix,u,v);
    let valid=m.abs(t.x)<=1e9f64 && m.abs(t.y)<=1e9f64;
    let p=if valid {materialWeight(stack,rule,materialSample(stack.front,t),uv(u,v),t)} else {materialEmpty()};
    if p.error!=0 {return p;}
    let back=present(stack.back);
    if p.a==0f64 && back {return MaterialValue{..p,bounds: -1f64};}
    let base=if back {materialRead(stack.back,i*stack.back.grid.channels)} else {materialDefault(rule,stack.front.kind)};
    return materialBlend(stack.front.kind,rule,base,p);
}
pub fn materials(stack:MaterialStack,rule:MaterialRule,start:u32,count:u32)->List<MaterialValue> {
    let grid=if present(stack.back) {stack.back.grid} else {stack.front.grid};
    return seq(count).map(fn(i)=>materialPixel(stack,rule,grid,start+i));
}

pub fn materialActive(keep:Bool,opacity:f64,amount:f64)->Bool {
    return !keep && opacity!=0f64 && amount!=0f64;
}
pub fn encodedLane(x:f64,associated:Bool,stored:f64,alpha:f64)->f64 {
    if !associated {return x;}
    return if stored==0f64 {0f64} else {x*alpha};
}

// Callbacks supply decoded color samples and authored curve evaluations.
// Channel selection, transparent-sample exclusion, and all mask weights
// are shared by the correction, measurement and color selection passes.
record ScanPoint {i:u32,a:f64,visible:Bool,}
pub fn scanline(data:List<f64>,stride:u32,alpha:Bool,scale:f64)->List<ScanPoint> {
    let count=quot_or(length(data),stride,0);
    var output:Buffer<ScanPoint>=Buffer.empty();
    for p in seq(count) {
        let i=p*stride;
        let a=if alpha {data.at_or(i+stride-1,0f64)/scale} else {1f64};
        output=output.push(ScanPoint{i:i,a:a,visible:a!=0f64});
    }
    return output.freeze();
}
fn measurement(rgb:r.Point,alpha:f64,channel:u32)->f64 {
    if channel==1 {return luminance(rgb.x,rgb.y,rgb.z);}
    if channel==3 {return rgb.y;}
    if channel==4 {return rgb.z;}
    if channel==5 {return alpha;}
    return rgb.x;
}
fn black()->r.Point {return r.point(0f64,0f64,0f64);}
pub fn measurements(row:List<ScanPoint>,rgb:List<r.Point>,channel:u32,include:Bool)->List<f64> {
    var output:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for p in row {
        if include || p.visible {
            let v=rgb.at_or(i,black());
            output=output.push(measurement(v,p.a,channel));
            if channel==0 {output=output.push(v.y);output=output.push(v.z);}
        }
        i=i+1;
    }
    return output.freeze();
}
record SelectPlan {color:Bool,channel:u32,level:f64,softness:f64,target:r.Point,chroma:Bool,useAlpha:Bool,invert:Bool,}
fn selected(p:ScanPoint,v:r.Point,plan:SelectPlan)->f64 {
    let gate=if plan.useAlpha {p.a} else {1f64};
    if gate==0f64 {return 0f64;}
    let weight=if plan.color {colorWeight(v,plan.target,plan.chroma,plan.level,plan.softness)}
        else {fade(plan.level-measurement(v,p.a,plan.channel),plan.softness)};
    return mask(gate,weight,plan.invert);
}
pub fn masks(row:List<ScanPoint>,rgb:List<r.Point>,plan:SelectPlan)->List<f64> {
    return row.map_indexed(fn(i)=>fn(p)=>selected(p,rgb.at_or(i,black()),plan));
}
record Correction {value:r.Point,changed:Bool,}
fn corrected(value:r.Point,feature:r.Point,op:Adjustment)->Correction {
    if op.mode==9 {return Correction{value:nearestSwatch(value,op.palette),changed:true};}
    if op.mode==10 || op.mode==11 {
        let v=grade(value.x,value.y,value.z,op.mode==10,op.args.at_or(0,0f64),op.args.at_or(1,1f64),
            op.args.at_or(2,0f64),op.args.at_or(3,1f64));
        return Correction{value:v,changed:true};
    }
    if op.mode==12 {
        let w=op.args.at_or(0,0f64)*colorWeight(feature,op.palette.at_or(0,black()),op.args.at_or(1,0f64)!=0f64,
            op.args.at_or(2,0f64),op.args.at_or(3,0f64));
        let target=op.palette.at_or(1,black());
        return Correction{value:r.point(mix(value.x,target.x,w),mix(value.y,target.y,w),mix(value.z,target.z,w)),changed:w!=0f64};
    }
    if op.mode==13 {return Correction{value:value,changed:true};}
    return Correction{value:r.point(adjustLane(value.x,op),adjustLane(value.y,op),adjustLane(value.z,op)),changed:true};
}
pub fn corrections(row:List<ScanPoint>,rgb:List<r.Point>,features:List<r.Point>,op:Adjustment)->List<Correction> {
    return row.map_indexed(fn(i)=>fn(p)=>if p.visible && op.mode!=14 {
        corrected(rgb.at_or(i,black()),features.at_or(i,black()),op)
    } else {Correction{value:black(),changed:false}});
}
pub fn adjustRange(position:f64,span:f64)->List<f64> {return [position-span/2f64,position+span/2f64];}

fn percentileKey(v:f64)->u64 {
    let bits=f64_bits(v);
    let sign:u64=9223372036854775808;
    return if bits>=sign {bits^18446744073709551615} else {bits^sign};
}
fn percentileNumber(key:u64)->f64 {
    let sign:u64=9223372036854775808;
    return if key>=sign {f64_from_bits(key^sign)} else {f64_from_bits(key^18446744073709551615)};
}
fn percentile(keys:List<u64>,p:f64)->f64 {
    let index=p*f64_from_u32(length(keys)-1);
    let a=percentileNumber(keys.at_or(g.unsigned(floor(index)),0));
    let b=percentileNumber(keys.at_or(g.unsigned(0f64-floor(0f64-index)),0));
    return mix(a,b,index-floor(index));
}
pub fn quantiles(values:List<f64>,percentiles:List<f64>)->List<f64> {
    let keys=values.map(fn(x)=>percentileKey(x)).sort();
    return percentiles.map(fn(p)=>percentile(keys,p));
}
pub fn needsQuantiles(count:u32,low:f64,high:f64,a:f64,b:f64)->Bool {
    return count>0 && low!=high && (a!=0f64 || b!=1f64);
}
pub fn channelsForCurve(components:u32,selected:u32)->List<u32> {
    return seq(components).filter(fn(i)=>selected==0 || selected==i+1);
}
pub fn neutralHue(hsl:Bool,shift:f64,saturation:f64,lightness:f64,factor:f64,strict:Bool)->Bool {
    return shift==0f64 && saturation==1f64 && (if hsl {lightness==0f64} else {factor==1f64}) && strict;
}

// Normal-space conversion. Frame maps are only validated for visible
// source pixels. A fixed basis is checked even on a fully transparent image.
record FrameAxis {plane:NormalPlane,raw:Bool,axis:r.Point,}
record FrameInfo {n:FrameAxis,t:FrameAxis,signs:List<f64>,hand:f64,mask:Bool,scale:f64,world:Bool,}
record Framed {v:r.Point,w:f64,error:u32,}
fn frameAxis(source:FrameAxis,p:u32,code:u32)->Framed {
    let plane=source.plane;
    if length(plane.data)==0 {return Framed{v:source.axis,w:1f64,error:0};}
    if source.raw {
        let v=r.point(plane.data.at_or(p*3,0f64),plane.data.at_or(p*3+1,0f64),plane.data.at_or(p*3+2,0f64));
        return Framed{v:v,w:1f64,error:if g.largest(v)>1e6f64 {code+1} else {0}};
    }
    let q=normalPixel(plane,p);
    let error:u32=if !(g.largest(q.vector)<m.infinity()) {1} else {if plane.alpha && q.fourth==0f64 {code} else {0}};
    return Framed{v:q.vector,w:q.fourth,error:error};
}
record Oriented {matrix:r.Matrix,error:u32,}
fn frameBasis(axis:r.Point,t:r.Point,sign:f64,world:Bool)->Oriented {
    let flat=r.point(0f64,0f64,1f64);
    let a=g.norm(axis,flat);
    let b=orthogonal(a,t);
    let matrix=basis(a,g.norm(b,flat),sign);
    return Oriented{matrix:if world {matrix} else {transpose(matrix)},
        error:if g.len(axis)<=1e-9f64 || g.len(b)<=1e-9f64 {7} else {0}};
}
fn frameAt(frame:FrameInfo,p:u32,constant:Oriented)->Oriented {
    if length(frame.signs)==0 && length(frame.n.plane.data)==0 {return constant;}
    let normal=frameAxis(frame.n,p,2);
    if normal.error!=0 {return Oriented{..constant,error:normal.error};}
    let tangent=frameAxis(frame.t,p,4);
    if tangent.error!=0 {return Oriented{..constant,error:tangent.error};}
    let hand=frame.signs.at_or(p,frame.hand);
    let sign=if frame.mask {if hand<frame.scale/2f64 {-1f64} else {1f64}} else {hand};
    if !frame.mask && (m.abs(sign)!=1f64 || frame.scale>1f64) {return Oriented{..constant,error:6};}
    return frameBasis(normal.v,tangent.v,sign,frame.world);
}
fn framedPixel(source:NormalPlane,frame:FrameInfo,p:u32,constant:Oriented)->Framed {
    let pixel=normalPixel(source,p);
    let flat=r.point(0f64,0f64,1f64);
    if !(g.largest(pixel.vector)<m.infinity()) {return Framed{v:flat,w:pixel.fourth,error:1};}
    if source.alpha && pixel.fourth==0f64 {return Framed{v:flat,w:pixel.fourth,error:0};}
    let axes=frameAt(frame,p,constant);
    return Framed{v:rotate(axes.matrix,g.norm(pixel.vector,flat)),w:pixel.fourth,error:axes.error};
}
pub fn normalFrames(source:NormalPlane,frame:FrameInfo,count:u32)->List<Framed> {
    let constant=frameBasis(frame.n.axis,frame.t.axis,frame.hand,frame.world);
    if length(frame.signs)==0 && length(frame.n.plane.data)==0 && constant.error!=0 {
        return [Framed{v:black(),w:0f64,error:constant.error}];
    }
    return seq(count).map(fn(i)=>framedPixel(source,frame,i,constant));
}

record TextureTap {index:u32,weight:f64,}
record TextureLevel {index:u32,addresses:List<TextureTap>,u:f64,v:f64,weight:f64,}
record TextureSample {x:f64,y:f64,z:f64,a:f64,weight:f64,raw:Bool,}
record MipSize {width:u32,height:u32,}
pub fn topMip(width:u32,height:u32)->u32 {
    return g.unsigned(floor(m.log2(m.max(f64_from_u32(width),f64_from_u32(height)))));
}
pub fn mipSize(width:u32,height:u32,level:u32)->MipSize {
    let x=wrapping_shr(width,level);
    let y=wrapping_shr(height,level);
    return MipSize{width:if x==0 {1} else {x},height:if y==0 {1} else {y}};
}
fn textureLevel(grid:Grid,index:u32,u:f64,v:f64,linear:Bool,weight:f64)->TextureLevel {
    let size=mipSize(grid.width,grid.height,index);
    let level=Grid{..grid,width:size.width,height:size.height};
    let points=textureFootprint(level.width,level.height,u,v,linear,weight);
    var output:Buffer<TextureTap>=Buffer.empty();
    for q in points {
        let i=pixelIndex(level,q.x,q.y,0);
        if q.w>0f64 && i<level.width*level.height*level.channels {
            output=output.push(TextureTap{index:i,weight:q.w});
        }
    }
    return TextureLevel{index:index,addresses:output.freeze(),u:u,v:v,weight:weight};
}
pub fn texturePlan(grid:Grid,u:f64,v:f64,mip:f64,linear:Bool,interpolate:Bool)->List<TextureLevel> {
    let level=m.min(mip,f64_from_u32(topMip(grid.width,grid.height)));
    let base=if interpolate {floor(level)} else {n.round(level)};
    let fraction=if interpolate {level-base} else {0f64};
    let x=coordinate(u,grid.u);
    let y=coordinate(v,grid.v);
    let first=textureLevel(grid,g.unsigned(base),x,y,linear,1f64-fraction);
    if fraction==0f64 {return [first];}
    return [first,textureLevel(grid,g.unsigned(base)+1,x,y,linear,fraction)];
}
pub fn textureResult(samples:List<TextureSample>,color:Bool,limited:Bool)->List<f64> {
    var x:f64=0f64;
    var y:f64=0f64;
    var z:f64=0f64;
    var alpha:f64=0f64;
    for p in samples {
        let w=if p.raw && color {p.a*p.weight} else {p.weight};
        x=x+w*p.x;
        y=y+w*p.y;
        z=z+w*p.z;
        alpha=alpha+p.a*p.weight;
    }
    if !color {return [if limited {unit(x)} else {x}];}
    if alpha==0f64 {return [0f64,0f64,0f64,0f64];}
    return [x/alpha,y/alpha,z/alpha,unit(alpha)];
}

record ConvertPlan {stride:u32,count:u32,divisor:f64,sourceAlpha:Bool,sourceColor:Bool,targetColor:Bool,
    colorTransform:Bool,associated:Bool,measure:Bool,}
record Converted {a:f64,discard:Bool,values:List<f64>,low:f64,high:f64,clip:Bool,}
fn convertedPixel(data:List<f64>,p:u32,plan:ConvertPlan,color:r.Point,raw:r.Point)->Converted {
    let i=p*plan.stride;
    let a=if plan.sourceAlpha {data.at_or(i+plan.stride-1,0f64)/plan.divisor} else {1f64};
    let gain=if plan.associated {a} else {1f64};
    let values=if plan.colorTransform {
        if plan.targetColor {[color.x*gain,color.y*gain,color.z*gain]} else {[luminance(color.x,color.y,color.z)]}
    } else {seq(plan.count).map(fn(c)=>data.at_or(i+c,0f64)/plan.divisor)};
    let samples=if plan.colorTransform && plan.targetColor {[raw.x,raw.y,raw.z]} else {values};
    let lo=foldl(samples,m.infinity(),fn(x)=>fn(s)=>m.min(s,x));
    let hi=foldl(samples,-m.infinity(),fn(x)=>fn(s)=>m.max(s,x));
    return Converted{a:a,discard:plan.sourceColor && a!=1f64,values:values,low:lo,high:hi,
        clip:plan.measure && (a>0f64 || !plan.targetColor) && (lo< -1e-7f64 || hi>1f64+1e-7f64)};
}
pub fn convertBatch(data:List<f64>,colors:List<r.Point>,raw:List<r.Point>,plan:ConvertPlan)->List<Converted> {
    return seq(quot_or(length(data),plan.stride,0)).map(fn(i)=>convertedPixel(data,i,plan,
        colors.at_or(i,black()),raw.at_or(i,black())));
}
pub fn zeroCoverage(associated:Bool,stored:f64)->Bool {return associated && stored==0f64;}

pub fn textureFootprint(width:u32,height:u32,u:f64,v:f64,linear:Bool,weight:f64)->List<Tap> {
    let x=u*f64_from_u32(width);
    let y=v*f64_from_u32(height);
    if !linear {return [tap(floor(x),floor(y),weight)];}
    let t=taps(x-0.5f64,y-0.5f64,weight);
    return [tap(t.x,t.y,t.tl),tap(t.x+1f64,t.y,t.tr),tap(t.x,t.y+1f64,t.bl),tap(t.x+1f64,t.y+1f64,t.br)];
}
pub fn mipSchedule(width:u32,height:u32,current:u32,index:u32)->List<MipSize> {
    if current>index {return [];}
    return seq(index+1-current).map(fn(i)=>mipSize(width,height,current+i));
}
pub fn flatBounds(values:List<f64>)->Bool {
    return length(values)==0 || values.at_or(0,0f64)==values.at_or(1,0f64);
}
pub fn inverseLinear(a:f64,b:f64,c:f64,d:f64,det:f64)->List<f64> {
    return [d/det,-b/det,-c/det,a/det];
}
