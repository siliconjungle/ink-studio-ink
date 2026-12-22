module StudioPhysicsWorld;

import "rig.ink" as r;
import "geometry_math.ink" as g;
import "js_math.ink" as m;
import "noise.ink" as noise;

// Random-access draws keep the procedural stream independent of chunk order.
pub fn draw(seed:u32,index:u32)->f64 {return noise.fraction(noise.random_word(seed,index));}

pub fn habitat(value:f64,lo:f64,hi:f64,fade:f64)->f64 {
    let gap=r.max(0f64,r.max(lo-value,value-hi));
    if gap==0f64 {return 1f64;}
    if fade==0f64 {return 0f64;}
    return r.max(0f64,1f64-gap/fade);
}
pub fn placement(a:r.Point,b:r.Point,t:r.Point)->r.Point {
    return r.point(a.x+t.x*(b.x-a.x),a.y+t.y*(b.y-a.y),a.z+t.z*(b.z-a.z));
}
pub fn jitter(p:r.Point,radius:f64,random:r.Point)->r.Point {
    return r.point(p.x+(2f64*random.x-1f64)*radius,p.y+(2f64*random.y-1f64)*radius,p.z+(2f64*random.z-1f64)*radius);
}
pub fn paint(amount:f64,brush:f64,strength:f64)->f64 {
    return amount*(1f64-strength)+brush*strength;
}
pub fn weighted(values:List<f64>,weights:List<f64>)->f64 {
    let terms=weights.map_indexed(fn(i)=>fn(w)=>w*values.at_or(i,0f64));
    return foldl(terms,0f64,fn(v)=>fn(total)=>total+v);
}
record Population { exclusion:f64, density:f64, }
pub fn population(global:f64,local:f64,reserved:Bool,biome:f64,density:f64,suitable:f64)->Population {
    let exclusion=1f64-(1f64-global)*(1f64-local);
    let value=biome*density*suitable*(1f64-exclusion);
    return Population{exclusion:exclusion,density:if reserved {0f64} else {value}};
}
pub fn score(random:f64,density:f64)->f64 {
    return -m.log(r.max(1e-12f64,1f64-random))/density;
}

// XZ cells own their lower face. Vertical bounds include both ends.
record Range { a:f64,b:f64, }
fn clip(old:Range,p:f64,d:f64,lo:f64,hi:f64,closed:Bool)->Range {
    if d==0f64 {
        if p<lo || p>hi || (p==hi && !closed) {return Range{a:1f64,b:0f64};}
        return old;
    }
    let a=(lo-p)/d;
    let b=(hi-p)/d;
    return Range{a:r.max(old.a,r.min(a,b)),b:r.min(old.b,r.max(a,b))};
}
record Segment { valid:Bool,a:r.Point,b:r.Point, }
pub fn segment(a:r.Point,b:r.Point,lo:r.Point,hi:r.Point)->Segment {
    let d=r.sub(b,a);
    let x=clip(Range{a:0f64,b:1f64},a.x,d.x,lo.x,hi.x,false);
    let y=clip(x,a.y,d.y,lo.y,hi.y,true);
    let z=clip(y,a.z,d.z,lo.z,hi.z,false);
    return Segment{valid:z.b>z.a,a:g.mad(a,d,z.a),b:g.mad(a,d,z.b)};
}
record Axis { i:f64,t:f64, }
fn axis(x:f64,origin:f64,cells:f64,cell:f64)->Axis {
    let q=if x==origin*cell {0f64} else {
        if x==(origin+cells)*cell {cells} else {g.clamp(x/cell-origin,0f64,cells)}
    };
    let i=r.min(cells-1f64,floor(q));
    return Axis{i:i,t:q-i};
}
record GridSample { base:r.Point,fraction:r.Point, }
pub fn grid_sample(p:r.Point,origin:r.Point,cells:r.Point,cell:f64)->GridSample {
    let x=axis(p.x,origin.x,cells.x,cell);
    let y=axis(p.y,origin.y,cells.y,cell);
    let z=axis(p.z,origin.z,cells.z,cell);
    return GridSample{base:r.point(x.i,y.i,z.i),fraction:r.point(x.t,y.t,z.t)};
}
pub fn interpolate(f:r.Point,values:List<f64>)->f64 {
    let a=1f64-f.x;
    let b=1f64-f.y;
    let c=1f64-f.z;
    return weighted(values,[a*b*c,f.x*b*c,a*f.y*c,f.x*f.y*c,a*b*f.z,f.x*b*f.z,a*f.y*f.z,f.x*f.y*f.z]);
}

record Lamp { point:r.Point, color:r.Point, radius:f64, strength:f64, wrap:f64, }
fn gain(light:Lamp,p:r.Point,n:r.Point)->f64 {
    let d=r.sub(light.point,p);
    let distance=g.len(d);
    if distance>=light.radius {return 0f64;}
    let facing=if distance==0f64 {1f64} else {r.max(0f64,r.dot(n,d)/distance)};
    let radial=1f64-distance/light.radius;
    return light.strength*(radial*radial)*(light.wrap+(1f64-light.wrap)*facing);
}
fn light_at(light:Lamp,p:r.Point,n:r.Point,rgb:r.Point)->r.Point {
    let power=gain(light,p,n);
    return r.point(light.color.x*(95f64+rgb.x*0.6f64)*power,
        light.color.y*(95f64+rgb.y*0.6f64)*power,light.color.z*(95f64+rgb.z*0.6f64)*power);
}
pub fn surface_lighting(rgb:r.Point,p:r.Point,n:r.Point,ambient:f64,lamps:List<Lamp>)->r.Point {
    let lit=foldl(lamps,r.scale(rgb,ambient),fn(light)=>fn(value)=>r.add(value,light_at(light,p,n,rgb)));
    return r.point(r.min(255f64,lit.x),r.min(255f64,lit.y),r.min(255f64,lit.z));
}

pub fn terrain(y:f64,height:f64,slope:f64)->f64 {return (y-height)*slope;}
pub fn support_kind(height:f64,root:f64,epsilon:f64)->Bool {return g.abs(height-root)<epsilon;}
pub fn surface_normal(px:f64,nx:f64,py:f64,ny:f64,pz:f64,nz:f64)->r.Point {
    return r.point(px-nx,py-ny,pz-nz);
}
pub fn scatter(p:r.Point,normal:r.Point,a:f64,b:f64,amount:f64)->r.Point {
    let axis=if g.abs(normal.y)>0.9f64 {r.point(1f64,0f64,0f64)} else {r.point(0f64,1f64,0f64)};
    let tangent=g.unit(r.cross(normal,axis));
    let bitangent=r.cross(normal,tangent);
    return g.mad(g.mad(p,tangent,(a*2f64-1f64)*amount),bitangent,(b*2f64-1f64)*amount);
}
pub fn gradient(up:f64,down:f64,epsilon:f64)->f64 {return (up-down)/(2f64*epsilon);}
pub fn project(p:r.Point,normal:r.Point,distance:f64,slope:f64,amount:f64)->Segment {
    let delta=distance/slope;
    return Segment{valid:g.abs(delta)<=amount,a:g.mad(p,normal,-delta),b:p};
}
pub fn swatch(n:r.Point,sun:r.Point,size:u32)->u32 {
    return g.unsigned(floor(r.max(0f64,r.dot(n,sun))*f64_from_u32(size-1)+0.5f64));
}
