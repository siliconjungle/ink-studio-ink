module Studio.RenderPaint;
import "rig.ink" as r;

// Binary64 reference for offline lighting, previews and sampling. Point
// coordinates carry the same three channels as the graphics functions.
fn ramp(lo:f64,hi:f64,x:f64)->f64 {return r.smooth(f64_div(x-lo,hi-lo));}
fn magnitude(x:f64)->f64 {return choose(x<0f64,0f64-x,x);}
fn tint(a:r.Point,b:r.Point,t:f64)->r.Point {return r.add(a,r.scale(r.sub(b,a),t));}
// The finish chart encodes tangent-space slopes in RG, centred at 0.5.
// Its perturbed normal is shared by pigment, cast light and linework.
pub fn reliefNormalCpu(n:r.Point,u:r.Point,v:r.Point,x:f64,y:f64,strength:f64)->r.Point {
    let a=r.add(n,r.scale(u,(2f64*x-1f64)*strength));
    return r.unit(r.add(a,r.scale(v,(2f64*y-1f64)*strength)));
}
// A paint atlas can reserve part of alpha for luminous markings.
// Blend the recovered coverage after environmental shading.
pub fn luminousPaintCpu(shaded:r.Point,colour:r.Point,alpha:f64,base:f64,amount:f64)->r.Point {
    let mask=if base>=1f64 {0f64} else {r.sat(f64_div(alpha-base,1f64-base))};
    return tint(shaded,colour,mask*amount);
}
// Slate editor paint for a non-emissive sculpt. Day colour belongs to
// the diffuse wash. Both the reflected glint and edge are additive.
pub fn sculptLightCpu(paint:r.Point,n:r.Point,eye:r.Point,sun:r.Point,day:r.Point,visible:f64,spec:f64,edge:f64)->r.Point {
    let k=r.sat(0.23f64+0.79f64*r.dot(n,sun));
    let base=tint(r.point(0.746f64,0.751f64,0.834f64),r.point(1.144f64,1.096f64,1.02f64),k);
    let shade=tint(r.point(0.773f64,0.79f64,0.893f64),r.point(1f64,1f64,1f64),visible);
    let dye=r.point(paint.x*base.x*shade.x*day.x,paint.y*base.y*shade.y*day.y,paint.z*base.z*shade.z*day.z);
    let h=r.max(0f64,r.dot(n,r.unit(r.add(eye,sun))));
    let fourth=h*h*h*h;
    let spark=spec*fourth*fourth*fourth*fourth*visible;
    let rim=1f64-magnitude(r.dot(n,eye));
    let halo=r.scale(r.point(0.093f64,0.114f64,0.148f64),rim*rim*(0.46f64+0.54f64*visible)*edge);
    return r.add(r.add(dye,r.point(spark,spark,spark)),halo);
}
pub fn brushedLightCpu(n:r.Point,v:r.Point,l:r.Point,rough:f64)->r.Point {
    let sum=r.add(v,l);
    let facing=r.dot(n,v);
    let normal=if facing<0f64 {r.scale(n,-1f64)} else {n};
    let h=f64_div(r.dot(normal,sum),sqrt(r.max(0.0001f64,r.dot(sum,sum))));
    let rim=1f64-r.sat(magnitude(facing));
    let span=r.mix(0.072f64,0.44f64,rough*rough);
    let stroke=ramp(1f64-span,1f64-span*0.19f64,h);
    let soft=ramp(1f64-2.4f64*span,1f64,h);
    let lit=ramp(-0.21f64,0.62f64,r.dot(normal,l));
    return r.point(stroke*lit,soft*lit,rim*rim*(0.28f64+0.72f64*lit));
}
pub fn inkLacquerCpu(n:r.Point,eye:r.Point,ridge:f64,gust:f64)->r.Point {
    let rim=1f64-r.sat(magnitude(r.dot(n,eye)));
    let band=ramp(0.43f64,0.78f64,0.61f64*ridge+0.39f64*gust);
    let lip=1f64-ramp(0.025f64,0.149f64,magnitude(0.67f64*gust+0.33f64*ridge-0.67f64));
    return r.scale(r.point(0.089f64,0.113f64,0.14f64),(0.18f64+0.82f64*rim)*band*(0.28f64+0.72f64*lip));
}
pub fn boneLightCpu(pigment:r.Point,n:r.Point,v:r.Point,l:r.Point)->r.Point {
    let light=brushedLightCpu(n,v,l,0.89f64);
    let chalk=ramp(0.17f64,0.64f64,r.dot(pigment,r.point(0.25f64,0.59f64,0.16f64)));
    let soft=r.scale(r.point(0.081f64,0.068f64,0.046f64),light.y);
    let rim=r.scale(r.point(0.036f64,0.049f64,0.067f64),light.z);
    return r.scale(r.add(soft,rim),chalk);
}
pub fn cofferLightCpu(pigment:r.Point,relief:r.Point,n:r.Point,v:r.Point,l:r.Point)->r.Point {
    let brass=ramp(0.036f64,0.104f64,2f64*pigment.y-pigment.x-pigment.z)
        *ramp(0.09f64,0.197f64,pigment.y-pigment.z);
    let iron=1f64-ramp(0.065f64,0.145f64,pigment.x-pigment.z);
    let metal=r.max(iron,brass)*ramp(0.145f64,0.353f64,pigment.y);
    let light=brushedLightCpu(n,v,l,r.min(0.71f64,r.max(0.25f64,0.12f64+0.57f64*relief.z)));
    let colour=tint(r.point(0.728f64,0.866f64,1f64),r.point(1f64,0.784f64,0.397f64),brass);
    let shine=0.116f64*light.x+0.067f64*light.y+0.13f64*light.z;
    return r.scale(colour,metal*shine*(0.69f64+0.86f64*relief.y));
}
pub fn forgedLightCpu(pigment:r.Point,n:r.Point,v:r.Point,l:r.Point,enamel:Bool)->r.Point {
    let light=brushedLightCpu(n,v,l,choose(enamel,0.54f64,0.34f64));
    let worn=ramp(0.074f64,0.424f64,r.dot(pigment,r.point(0.31f64,0.57f64,0.12f64)));
    let warm=ramp(0.072f64,0.26f64,pigment.x-pigment.z);
    let colour=tint(r.point(0.58f64,0.813f64,0.945f64),r.point(1f64,0.789f64,0.418f64),warm);
    let shine=0.102f64*light.x+0.066f64*light.y+0.156f64*light.z;
    return r.scale(colour,(0.37f64+0.63f64*worn)*shine);
}

// KIT.rendering.paint.finishGLSL. Normals, directions to the eye and
// directions to the key share a frame. All are unit vectors. The finish
// is additive RGB in the paint's original channel space, before fog.
graphics {
    fn reliefNormal(n:Vec3<f32>,u:Vec3<f32>,v:Vec3<f32>,rg:Vec2<f32>,strength:f32)->Vec3<f32> {
        let tilt=(rg*2.0-Vec2<f32>(1.0))*strength;
        return normalize(n+u*tilt.x+v*tilt.y);
    }
    fn luminousPaint(shaded:Vec3<f32>,colour:Vec3<f32>,alpha:f32,base:f32,amount:f32)->Vec3<f32> {
        if base>=1.0 {return shaded;}
        let mask=clamp((alpha-base)/(1.0-base),0.0,1.0);
        return mix(shaded,colour,mask*amount);
    }
    // Channels are the stroke core, its soft shoulder and the rim.
    fn sculptLight(paint:Vec4<f32>,n:Vec3<f32>,eye:Vec3<f32>,sun:Vec3<f32>,day:Vec3<f32>,visible:f32,edge:f32)->Vec3<f32> {
        let light=clamp(0.23+0.79*dot(n,sun),0.0,1.0);
        let base=mix(Vec3<f32>(0.746,0.751,0.834),Vec3<f32>(1.144,1.096,1.02),light);
        let direct=mix(base*Vec3<f32>(0.773,0.79,0.893),base,visible)*day;
        let sum=eye+sun;
        let h=dot(n,sum)*inverseSqrt(max(0.0000000000000001,dot(sum,sum)));
        let spark=paint.w*pow(max(0.0,h),16.0)*visible;
        let rim=1.0-abs(dot(n,eye));
        return paint.xyz*direct+Vec3<f32>(spark)+Vec3<f32>(0.093,0.114,0.148)*rim*rim*(0.46+0.54*visible)*edge;
    }
    fn brushedLight(n:Vec3<f32>,v:Vec3<f32>,l:Vec3<f32>,rough:f32)->Vec3<f32> {
        let sum=v+l;
        let facing=dot(n,v);
        var normal=n;
        if facing<0.0 {normal=-n;}
        let h=dot(normal,sum)*inverseSqrt(max(0.0001,dot(sum,sum)));
        let rim=1.0-clamp(abs(facing),0.0,1.0);
        let span=mix(0.072,0.44,rough*rough);
        let stroke=smoothstep(1.0-span,1.0-span*0.19,h);
        let soft=smoothstep(1.0-2.4*span,1.0,h);
        let lit=smoothstep(-0.21,0.62,dot(normal,l));
        return Vec3<f32>(stroke*lit,soft*lit,rim*rim*(0.28+0.72*lit));
    }
    fn inkLacquer(n:Vec3<f32>,eye:Vec3<f32>,ridge:f32,gust:f32)->Vec3<f32> {
        let rim=1.0-clamp(abs(dot(n,eye)),0.0,1.0);
        let band=smoothstep(0.43,0.78,0.61*ridge+0.39*gust);
        let lip=1.0-smoothstep(0.025,0.149,abs(0.67*gust+0.33*ridge-0.67));
        return Vec3<f32>(0.089,0.113,0.14)*(0.18+0.82*rim)*band*(0.28+0.72*lip);
    }
    fn boneLight(basePaint:Vec3<f32>,n:Vec3<f32>,v:Vec3<f32>,l:Vec3<f32>)->Vec3<f32> {
        let light=brushedLight(n,v,l,0.89);
        let chalk=smoothstep(0.17,0.64,dot(basePaint,Vec3<f32>(0.25,0.59,0.16)));
        return (Vec3<f32>(0.081,0.068,0.046)*light.y+Vec3<f32>(0.036,0.049,0.067)*light.z)*chalk;
    }
    fn cofferLight(basePaint:Vec3<f32>,relief:Vec3<f32>,n:Vec3<f32>,v:Vec3<f32>,l:Vec3<f32>)->Vec3<f32> {
        let brass=smoothstep(0.036,0.104,2.0*basePaint.y-basePaint.x-basePaint.z)
            *smoothstep(0.09,0.197,basePaint.y-basePaint.z);
        let iron=1.0-smoothstep(0.065,0.145,basePaint.x-basePaint.z);
        let metal=max(iron,brass)*smoothstep(0.145,0.353,basePaint.y);
        let light=brushedLight(n,v,l,clamp(0.12+0.57*relief.z,0.25,0.71));
        let tint=mix(Vec3<f32>(0.728,0.866,1.0),Vec3<f32>(1.0,0.784,0.397),brass);
        let shine=0.116*light.x+0.067*light.y+0.13*light.z;
        return tint*(metal*shine*(0.69+0.86*relief.y));
    }
    fn forgedLight(basePaint:Vec3<f32>,n:Vec3<f32>,v:Vec3<f32>,l:Vec3<f32>,enamel:Bool)->Vec3<f32> {
        var rough=0.34;
        if enamel {rough=0.54;}
        let light=brushedLight(n,v,l,rough);
        let worn=smoothstep(0.074,0.424,dot(basePaint,Vec3<f32>(0.31,0.57,0.12)));
        let warm=smoothstep(0.072,0.26,basePaint.x-basePaint.z);
        let colour=mix(Vec3<f32>(0.58,0.813,0.945),Vec3<f32>(1.0,0.789,0.418),warm);
        return colour*(0.37+0.63*worn)*(0.102*light.x+0.066*light.y+0.156*light.z);
    }
}
