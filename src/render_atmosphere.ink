module Studio.RenderAtmosphere;
import "rig.ink" as r;
import "js_math.ink" as math;

// Atmospheric colours are in the same paint space as the resolved image.
// Keep opacity separate from scene coverage. The latter is already present
// in the foreground and only scales light scattered *into* that image.
fn blendAir(a:r.Point,b:r.Point,t:f64)->r.Point {
    return r.add(r.scale(a,1f64-t),r.scale(b,t));
}
pub fn ambientSkyCpu(night:r.Point,noon:r.Point,rim:r.Point,day:f64,warmth:f64)->r.Point {
    return blendAir(blendAir(night,noon,day),rim,warmth);
}
pub fn horizonBandCpu(level:f64,softnessSquared:f64,falloff:f64)->f64 {
    return math.exp(0f64-sqrt(softnessSquared+level*level)*falloff);
}
pub fn aerialAmountCpu(distance:f64,start:f64,endAt:f64,density:f64,weatherGain:f64)->f64 {
    return r.smooth(f64_div(distance-start,endAt-start))*density*weatherGain;
}
pub fn scatterPaintCpu(src:r.Point,coverage:f64,sky:r.Point,amount:f64)->r.Point {
    return blendAir(src,r.scale(sky,coverage),amount);
}

// A front has a cold, diffuse contribution from snowfall. Apply its
// illumination before blending with the exposed day or twilight panel.
fn modulateAir(a:r.Point,b:r.Point)->r.Point {
    return r.point(a.x*b.x,a.y*b.y,a.z*b.z);
}
pub fn paintedFrontCpu(clear:r.Point,front:r.Point,light:r.Point,scatter:r.Point,retention:f64,snow:f64,opacity:f64)->r.Point {
    let cold=r.add(r.scale(front,retention),scatter);
    return blendAir(clear,modulateAir(blendAir(front,cold,snow),light),opacity);
}
// On a thin coat the upper face catches direct light. Under a lip,
// skylight and the material value below the deposit remain visible.
pub fn powderLightCpu(powder:r.Point,shade:r.Point,lit:r.Point,rise:f64,bounce:r.Point,value:f64)->r.Point {
    return r.add(modulateAir(powder,blendAir(shade,lit,rise)),r.scale(bounce,value));
}

// Intersect a unit ray with a spherical painting from a displaced
// observer. The offset is in radii. Keep the positive root when the
// observer looks back across the centre of the sphere.
pub fn shellRayCpu(ray:r.Point,offset:r.Point,minRoot:f64)->r.Point {
    let b=r.dot(ray,offset);
    let root=r.max(minRoot,1f64-r.dot(offset,offset)+b*b);
    return r.add(offset,r.scale(ray,sqrt(root)-b));
}
pub fn domeOffsetCpu(eye:r.Point,inverseRadius:f64,limitRadius:f64)->r.Point {
    let raw=r.scale(eye,inverseRadius);
    let size=r.magnitude(raw);
    if size<=limitRadius {return raw;}
    return r.scale(raw,f64_div(limitRadius,size));
}
// Keep the precipitation lattice world-locked as an observer crosses
// volume boundaries. The positive half-span wraps to the negative side.
pub fn periodicOffsetCpu(distance:f64,span:f64)->f64 {
    return distance-span*floor(f64_div(distance,span)+0.5f64);
}

// Azimuth is measured from -Z towards +X, elevation above XZ. Directions
// are independent of the observer's translation. Use atan2 for elevation
// so corners interpolated across a sky triangle need no normalization.
record SkyAngles {azimuth:f64,elevation:f64,}
pub fn celestialRayCpu(azimuth:f64,elevation:f64)->r.Point {
    let span=math.cos(elevation);
    return r.point(math.sin(azimuth)*span,math.sin(elevation),0f64-math.cos(azimuth)*span);
}
pub fn celestialAnglesCpu(ray:r.Point)->SkyAngles {
    let span=sqrt(ray.x*ray.x+ray.z*ray.z);
    if span==0f64 {
        return SkyAngles{azimuth:0f64,elevation:choose(ray.y==0f64,0f64,math.atan2(ray.y,0f64))};
    }
    return SkyAngles{azimuth:math.atan2(ray.x,0f64-ray.z),elevation:math.atan2(ray.y,span)};
}

// Local, short-lived illumination applied in paint space before exposure.
// A zero inverse radius is the disabled light record.
pub fn flashFalloffCpu(distance:f64,inverseRadius:f64)->f64 {
    if inverseRadius<=0f64 {return 0f64;}
    let gain=r.max(0f64,1f64-distance*inverseRadius);
    return gain*gain;
}

// Soft particles use signed eye-space separation. The optional second
// ramp is for a diffuse fringe that clears earlier than the solid core.
pub fn particleContactCpu(gap:f64,begin:f64,full:f64)->f64 {
    return r.smooth(f64_div(gap-begin,full-begin));
}
graphics {
    fn particleContact(gap:f32,ramp:Vec2<f32>)->f32 {
        return smoothstep(ramp.x,ramp.y,gap);
    }
    fn flashFalloff(distance:f32,inverseRadius:f32)->f32 {
        let gain=max(0.0,1.0-distance*inverseRadius);
        return select(0.0,gain*gain,inverseRadius>0.0);
    }
    fn paintedFront(clear:Vec3<f32>,front:Vec3<f32>,light:Vec3<f32>,scatter:Vec3<f32>,retention:f32,snow:f32,opacity:f32)->Vec3<f32> {
        let cold=front*retention+scatter;
        return mix(clear,mix(front,cold,snow)*light,opacity);
    }
    fn powderLight(powder:Vec3<f32>,shade:Vec3<f32>,lit:Vec3<f32>,rise:f32,bounce:Vec3<f32>,value:f32)->Vec3<f32> {
        return powder*mix(shade,lit,rise)+bounce*value;
    }
    // Keep the component additions before the sum. Reassociating a pair
    // of large terms changes the fractional seed of the rain and snow.
    fn weatherGrain(p:Vec3<f32>)->f32 {
        let q=fract(p*0.1031);
        let shifted=q+Vec3<f32>(dot(q,q.yzx+Vec3<f32>(33.33)));
        return fract((shifted.x+shifted.y)*shifted.z);
    }
    // Expanding rings on a wet surface. Cells stay world locked, with
    // independent phases and one smooth pulse per impact.
    fn rainRing(cell:Vec2<f32>,cycles:f32,radius:f32,edge:Vec2<f32>)->f32 {
        let phase=fract(weatherGrain(Vec3<f32>(floor(cell),3.0))+cycles);
        let arc=abs(length(fract(cell)-Vec2<f32>(0.5))-phase*radius);
        return (1.0-smoothstep(edge.x,edge.y,arc))*phase*(1.0-phase);
    }

    fn shellRay(ray:Vec3<f32>,offset:Vec3<f32>,minRoot:f32)->Vec3<f32> {
        let b=dot(ray,offset);
        return offset+ray*(sqrt(max(minRoot,1.0-dot(offset,offset)+b*b))-b);
    }
    fn domeOffset(eye:Vec3<f32>,inverseRadius:f32,limitRadius:f32)->Vec3<f32> {
        let raw=eye*inverseRadius;
        return raw*min(1.0,limitRadius/max(0.000001,length(raw)));
    }
    fn periodicOffset(distance:Vec3<f32>,span:Vec3<f32>)->Vec3<f32> {
        return distance-span*floor(distance/span+Vec3<f32>(0.5));
    }

    fn celestialRay(azimuth:f32,elevation:f32)->Vec3<f32> {
        let span=cos(elevation);
        return Vec3<f32>(sin(azimuth)*span,sin(elevation),-cos(azimuth)*span);
    }
    fn celestialAngles(ray:Vec3<f32>)->Vec2<f32> {
        let span=length(ray.xz);
        if span==0.0 {
            if ray.y==0.0 {return Vec2<f32>(0.0);}
            return Vec2<f32>(0.0,sign(ray.y)*1.570796327);
        }
        return Vec2<f32>(atan2(ray.x,-ray.z),atan2(ray.y,span));
    }
    fn ambientSky(night:Vec3<f32>,noon:Vec3<f32>,rim:Vec3<f32>,day:f32,warmth:f32)->Vec3<f32> {
        return mix(mix(night,noon,day),rim,warmth);
    }
    // Squared softness keeps the apparent density smooth on either side of
    // a curved horizon. The two parameters belong to the sky's art profile.
    fn horizonBand(level:f32,softnessSquared:f32,falloff:f32)->f32 {
        return exp(-sqrt(softnessSquared+level*level)*falloff);
    }
    fn aerialAmount(depth:f32,start:f32,endAt:f32,density:f32,weatherGain:f32)->f32 {
        return smoothstep(start,endAt,depth)*density*weatherGain;
    }
    fn scatterPaint(src:Vec3<f32>,coverage:f32,sky:Vec3<f32>,amount:f32)->Vec3<f32> {
        return mix(src,sky*coverage,amount);
    }
    // Common exposure gates for painted geometry, mist and the sky.
    fn solarExposure(altitude:f32,dayRange:Vec2<f32>,rimRange:Vec2<f32>)->Vec2<f32> {
        return Vec2<f32>(smoothstep(dayRange.x,dayRange.y,altitude),
            1.0-smoothstep(rimRange.x,rimRange.y,abs(altitude)));
    }
    // Value, peak and chroma are measured on pigment before coverage.
    // A translucent emissive stroke must retain its response at the edge.
    fn pigmentRange(src:Vec3<f32>,coverage:f32,minimum:f32,weights:Vec3<f32>)->Vec3<f32> {
        let pigment=src/max(minimum,coverage);
        let peak=max(pigment.x,max(pigment.y,pigment.z));
        return Vec3<f32>(dot(pigment,weights),peak,peak-min(pigment.x,min(pigment.y,pigment.z)));
    }
}
