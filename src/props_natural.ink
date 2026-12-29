module Studio.PropsNatural;
import "props_starter.ink" as starter;
import "props_ground.ink" as ground;
import "rig.ink" as r;
import "js_math.ink" as m;
import "geometry_profile.ink" as profile;
import "portpixel_look.ink" as pixel;
import "sculpt.ink" as sculpt;
import "sampling.ink" as sampling;

// kpx-pixel uses its own xorshift stream inside facet and canopy.
// A zero maker seed selects the method's default before the first step.
fn seed(word:u32,fallback:u32)->u32 {return if word==0 {fallback} else {word};}
fn first(word:u32)->u32 {return word*2654435761+1;}
fn next(x:u32)->u32 {
    let a=x^wrapping_shl(x,13);
    let b=a^wrapping_shr(a,17);
    return b^wrapping_shl(b,5);
}
fn draw(x:u32)->f64 {return f64_from_u32(x)/4294967296f64;}
fn norm(q:r.Point)->r.Point {return ground.normalize(q.x,q.y,q.z);}
fn plane(n:r.Point,d:f64)->profile.Plane {return profile.Plane{n:n,d:d};}
fn wall(i:u32,count:u32,u:f64,v:f64)->r.Point {
    let a=f64_from_u32(i)/f64_from_u32(count)*r.pi()*2f64+(u-0.5f64)*0.7f64;
    let e=(v-0.35f64)*0.9f64;
    return r.point(m.cos(e)*m.cos(a),m.sin(e),m.cos(e)*m.sin(a));
}
fn extent(size:r.Point,n:r.Point)->f64 {
    return m.hypot_all([size.x*n.x,size.y*n.y,size.z*n.z]);
}
record Rock {planes:List<profile.Plane>,top:String,edge:f64,}
pub fn rock(a:starter.Facet,px:f64)->Rock {
    let x=next(first(seed(a.seed,3)));
    let z=next(x);
    let top=norm(r.point((draw(x)-0.5f64)*a.tilt,1f64,(draw(z)-0.5f64)*a.tilt));
    let count=if a.faces>2 {a.faces-2} else {0};
    var axes:Buffer<r.Point>=buffer([top,r.point(0f64,-1f64,0f64)]);
    var state:u32=z;
    for i in sampling.indexed(count) {
        let u=next(state);
        state=next(u);
        axes=axes.push(wall(i,count,draw(u),draw(state)));
    }
    // Offsets are drawn after the full set of normals. The foot is flat
    // and consumes no draw.
    var planes:Buffer<profile.Plane>=Buffer.empty();
    var index:u32=0;
    for n in axes.freeze() {
        if index==1 {planes=planes.push(plane(n,a.size.y*0.25f64+a.size.y*0.75f64));}
        else {
            state=next(state);
            planes=planes.push(plane(n,extent(a.size,n)*(0.8f64+0.2f64*draw(state))));
        }
        index=index+1;
    }
    return Rock{planes:planes.freeze(),top:a.top,edge:a.edge*px};
}

// kpx-pixel's two closest faces also define which edge faces the sun.
// Keep the top material handle and the lighting increment separate.
record Facing {normal:r.Point,highlight:f64,}
pub fn facing(rock:Rock,local:r.Point,sun:r.Point)->Facing {
    var best:profile.Plane=plane(r.zero(),-1e9f64);
    var second:profile.Plane=best;
    for face in rock.planes {
        let d=r.dot(face.n,local)-face.d;
        if d>best.d {second=best;best=plane(face.n,d);}
        else {if d>second.d {second=plane(face.n,d);}}
    }
    let light=norm(sun);
    let lit=r.dot(best.n,light);
    let edge=best.d-second.d<rock.edge && lit>r.dot(second.n,light) && lit>0.15f64;
    return Facing{normal:best.n,highlight:if edge {0.28f64} else {0f64}};
}

record Lobe {center:r.Point,radii:r.Point,cell:f64,amp:f64,seed:f64,}
fn secondary(base:Lobe,at:r.Point,size:r.Point,i:u32,count:u32,state:u32)->Lobe {
    let a=f64_from_u32(i)/f64_from_u32(count)*r.pi()*2f64+(draw(state)-0.5f64)*0.9f64;
    let e=(draw(next(state))-0.45f64)*0.7f64;
    let t=next(next(state));
    let q=0.42f64+0.12f64*draw(t);
    let s=0.42f64+0.14f64*draw(next(t));
    let h=0.85f64+0.2f64*draw(next(next(t)));
    let c=r.point(at.x+m.cos(a)*size.x*q,at.y+e*size.y,at.z+m.sin(a)*size.z*q);
    return Lobe{..base,center:c,radii:r.point(size.x*s,size.y*s*h,size.z*s)};
}
pub fn lobes(a:starter.Canopy,at:r.Point,px:f64)->List<Lobe> {
    let key=seed(a.seed,1);
    let base=Lobe{center:r.Point{..at,y:at.y+a.size.y*0.12f64},radii:r.scale(a.size,0.66f64),cell:a.cluster*px,
        amp:a.bump*px,seed:f64_from_u32(key)*31f64+5f64};
    var state:u32=next(first(key));
    var out:Buffer<Lobe>=buffer([base]);
    let count=if a.lobes==0 {4} else {a.lobes-1};
    for i in sampling.indexed(count) {
        out=out.push(secondary(base,at,a.size,i,count,state));
        state=next(next(next(next(next(state)))));
    }
    return out.freeze();
}
fn cell(a:Lobe,p:r.Point)->pixel.Cell {
    return pixel.worley(p.x,p.y,p.z,a.cell,a.seed,a.seed+1f64,a.seed+2f64);
}
pub fn distance(a:Lobe,p:r.Point)->f64 {
    let local=r.sub(p,a.center);
    let d=cell(a,r.add(local,a.center)).distance;
    return sculpt.ellipsoid_distance(a.radii,local)-a.amp*r.max(0f64,1f64-d*d*1.6f64);
}
pub fn leafNormal(a:Lobe,p:r.Point,perPixel:Bool)->r.Point {
    let q=r.sub(p,a.center);
    let v=a.radii;
    let outward=norm(r.point(q.x/(v.x*v.x),q.y/(v.y*v.y),q.z/(v.z*v.z)));
    if perPixel {return outward;}
    let detail=norm(r.sub(p,cell(a,p).position));
    return norm(r.add(r.scale(outward,0.55f64),r.scale(detail,0.45f64)));
}
