module StudioLensTransport;
import "portlens_bounce.ink" as sh;
import "portcolor_raised.ink" as transfer;
import "rig.ink" as r;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "geometry_math.ink" as g;

pub fn linear(v:r.Point)->r.Point {return r.point(transfer.decode(v.x),transfer.decode(v.y),transfer.decode(v.z));}
pub fn radiance(packed:f64)->r.Point {
    let color=r.point(n.bit_and(packed,255f64),n.bit_and(n.right(packed,8f64),255f64),n.bit_and(n.right(packed,16f64),255f64));
    return linear(g.divide(color,255f64));
}
record Splat {alpha:f64,flags:f64,background:Bool,moving:Bool,bone:Bool,optical:Bool,soft:Bool,casts:Bool,reflect:Bool,}
pub fn mask(splats:List<Splat>)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    for s in splats {
        let flags=n.uint32(n.round(s.flags));
        let diffuse=s.alpha>=1f64 && (flags & 35824)==0 && !s.optical && !s.soft && s.casts;
        let fixed=(flags&15)==0 && !s.moving && !s.bone;
        out=out.push(if !s.background && diffuse && fixed && !s.reflect {1} else {0});
    }
    return out.freeze();
}
pub fn facing(toward:r.Point,normal:r.Point)->f64 {return m.max(0f64,r.dot(toward,normal));}
pub fn offset(p:r.Point,normal:r.Point,epsilon:f64)->r.Point {return r.add(p,r.scale(normal,4f64*epsilon));}
fn tint(value:f64,color:f64,ambient:f64,power:f64,face:f64,visibility:f64)->f64 {
    return value*(ambient+color*power*face*visibility);
}
pub fn illuminate(v:r.Point,c:r.Point,ambient:f64,power:f64,face:f64,visibility:f64)->r.Point {
    return r.point(tint(v.x,c.x,ambient,power,face,visibility),tint(v.y,c.y,ambient,power,face,visibility),tint(v.z,c.z,ambient,power,face,visibility));
}
record Hit {rgb:r.Point,weight:f64,distance:f64,}
record Ray {hits:List<Hit>,basis:List<f64>,}
fn weight(count:f64)->f64 {return 4f64*3.141592653589793f64/count;}
fn rgb(v:r.Point)->List<f64> {return [v.x,v.y,v.z];}
pub fn bake(rays:List<Ray>,reach:f64,samples:f64)->List<f64> {
    var values:List<f64>=buffer_fill(27,0f64).freeze();
    for ray in rays {
        var incoming:r.Point=r.zero();
        for hit in ray.hits {
            let x=1f64-hit.distance/reach;
            incoming=r.add(incoming,r.scale(hit.rgb,hit.weight*(x*x)));
        }
        values=sh.project(values,ray.basis,rgb(incoming),weight(samples));
    }
    return values;
}
record Sky {basis:List<f64>,upper:Bool,color:r.Point,}
record Irradiance {bounce:List<f64>,sky:List<f64>,ground:List<f64>,}
pub fn irradiance(coefficients:List<f64>,open:List<f64>,sky:List<Sky>,strength:f64,scale:f64,gain:f64,split:Bool)->Irradiance {
    let bounce=coefficients.map(fn(value)=>value*strength*scale);
    let w=weight(f64_from_u32(length(open)));
    var up:List<f64>=buffer_fill(27,0f64).freeze();
    var down:List<f64>=up;
    var i:u32=0;
    for sample in sky {
        let amount=open.at_or(i,0f64);
        if gain!=0f64 && amount!=0f64 {
            let color=rgb(r.scale(sample.color,gain));
            if split && !sample.upper {down=sh.project(down,sample.basis,color,w*amount);}
            else {up=sh.project(up,sample.basis,color,w*amount);}
        }
        i=i+1;
    }
    return Irradiance{bounce:bounce,sky:up,ground:down};
}
record Bounds {lo:r.Point,hi:r.Point,}
pub fn bounds(at:r.Point,radius:f64)->Bounds {
    let span=r.point(radius,radius,radius);
    return Bounds{lo:r.sub(at,span),hi:r.add(at,span)};
}
record Site {at:r.Point,radius:f64,amount:f64,light:Irradiance,}
fn accumulate(previous:r.Point,coefficients:List<f64>,basis:List<f64>,weight:f64)->r.Point {
    var value:r.Point=previous;
    for i in 0..9 {
        let q=i*3;
        let v=r.point(coefficients.at_or(q,0f64),coefficients.at_or(q+1,0f64),coefficients.at_or(q+2,0f64));
        value=r.add(value,r.scale(v,basis.at_or(i,0f64)*weight));
    }
    return value;
}
pub fn magnitude(v:r.Point)->f64 {return m.hypot_all(rgb(v));}
pub fn divide(v:r.Point,k:f64)->r.Point {return g.divide(v,k);}
pub fn scale(v:r.Point,k:f64)->r.Point {return r.scale(v,k);}
pub fn add(a:r.Point,b:r.Point)->r.Point {return r.add(a,b);}
pub fn level(v:r.Point,mix:f64)->f64 {return mix*(0.2126f64*v.x+0.7152f64*v.y+0.0722f64*v.z);}
fn positive(v:r.Point,total:f64)->r.Point {
    return r.point(m.max(0f64,v.x/total),m.max(0f64,v.y/total),m.max(0f64,v.z/total));
}
record Sample {mix:f64,rgb:r.Point,bounce:r.Point,sky:r.Point,ground:r.Point,bounceLevel:f64,}
pub fn sample(p:r.Point,normal:r.Point,strength:f64,sites:List<Site>)->Sample {
    let basis=sh.basis(normal);
    var mix:f64=0f64;
    var total:f64=0f64;
    var bounce:r.Point=r.zero();
    var sky:r.Point=r.zero();
    var ground:r.Point=r.zero();
    for site in sites {
        let d=magnitude(r.sub(p,site.at))/site.radius;
        let factor=site.amount/(0.12f64+d*d);
        mix=m.max(mix,site.amount);
        total=total+factor;
        bounce=accumulate(bounce,site.light.bounce,basis,factor);
        sky=accumulate(sky,site.light.sky,basis,factor);
        ground=accumulate(ground,site.light.ground,basis,factor);
    }
    let value=positive(bounce,total);
    let amount=mix*strength;
    return Sample{mix:amount,rgb:positive(r.add(r.add(bounce,sky),ground),total),bounce:value,sky:positive(sky,total),
        ground:positive(ground,total),bounceLevel:level(value,amount)};
}
