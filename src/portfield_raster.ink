module StudioPortfieldRaster;
import "js_number.ink" as n;
import "js_math.ink" as m;

pub fn low(a:f64,b:f64)->f64 {return m.min(a,b);}
pub fn high(a:f64,b:f64)->f64 {return m.max(a,b);}
pub fn clamp(x:f64,a:f64,b:f64)->f64 {return low(b,high(a,x));}
pub fn byte(x:f64)->f64 {return n.round(clamp(x,0f64,255f64));}
pub fn alpha(x:f64)->f64 {return clamp(x/255f64,0f64,1f64);}
pub fn luma(x:f64,y:f64,z:f64)->f64 {return 0.2126f64*x+0.7152f64*y+0.0722f64*z;}
pub fn cover(x:f64,s:f64,invert:Bool)->f64 {
    let a=clamp(x/s,0f64,1f64);
    return if invert {1f64-a} else {a};
}
pub fn masked(a:f64,b:f64)->f64 {return byte(a*b);}
pub fn index(x:f64,y:f64,w:f64,c:f64)->f64 {return (y*w+x)*c;}
pub fn offset(p:f64,x:f64)->f64 {return p-x;}
pub fn scale(p:f64,w:f64,v:f64)->f64 {return p*w/v;}
pub fn nearest(i:f64,a:f64,b:f64)->f64 {return low(a-1f64,floor((i+0.5f64)*a/b));}
record Parts { first:f64, last:f64, fraction:f64, }
pub fn parts(i:f64,a:f64,b:f64)->Parts {
    let p=clamp((i+0.5f64)*a/b-0.5f64,0f64,a-1f64);
    let f=floor(p);
    return Parts{first:f,last:low(f+1f64,a-1f64),fraction:p-f};
}
record Weights {a:f64,b:f64,c:f64,d:f64,sum:f64,}
pub fn weights(x:f64,y:f64,aa:f64,ab:f64,ac:f64,ad:f64,pre:Bool)->Weights {
    let a=(1f64-x)*(1f64-y)*aa;
    let b=x*(1f64-y)*ab;
    let c=(1f64-x)*y*ac;
    let d=x*y*ad;
    return Weights{a:a,b:b,c:c,d:d,sum:if pre {a+b+c+d} else {1f64}};
}
pub fn interpolate(w:Weights,a:f64,b:f64,c:f64,d:f64,isAlpha:Bool)->f64 {
    if isAlpha {return w.sum*255f64;}
    if w.sum==0f64 {return 0f64;}
    return 0f64+a*(w.a/w.sum)+b*(w.b/w.sum)+c*(w.c/w.sum)+d*(w.d/w.sum);
}
pub fn slice(i:f64,a:f64,b:f64,s:f64,e:f64,tile:Bool)->f64 {
    if i<s {return i;}
    if i>=b-e {return a-(b-i);}
    let span=a-s-e;
    return s+(if tile {n.remainder(i-s,span)} else {nearest(i-s,span,b-s-e)});
}
pub fn place(p:f64,a:f64,b:f64,s:f64,e:f64)->f64 {
    if p<=s {return p;}
    if p>=a-e {return p+b-a;}
    return s+(p-s)*(b-s-e)/(a-s-e);
}
pub fn tint(x:f64,t:f64)->f64 {return x*t/255f64;}
pub fn over(x:f64,y:f64,z:f64,old:f64,a:f64,front:f64)->f64 {
    return x*(1f64-a*front)+a*((1f64-old)*y+old*front*z);
}
pub fn opacity(old:f64,a:f64)->f64 {return old+a*(1f64-old);}
pub fn layerAlpha(a:f64,b:f64,c:f64)->f64 {return a*b*c;}
pub fn level(h:f64,z:f64,a:f64,old:f64,front:f64,total:f64)->f64 {
    let v=a*(1f64-old+old*front)/total;
    return h*(1f64-v)+z*v;
}
pub fn straight(x:f64,a:f64)->f64 {return byte(255f64*x/a);}
pub fn gate(r:f64,g:f64,b:f64,a:f64,mean:Bool,invert:Bool)->f64 {
    let t=if mean {(r+g+b)*(a/255f64)/765f64} else {a/255f64};
    return if invert {1f64-t} else {t};
}
pub fn mix(x:f64,y:f64,w:f64,a:f64)->f64 {return byte(x+(y-x)*(w*a));}
pub fn spriteAxis(p:f64,i:f64,center:f64,shift:f64,pivot:f64)->f64 {
    return n.round(p+(i-center)*shift-pivot);
}
pub fn fade(a:f64,b:f64,t:f64)->f64 {return a+(b-a)*t;}
pub fn clean(x:f64)->f64 {return if m.abs(x)<1e-12f64 {0f64} else {x};}
pub fn cosine(x:f64)->f64 {return clean(m.cos(x));}
pub fn sine(x:f64)->f64 {return clean(m.sin(x));}
pub fn extent(c:f64,w:f64,s:f64,h:f64)->f64 {
    return high(1f64,ceil(m.abs(c)*w+m.abs(s)*h-1e-10f64));
}
pub fn rotate(x:f64,y:f64,c:f64,s:f64,w:f64)->f64 {return c*x+s*y+w/2f64;}
