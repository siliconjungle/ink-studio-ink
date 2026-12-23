module StudioProjectedLayers;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_number.ink" as n;
import "splats_motifs.ink" as motifs;

record UV {u:f64,v:f64,}
record Style {scroll:UV,scale:f64,warp:f64,lo:f64,hi:f64,width:f64,mask:Bool,reveal:Bool,mode:u32,}
record Location {x:f64,y:f64,mask:f64,reveal:f64,footprint:f64,}
fn amount(s:Style,v:f64)->f64 {
    let t=m.clamp((v-s.lo)/(s.hi-s.lo),0f64,1f64);
    return t*t*(3f64-2f64*t);
}
pub fn location(s:Style,u:f64,v:f64,time:f64,a:f64,b:f64,mask:f64,reveal:f64,footprint:f64)->Location {
    return Location{x:(u+time*s.scroll.u+a*s.warp)/s.scale,y:(v+time*s.scroll.v+b*s.warp)/s.scale,
      mask:if s.mask {amount(s,mask)} else {1f64},reveal:if s.reveal {amount(s,reveal)} else {1f64},footprint:footprint/s.scale};
}
pub fn detail(s:Style)->f64 {
    if s.mode==0||s.mode>6 {return 0f64;}
    return s.scale*(if s.mode==6 {0.5f64} else {s.width});
}
fn distance(mode:u32,x:f64,y:f64,value:f64)->f64 {
    if mode==1 {return motifs.stripes(x,y);}
    if mode==2 {return motifs.hatch(x,y);}
    if mode==3 {return motifs.chevrons(x,y);}
    if mode==4 {return motifs.rings(x,y);}
    if mode==5 {return motifs.dots(x,y);}
    if mode==6 {return motifs.checker(x,y);}
    return motifs.stripes(0f64,value);
}
pub fn pattern(s:Style,p:Location,contour:f64)->f64 {
    if s.mode==0 {return 1f64;}
    let d=distance(s.mode,p.x,p.y,contour/s.scale);
    let lo=s.width*0.5f64;
    let hi=lo+r.max(0.002f64,p.footprint*0.5f64);
    let x=m.clamp((d-lo)/(hi-lo),0f64,1f64);
    return 1f64-x*x*(3f64-2f64*x);
}
record Paint {opacity:f64,glint:f64,}
pub fn finish(value:f64,mask:f64,ink:Bool,glint:f64)->Paint {
    let opacity=m.clamp(value,0f64,1f64)*mask;
    return Paint{opacity:opacity,glint:if ink {r.max(glint,opacity)} else {glint}};
}
fn index(x:f64)->u32 {return u32_from_f64(x).fold(fn(i)=>i,fn(unit)=>0);}
pub fn ramp(colors:List<r.Point>,value:f64)->r.Point {
    let end=f64_from_u32(length(colors)-1);
    let t=m.clamp(value,0f64,1f64)*end;
    let lo=r.min(end-1f64,floor(t));
    let i=index(lo);
    return m.lerp(colors.at_or(i,r.zero()),colors.at_or(i+1,r.zero()),t-lo);
}
pub fn band(stops:List<f64>,width:f64,value:f64)->u32 {
    let start=stops.at_or(0,0f64);
    if !is_finite(value)||value<start {return 0;}
    if value<start+width {return length(stops)+1;}
    var id:u32=0;
    for x in stops {if value>=x {id=id+1;}}
    return id;
}
pub fn cycle(ids:List<u32>,time:f64,period:f64,phase:f64,direction:f64)->List<u32> {
    let count=f64_from_u32(length(ids));
    let pos=m.frac(n.remainder(time,period)/period+m.frac(phase))*count;
    let shift=count+direction*floor(pos+8.881784197001252e-16f64*count);
    return ids.map_indexed(fn(i)=>fn(k)=>ids.at_or(rem_or(i+index(shift),length(ids),0),0));
}
pub fn aspect(u:f64,v:f64)->UV {
    let d=r.min(u,v);
    return UV{u:u/d,v:v/d};
}
pub fn axis(low:f64,high:f64,v:f64)->f64 {return low+(high-low)*v;}
record Bounds {visible:Bool,u:f64,v:f64,}
pub fn normalize(u:f64,v:f64,sx:f64,sy:f64,wrap:Bool)->Bounds {
    let x=u/sx;
    let y=v/sy;
    let visible=is_finite(x)&&is_finite(y)&&(wrap||(x>=0f64&&x<=1f64&&y>=0f64&&y<=1f64));
    return Bounds{visible:visible,u:if wrap {m.frac(x)} else {x},v:if wrap {m.frac(y)} else {y}};
}
pub fn polar(u:f64,v:f64,fit:UV)->UV {return UV{u:0.5f64+(u-0.5f64)*fit.u,v:0.5f64+(v-0.5f64)*fit.v};}
pub fn pixel(red:f64,green:f64,blue:f64,alpha:f64)->List<f64> {return [red/255f64,green/255f64,blue/255f64,alpha/255f64];}
pub fn luminance(rgb:r.Point)->f64 {return m.dot(rgb,r.point(0.3f64,0.55f64,0.15f64));}
