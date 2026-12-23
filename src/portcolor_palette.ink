module StudioPalette;
import "portcolor_raised.ink" as k;
import "js_math.ink" as m;
import "js_number.ink" as n;

pub fn share(value:f64,total:f64)->f64 {return k.fraction(value,total);}
pub fn delta(a:List<f64>,b:List<f64>)->f64 {return k.distance(a,b);}
pub fn quantize(r:f64,g:f64,b:f64,maximum:f64)->f64 {
    return n.round(r*255f64/maximum)*65536f64+n.round(g*255f64/maximum)*256f64+n.round(b*255f64/maximum);
}
pub fn include_sample(mode:String,opacity:f64,maximum:f64)->Bool {
    return mode=="all"||(if mode=="visible" {opacity>0f64} else {opacity==maximum});
}
pub fn component(color:u32,axis:u32)->u32 {
    return if axis==0 {wrapping_shr(color,16)} else {if axis==1 {wrapping_shr(color,8)&255} else {color&255}};
}
// RGB8 moments are exact integers even at the maximum raster size.
// Carry the seven sums between chunks so the ABI never copies a whole photo.
pub fn moments(colors:List<u32>,counts:List<f64>,axis:u32,state:List<f64>)->List<f64> {
    var mass:f64=state.at_or(0,0f64);
    var sum:f64=state.at_or(1,0f64);
    var squared:f64=state.at_or(2,0f64);
    var i:u32=0;
    for color in colors {
        let w=counts.at_or(i,0f64);
        let x=f64_from_u32(component(color,axis));
        mass=mass+w;
        sum=sum+x*w;
        squared=squared+x*x*w;
        i=i+1;
    }
    return [mass,sum,squared];
}
pub fn summary(w:f64,r:f64,g:f64,b:f64,rr:f64,gg:f64,bb:f64)->List<f64> {
    let x=0.30f64*(rr-r*r/w);let y=0.55f64*(gg-g*g/w);let z=0.15f64*(bb-b*b/w);
    let score=m.max(x,m.max(y,z));
    let axis=if x==score {0f64} else {if y==score {1f64} else {2f64}};
    let color=n.round(r/w)*65536f64+n.round(g/w)*256f64+n.round(b/w);
    return [w,color,axis,score];
}
pub fn median(bands:List<f64>,pixels:f64)->u32 {
    var mass:f64=0f64;var best:f64=pixels;var cut:u32=0;
    for i in 0..255 {
        let count=bands.at_or(i,0f64);
        mass=mass+count;
        let d=m.abs(pixels-2f64*mass);
        if count>0f64&&mass<pixels&&d<best {cut=i;best=d;}
    }
    return cut;
}
pub fn classify(rgb:List<f64>,l:f64,a:f64,b:f64,bins:f64,shadow:f64,highlight:f64,ns:f64,nc:f64,asat:f64,ac:f64)->List<f64> {
    let light=k.clamp(l);
    let chroma=m.hypot(a,b);
    let hsv=k.hsv(rgb);let sat=hsv.at_or(1,0f64);
    let family=if sat==0f64||sat<ns||chroma<nc {12f64} else {hsv.at_or(0,0f64)};
    let tone=if light<shadow {0f64} else {if light<highlight {1f64} else {2f64}};
    let accent=if family!=12f64&&sat>=asat&&chroma>=ac {1f64} else {0f64};
    return [m.min(bins-1f64,floor(light*bins)),m.min(bins-1f64,floor(sat*bins)),family,tone,accent];
}
pub fn saturation(rgb:List<f64>)->f64 {return k.hsv(rgb).at_or(1,0f64);}
pub fn rounded(x:f64,scale:f64)->f64 {return n.round(x*scale);}
pub fn reversal(delta:f64,sign:f64,tolerance:f64)->Bool {return sign!=0f64&&delta*sign< -tolerance;}
pub fn expected(sign:f64,span:f64,a:f64,b:f64,first:f64,last:f64)->f64 {
    return sign*m.abs(span)*(b-a)/(last-first);
}
pub fn bayer(x:u32,y:u32)->f64 {
    let ranks:List<u32>=[0,8,2,10,12,4,14,6,3,11,1,9,15,7,13,5];
    return (f64_from_u32(ranks.at_or((x&3)+4*(y&3),0))+0.5f64)/16f64;
}
pub fn rank_index(x:f64,y:f64,scale:f64,w:f64,h:f64)->f64 {
    return n.remainder(floor(x/scale),w)+n.remainder(floor(y/scale),h)*w;
}
pub fn texture(d:f64,p:f64,edges:f64)->List<f64> {
    let mix=d*sqrt(p*(1f64-p));let edge=d*sqrt(edges);
    return [mix,edge,m.max(mix,edge)];
}
pub fn edge_total(w:f64,h:f64)->f64 {return (w-1f64)*h+(h-1f64)*w;}
pub fn plot_component(value:f64,center:f64,size:f64)->f64 {return (value-center)*size;}
pub fn line_center(value:f64,d:f64,i:f64)->f64 {return value+d*(i+0.5f64)/12f64;}
pub fn line_radius(length:f64)->f64 {return length*0.45f64/12f64;}

pub fn digit(i:u32,x:u32,y:u32)->Bool {return k.digit(i,x,y);}
pub fn contrast(light:f64,low:f64,high:f64)->Bool {return light-low>high-light;}
pub fn size(count:f64,cell:f64,gap:f64,gutter:f64)->f64 {return gutter+count*(cell+gap)-gap;}
pub fn bounds(index:f64,cols:f64)->List<f64> {
    return [n.remainder(index,cols)*3f64,floor(index/cols)*2f64,2f64,1f64];
}

// Palette paths use degrees, while the core perceptual ramp uses radians.
fn degrees(x:f64)->f64 {return x*180f64/3.141592653589793f64;}
fn radians(x:f64)->f64 {return x*3.141592653589793f64/180f64;}
pub fn lch(light:f64,a:f64,b:f64)->List<f64> {
    return [light,m.hypot(a,b),degrees(m.atan2(b,a))];
}
pub fn lab(light:f64,chroma:f64,hue:f64)->List<f64> {
    let amount=m.max(0f64,chroma);
    return [k.clamp(light),amount*m.cos(radians(hue)),amount*m.sin(radians(hue))];
}
pub fn next_hue(a:f64,b:f64,mode:String,t:f64)->f64 {
    return a+degrees(k.angle(radians(a),radians(b),mode))*t;
}
pub fn interpolate(l:f64,a:f64,h:f64,r:f64,b:f64,u:f64,t:f64,mode:String)->List<f64> {
    let h1=if a<1e-6f64 {u} else {h};
    let h2=if b<1e-6f64 {h1} else {u};
    return [k.lerp(l,r,t),k.lerp(a,b,t),next_hue(h1,h2,mode,t)];
}
pub fn transfer(al:f64,ac:f64,ah:f64,bl:f64,bc:f64,bh:f64,pl:f64,pc:f64,ph:f64,strength:f64,hue:f64)->List<f64> {
    let light=if pl<=bl {al*(if bl>1e-9f64 {pl/bl} else {1f64})}
              else {al+((1f64-al)*(pl-bl))/m.max(1e-9f64,1f64-bl)};
    let chroma=if bc>1e-6f64 {(ac*pc)/bc} else {ac+pc-bc};
    return [k.lerp(al,k.clamp(light),strength),m.max(0f64,k.lerp(ac,chroma,strength)),ah+(ph-bh)*hue*strength];
}
pub fn phase(seconds:f64,duration:f64,playback:String)->f64 {
    if playback=="clamp" {return m.max(0f64,m.min(duration,seconds));}
    let period=if playback=="loop" {duration} else {duration*2f64};
    let t=n.remainder(n.remainder(seconds,period)+period,period);
    return if t>duration {period-t} else {t};
}
pub fn shade(t:f64,count:f64)->List<f64> {
    let x=t*(count-1f64);let a=floor(x);
    return [a,m.min(count-1f64,a+1f64),x-a];
}
