module Studio.RenderWater;

// Optical part of slateWaterPigment. A negative receiver value carries
// a bed distance, a positive one is the unfiltered submerged subject.
// The subject depth replaces the full shallow-to-deep path only in
// the deep component. Both components share the same surface normal.
graphics {
    fn immersion(tag:f32)->f32 {return max(0.0,tag);}
    fn subjectTag(below:f32)->f32 {return 0.995-0.127*clamp(below,0.0,4.0);}
    fn transmission(capture:Vec4<f32>,caustic:Vec3<f32>,depth:f32,facing:f32,warp:f32,mottle:f32)->Vec3<f32> {
        let pool=smoothstep(0.01,0.35,depth);
        let deep=smoothstep(0.28,1.28,depth);
        let mask=immersion(capture.w);
        let subject=smoothstep(0.32,0.48,mask);
        let nearPath=depth*mix(1.0,0.40,mask)/max(0.56,facing);
        let below=mix(depth,max(0.042,(0.995-mask)*7.874),subject);
        let longPath=below*mix(1.0,0.67,subject)/max(0.71,facing);
        let lifted=min(Vec3<f32>(1.0),capture.xyz*Vec3<f32>(1.234,1.215,1.177));
        let bed=mix(capture.xyz,lifted,select(0.0,subject,deep>0.0));
        let direct=mix(exp(Vec3<f32>(-1.86,-0.974,-0.77)*nearPath),
            exp(Vec3<f32>(-0.649,-0.329,-0.244)*longPath),deep);
        let shallow=mix(Vec3<f32>(0.347,0.547,0.323),Vec3<f32>(0.083,0.382,0.418),pool);
        let scatter=mix(shallow,Vec3<f32>(0.026,0.169,0.276),deep*smoothstep(0.64,3.7,below));
        // Focused sunlight is added after the bed wash, before transmission.
        let floorLight=bed*(0.96+0.08*warp)+caustic*(1.0-0.76*mask)+Vec3<f32>(0.085,0.103,0.078)*mottle*pool*(1.0-mask);
        return floorLight*direct+scatter*(Vec3<f32>(1.0,1.0,1.0)-direct);
    }

    // The reflected sky, broken light and white threads have different
    // coverage over an object just below the interface.
    fn wash(bed:Vec3<f32>,mirror:Vec3<f32>,reflection:f32,glitter:Vec3<f32>,eddy:f32,mask:f32)->Vec3<f32> {
        let light=mix(bed,mirror,reflection*mix(1.0,0.18,mask));
        return light+glitter*(1.0-0.86*mask)+Vec3<f32>(0.042,0.053,0.045)*eddy*(1.0-mask);
    }
    fn narrowFoam(flecks:f32,lace:f32,clearance:f32,mask:f32)->f32 {
        return clamp((flecks*(1.0-0.90*mask)+lace*(1.0-mask))*clearance,0.0,0.94);
    }
    fn broadFoam(foam:f32,silver:f32,mask:f32)->f32 {
        return min(0.84,foam+silver)*(1.0-0.88*mask);
    }
}
