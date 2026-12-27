module Studio.RenderWater;

// Optical part of slateWaterPigment. A negative receiver value carries
// a bed distance, a positive one is the unfiltered submerged subject.
// The subject depth replaces the full shallow-to-deep path only in
// the deep component. Both components share the same surface normal.
graphics {
    fn immersion(tag:f32)->f32 {return max(0.0,tag);}
    fn subjectTag(below:f32)->f32 {return 0.995-0.127*clamp(below,0.0,4.0);}
    // slateWaterPigment shares this receiver between dyed and clear
    // water. Only the suspended subject gets the shallow-path lift.
    fn receiverLight(rgb:Vec3<f32>,mask:f32,caustic:Vec3<f32>,warp:f32,mottle:f32,
            pool:f32,deep:f32,subject:f32)->Vec3<f32> {
        let lifted=min(Vec3<f32>(1.0),rgb*Vec3<f32>(1.234,1.215,1.177));
        let bed=mix(rgb,lifted,select(0.0,subject,deep>0.0));
        return bed*(0.96+0.08*warp)+caustic*(1.0-0.76*mask)+Vec3<f32>(0.085,0.103,0.078)*mottle*pool*(1.0-mask);
    }
    // World-space fade to a painted sea. The shelf keeps its coverage
    // even where the deep water next to it merges with the sky.
    fn openSeaCoverage(offing:f32,depth:f32,extent:f32)->f32 {
        let deep=smoothstep(0.63,2.1,depth);
        let fade=1.0-smoothstep(0.28,min(21.0,0.45*extent),offing);
        return 1.0-deep*fade;
    }
    fn transmission(capture:Vec4<f32>,caustic:Vec3<f32>,depth:f32,facing:f32,warp:f32,mottle:f32)->Vec3<f32> {
        let pool=smoothstep(0.01,0.35,depth);
        let deep=smoothstep(0.28,1.28,depth);
        let mask=immersion(capture.w);
        let subject=smoothstep(0.32,0.48,mask);
        let nearPath=depth*mix(1.0,0.40,mask)/max(0.56,facing);
        let below=mix(depth,max(0.042,(0.995-mask)*7.874),subject);
        let longPath=below*mix(1.0,0.67,subject)/max(0.71,facing);
        let direct=mix(exp(Vec3<f32>(-1.86,-0.974,-0.77)*nearPath),
            exp(Vec3<f32>(-0.649,-0.329,-0.244)*longPath),deep);
        let shallow=mix(Vec3<f32>(0.347,0.547,0.323),Vec3<f32>(0.083,0.382,0.418),pool);
        let scatter=mix(shallow,Vec3<f32>(0.026,0.169,0.276),deep*smoothstep(0.64,3.7,below));
        // Focused sunlight is added after the bed wash, before transmission.
        let floorLight=receiverLight(capture.xyz,mask,caustic,warp,mottle,pool,deep,subject);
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
    // SlateInkStroke's sealed water sector. Return radius and height
    // in the local radial frame. A zero-width endpoint closes the seam.
    fn quillWaterSector(u:f32,a:Vec2<f32>,radius:f32,thickness:f32,seed:f32,wobble:f32)->Vec2<f32> {
        let wave=sin(seed+u*11.0)+0.49*sin(u*22.7-seed);
        let shoulder=sqrt(max(0.0,sin(3.141593*u)));
        let width=thickness*shoulder*(0.85+0.217*wave+0.175*sin(u*36.54+seed));
        return Vec2<f32>(radius+wobble*wave+width*a.x,width*0.38*a.y);
    }
    // Closed-form fwidth of the height at the near plane. The view ray
    // is affine in pane UV. Use its two rise increments so an adjacent
    // split screen or a dry fragment cannot affect this lens.
    fn lensWaterBlur(meniscus:f32,plane:f32,riseStep:f32)->f32 {
        return max(0.0035+0.267*meniscus,1.84*plane*riseStep);
    }
    // Integrate the three moving bands along the visible water column,
    // rather than projecting a bright stripe onto a far receiver.
    fn lensWaterBeam(source:Vec2<f32>,drift:Vec2<f32>,travel:f32,clock:f32)->f32 {
        let kx=Vec3<f32>(0.698,0.39,-0.82);
        let kz=Vec3<f32>(0.388,1.52,0.81);
        let phase=kx*source.x+kz*source.y+Vec3<f32>(0.31,-0.44,0.37)*clock;
        let wave=(kx*drift.x+kz*drift.y)*(13.5*(1.0-exp(-travel/13.5)));
        let sky=cos(phase+0.49*wave)*exp(-0.041*wave*wave);
        let haze=0.428+dot(Vec3<f32>(0.286,0.169,0.237),sky);
        return smoothstep(0.27,0.739,haze)*smoothstep(0.74,7.1,travel);
    }
    fn lensWaterDay(phase:f32,rain:f32)->f32 {
        let day=smoothstep(-0.15,0.52,sin((phase+0.006)*6.2831853))*(1.0-0.65*rain);
        return 0.56+0.44*day;
    }
    // Submerged sediment, excluding pebbles and tagged characters.
    fn basinWaterClay(bed:Vec3<f32>,dye:u32,reed:f32)->Vec3<f32> {
        let light=dot(bed,Vec3<f32>(0.27,0.63,0.10));
        var clay=light*Vec3<f32>(0.698,0.792,0.529)+Vec3<f32>(0.028,0.032,0.023);
        if dye==1u {
            let duck=light*Vec3<f32>(0.833,0.877,0.324)+Vec3<f32>(0.045,0.052,0.011);
            clay=mix(clay,duck,reed);
        }
        if dye==2u {clay=Vec3<f32>(0.077,0.043,0.135)+Vec3<f32>(0.656,0.587,0.912)*light;}
        if dye==3u {clay=light*Vec3<f32>(0.417,0.194,0.497)+Vec3<f32>(0.041,0.022,0.057);}
        if dye==4u {clay=Vec3<f32>(0.026,0.078,0.022)+Vec3<f32>(0.348,0.653,0.194)*light;}
        return mix(bed,clay,0.947);
    }
}
