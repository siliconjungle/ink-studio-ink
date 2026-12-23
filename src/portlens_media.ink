module StudioLensMedia;
import "rig.ink" as r;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "geometry_math.ink" as g;

pub fn dot(a:r.Point,b:r.Point)->f64 {return r.dot(a,b);}
pub fn difference(a:r.Point,b:r.Point)->r.Point {return r.sub(a,b);}
pub fn magnitude(p:r.Point)->f64 {return m.hypot_all([p.x,p.y,p.z]);}
pub fn divide(p:r.Point,d:f64)->r.Point {return g.divide(p,d);}
pub fn bounds(a:r.Point,b:r.Point)->Bool {return a.x<b.x && a.y<b.y && a.z<b.z;}
pub fn validLight(step:f64,anisotropy:f64)->Bool {return step>0f64 && g.abs(anisotropy)<1f64;}
pub fn density(value:f64)->Bool {return value>=0f64 && is_finite(value);}
pub fn height(bottom:f64,top:f64)->Bool {return bottom<top;}

fn smooth(x:f64)->f64 {
    let t=m.max(0f64,m.min(1f64,x));
    return t*t*(3f64-2f64*t);
}
pub fn wave(time:f64,start:f64,speed:f64,period:f64)->f64 {
    let age=time-start;
    if age<0f64 {return -1f64;}
    return speed*(if period==0f64 {age} else {n.remainder(age,period)});
}
pub fn amplitude(amp:f64,footprint:f64,scale:f64)->f64 {
    return amp*(1f64-smooth((footprint/scale-0.35f64)/0.5f64));
}
pub fn ring(u:f64,v:f64,front:f64,scale:f64,width:f64,damping:f64)->f64 {
    let radius=m.hypot_all([u,v]);
    let travel=radius-front;
    if radius<1e-8f64 || g.abs(travel)>=width {return 0f64;}
    let phase=m.sin(6.283185307179586f64*travel/scale);
    let fade=1f64-smooth((g.abs(travel)/width-0.2f64)/0.8f64);
    return phase*fade*smooth(front/(scale*0.25f64))*m.exp(-damping*radius)/radius;
}
pub fn gradient(a:r.Point,b:r.Point,x:f64,z:f64,amp:f64)->r.Point {
    return r.scale(r.add(r.scale(a,x),r.scale(b,z)),amp);
}
pub fn expired(time:f64,start:f64,speed:f64,reach:f64,width:f64)->Bool {
    return (time-start)*speed>reach+width;
}

pub fn advance(origin:r.Point,dir:r.Point,d:f64)->r.Point {return r.add(origin,r.scale(dir,d));}
pub fn march(distance:f64,step:f64,d:f64,safety:f64)->f64 {return distance+m.max(step,d*safety);}
pub fn accept(z:f64,last:f64,a:f64,b:f64,tol:f64,trial:Bool)->Bool {
    let dz=if z==last {0f64} else {g.abs(z-last)};
    let zlimit=if trial {0f64} else {tol};
    let alimit=if trial {1e-6f64} else {0.18f64};
    return !(dz>zlimit || g.abs(a-b)>alimit);
}
pub fn blend(value:f64,previous:f64,weight:f64)->f64 {return value+(previous-value)*weight;}
// A field callback is a host operation. Ink determines when to query
// another point and whether a negative distance ends the march.
record March {distance:f64,pos:r.Point,active:Bool,hit:Bool,}
pub fn query(origin:r.Point,direction:r.Point,distance:f64,stop:f64,limit:f64,index:f64,step:f64,safety:f64,d:f64)->March {
    let hit=index>0f64 && d<0f64;
    let t=if hit || index==0f64 {distance} else {march(distance,step,d,safety)};
    return March{distance:t,pos:advance(origin,direction,t),active:!hit && index<limit && t<stop,hit:hit};
}
record Pixel {r:f64,g:f64,b:f64,a:f64,}
record Sample {color:Pixel,previous:Pixel,z:f64,last:f64,age:f64,blocked:Bool,}
record Filtered {color:Pixel,age:f64,changed:Bool,}
record History {pixels:List<Filtered>,count:f64,maxAge:f64,}
pub fn reuse(same:Bool,t:f64,last:f64,gap:f64)->Bool {return same && t>last && t-last<=gap;}
pub fn filterRows(rows:List<Sample>,trial:Bool,frames:f64,tolerance:f64,weight:f64)->History {
    var output:Buffer<Filtered>=Buffer.empty();
    var count:f64=0f64;
    var maxAge:f64=0f64;
    for row in rows {
        let a=row.color;
        let b=row.previous;
        let changed=!row.blocked && accept(row.z,row.last,a.a,b.a,tolerance,trial);
        if changed {
            let age=if trial {m.min(frames,row.age+1f64)} else {1f64};
            let k=if trial {1f64-1f64/age} else {weight};
            if trial && (a.a<1f64 || b.a<1f64) {
                count=count+1f64;
                maxAge=m.max(maxAge,f64_from_u32(n.uint32(age)&255));
            }
            let c=Pixel{r:blend(a.r,b.r,k),g:blend(a.g,b.g,k),b:blend(a.b,b.b,k),a:if trial {a.a} else {blend(a.a,b.a,k)}};
            output=output.push(Filtered{color:c,age:age,changed:true});
        } else {
            output=output.push(Filtered{color:a,age:1f64,changed:false});
        }
    }
    return History{pixels:output.freeze(),count:count,maxAge:maxAge};
}
pub fn spot(cosine:f64,inner:f64,outer:f64)->f64 {
    if cosine<inner {
        let u=(cosine-outer)/(inner-outer);
        return u*u*(3f64-2f64*u);
    }
    return 1f64;
}
record LocalRay {active:Bool,direction:r.Point,distance:f64,}
pub fn localRay(at:r.Point,origin:r.Point,radius:f64,intensity:f64)->LocalRay {
    let delta=r.sub(at,origin);
    let d=magnitude(delta);
    return LocalRay{active:intensity!=0f64 && d<radius && d>1e-6f64,direction:divide(delta,d),distance:d};
}
pub fn addLight(out:r.Point,color:r.Point,amount:f64,t:r.Point)->r.Point {
    return r.point(add(out.x,color.x,amount,t.x),add(out.y,color.y,amount,t.y),add(out.z,color.z,amount,t.z));
}
pub fn localShadow(enabled:Bool,casts:Bool,weight:f64)->Bool {
    return enabled && casts && weight!=0f64;
}
pub fn scatter(aniso:f64,cosine:f64)->f64 {
    return (1f64-aniso*aniso)/m.pow(1f64+aniso*aniso-2f64*aniso*cosine,1.5f64);
}
pub fn power(intensity:f64,weight:f64,d:f64,radius:f64,phase:f64,medium:f64)->f64 {
    let falloff=1f64-d/radius;
    return intensity*weight*(falloff*falloff)*phase*medium;
}
pub fn add(value:f64,color:f64,amount:f64,transmission:f64)->f64 {
    return value+color*amount*transmission;
}
