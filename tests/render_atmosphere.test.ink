module Studio.RenderAtmosphereTests;
import "../src/render_atmosphere.ink" as scattering;
import "../src/rig.ink" as r;
import "../src/js_math.ink" as math;

// Rebirth e1d8ce650ac93bf3b952ac1a9534eec9da2aa4fc, world/weather.js
// crossingSky, veilAir, fenAir. Inputs are scene-space, before presentation.
fn nearAir(a:r.Point,b:r.Point)->Bool {
    let d=r.sub(a,b);
    return r.dot(d,d)<1e-22f64;
}
fn valley(day:f64,dusk:f64)->r.Point {
    return scattering.ambientSkyCpu(r.point(0.115f64,0.17f64,0.272f64),r.point(0.493f64,0.677f64,0.784f64),
        r.point(0.916f64,0.639f64,0.453f64),day,0.48f64*dusk);
}
fn amount(depth:f64,rain:f64)->f64 {
    return scattering.aerialAmountCpu(depth,2f64,25f64,0.091f64,1f64+0.39f64*rain);
}
fn test_meadow_depth_clamps()->Bool {
    let sky=valley(1f64,0f64);
    let paint=r.point(0.12f64,0.21f64,0.31f64);
    return amount(-25f64,1f64)==0f64 && amount(2f64,0f64)==0f64 && amount(40f64,0f64)==0.091f64 &&
        nearAir(scattering.scatterPaintCpu(paint,1f64,sky,amount(25f64,0f64)),r.point(0.153943f64,0.252497f64,0.353134f64));
}
fn test_rain_at_partial_coverage()->Bool {
    let sky=valley(0.38f64,0.72f64);
    let k=amount(13.5f64,0.63f64);
    let paint=r.point(0.12f64,0.21f64,0.31f64);
    return nearAir(sky,r.point(0.485823616f64,0.458163104f64,0.461873664f64)) &&
        nearAir(scattering.scatterPaintCpu(paint,0.4f64,sky,k),r.point(0.124212944707812f64,0.208484691271481f64,0.302900881123055f64)) &&
        nearAir(scattering.scatterPaintCpu(r.zero(),0f64,sky,k),r.zero());
}
fn test_two_horizon_bands()->Bool {
    let veil=scattering.horizonBandCpu(0f64,0.0022f64,4.54f64);
    let fen=scattering.horizonBandCpu(-0.1f64,0.00126f64,5.57f64);
    return veil>0.80820068f64 && veil<0.80820070f64 && fen>0.55374541f64 && fen<0.55374543f64;
}
// editor/orbit.observe points down -Z at azimuth zero. At the quiet
// telescope's opening time (7.41), undo orbitSky's angular drift to find
// the centre of the spiral. The lens and Moon use the same direction.
fn test_quiet_telescope_projection()->Bool {
    let aim=r.point(0.404458758485106f64,0.180615031199072f64,-0.896544099969235f64);
    let az=0.423793996311816f64;
    let alt=0.181611730604884f64;
    let angles=scattering.celestialAnglesCpu(r.scale(aim,72f64));
    let da=angles.azimuth-az;
    let de=angles.elevation-alt;
    return nearAir(scattering.celestialRayCpu(az,alt),aim) && da*da+de*de<1e-22f64;
}
fn test_celestial_poles_and_bearing()->Bool {
    let high=scattering.celestialAnglesCpu(r.point(0f64,7f64,0f64));
    let low=scattering.celestialAnglesCpu(r.point(0f64,-7f64,0f64));
    let east=scattering.celestialAnglesCpu(r.point(17f64,0f64,0f64));
    return high.azimuth==0f64 && low.azimuth==0f64 && high.elevation>1.57079632f64 &&
        low.elevation< -1.57079632f64 && east.azimuth>1.57079632f64 && east.elevation==0f64;
}
// crossingDome, eye 17 m south of each entry, looking east along
// the horizon. Cinder moves the dome centre 24 m and uses radius 278.
fn test_book_world_silhouettes()->Bool {
    let ray=r.point(1f64,0f64,0f64);
    let blend=r.smooth(0.12f64);
    let inv=f64_div(1f64-blend,138f64)+f64_div(blend,305f64);
    let dune=scattering.domeOffsetCpu(r.point(0f64,0f64,44f64),inv,0.86f64);
    let reach=scattering.domeOffsetCpu(r.point(-3.3f64,0f64,68f64),f64_div(1f64,278f64),0.86f64);
    let far=scattering.domeOffsetCpu(r.point(500f64,0f64,0f64),inv,0.86f64);
    return nearAir(scattering.shellRayCpu(ray,dune,0.01f64),r.point(0.9501142325190067f64,0f64,0.31190214036588265f64)) &&
        nearAir(scattering.shellRayCpu(ray,reach,0.01f64),r.point(0.9696229825693548f64,0f64,0.2446043165467626f64)) &&
        nearAir(far,r.point(0.86f64,0f64,0f64)) && nearAir(scattering.shellRayCpu(ray,far,0.01f64),ray);
}
// SlateWeather.paint diamond zero, 320 seconds, local anchor z=21.
// Z is identical for all four corners in the due-north view.
fn test_world_locked_storm_volume()->Bool {
    let z=0.10429556667804718f64*22f64+0.24f64*320f64;
    let rain=scattering.periodicOffsetCpu(z-277f64,22f64);
    let snow=scattering.periodicOffsetCpu(z+0.6f64*0.46f64*math.sin(0.3934142589569092f64*57f64+480f64)-533f64,22f64);
    return nearAir(r.point(rain,snow,0f64),r.point(0.09450246691704933f64,8.031523750696806f64,0f64)) &&
        scattering.periodicOffsetCpu(-11f64,22f64)== -11f64 && scattering.periodicOffsetCpu(11f64,22f64)== -11f64;
}
// Meadow storm: an eight metre radius, evaluated in three dimensions.
fn test_flash_falloff()->Bool {
    return scattering.flashFalloffCpu(0f64,0.125f64)==1f64 &&
        scattering.flashFalloffCpu(4f64,0.125f64)==0.25f64 &&
        scattering.flashFalloffCpu(6f64,0.125f64)==0.0625f64 &&
        scattering.flashFalloffCpu(8f64,0.125f64)==0f64 &&
        scattering.flashFalloffCpu(10f64,0.125f64)==0f64 &&
        scattering.flashFalloffCpu(0f64,0f64)==0f64;
}
// Pinned world/weather.js crossingDome and render/sprite-surfaces.js.
// The clear layer here already includes twilight.
fn cloudFront(day:f64,snow:f64,storm:f64)->r.Point {
    let light=scattering.ambientSkyCpu(r.point(0.36f64,0.46f64,0.68f64),r.point(1f64,1f64,1f64),r.zero(),day,0f64);
    return scattering.paintedFrontCpu(r.point(0.12f64,0.42f64,0.61f64),r.point(0.45f64,0.57f64,0.72f64),
        light,r.point(0.29f64,0.30f64,0.31f64),0.72f64,snow,storm*0.94f64);
}
fn test_overcast_transition()->Bool {
    return nearAir(cloudFront(0f64,1f64,1f64),r.point(0.2149776f64,0.33237696f64,0.56611328f64)) &&
        nearAir(cloudFront(0.38f64,0.62f64,0.62f64),r.point(0.2440043235328f64,0.42994742249088f64,0.62225391363584f64)) &&
        nearAir(cloudFront(1f64,0f64,1f64),r.point(0.4302f64,0.561f64,0.7134f64)) &&
        nearAir(cloudFront(0f64,0f64,0f64),r.point(0.12f64,0.42f64,0.61f64));
}
fn frostSlope(up:f64)->r.Point {
    let value=r.dot(r.point(0.31f64,0.23f64,0.14f64),r.point(0.28f64,0.6f64,0.12f64));
    return scattering.powderLightCpu(r.point(0.74f64,0.83f64,0.9f64),r.point(0.62f64,0.712f64,0.805f64),
        r.point(0.946f64,0.963f64,0.979f64),r.smooth(f64_div(up-0.29f64,0.64f64)),r.point(0.054f64,0.054f64,0.065f64),value);
}
fn test_exposed_powder()->Bool {
    return nearAir(frostSlope(0.29f64),r.point(0.4718464f64,0.6040064f64,0.740204f64)) &&
        nearAir(frostSlope(0.61f64),r.point(0.5924664f64,0.7081714f64,0.818504f64)) &&
        nearAir(frostSlope(1f64),r.point(0.7130864f64,0.8123364f64,0.896804f64));
}

// SlateImpact's falling pass, scene depth minus eye distance in metres.
fn test_soft_storm_intersections()->Bool {
    let drop=scattering.particleContactCpu(0.02f64,-0.013f64,0.038f64);
    let flake=drop*scattering.particleContactCpu(0.02f64,-0.008f64,0.074f64);
    return scattering.particleContactCpu(-0.014f64,-0.013f64,0.038f64)==0f64 &&
        scattering.particleContactCpu(0.08f64,-0.008f64,0.074f64)==1f64 &&
        drop>0.71422755f64 && drop<0.71422757f64 && flake>0.19295884f64 && flake<0.19295886f64;
}
graphics {
    @fragment @location(0)
    fn stormContactProbe()->Vec4<f32> {
        let core=scattering.particleContact(0.02,Vec2<f32>(-0.013,0.038));
        let soft=core*scattering.particleContact(0.02,Vec2<f32>(-0.008,0.074));
        return Vec4<f32>(abs(core-0.71422756),abs(soft-0.19295885),0.0,1.0);
    }
    @fragment @location(0)
    fn celestialProbe()->Vec4<f32> {
        let aim=Vec3<f32>(0.40445876,0.18061503,-0.8965441);
        let angles=scattering.celestialAngles(72.0*aim);
        let ray=scattering.celestialRay(angles.x,angles.y);
        return Vec4<f32>(abs(angles-Vec2<f32>(0.423794,0.18161173)),length(aim-ray),1.0);
    }
    // sprite-surfaces.js rainUV at 6196.25 s in the saved autumn storm.
    // The same cell at the reset movement clock has no visible ring.
    @fragment @location(0)
    fn weatherProbe()->Vec4<f32> {
        let cell=Vec2<f32>(0.765625,0.5);
        let edges=Vec2<f32>(0.012,0.04);
        let saved=scattering.rainRing(cell,6196.25*0.87,0.4,edges);
        let reset=scattering.rainRing(cell,0.0,0.4,edges);
        return Vec4<f32>(abs(saved-0.2230835),reset,abs(scattering.flashFalloff(4.0,0.125)-0.25),1.0);
    }
    @fragment @location(0)
    fn atmosphericProbe()->Vec4<f32> {
        let sky=scattering.ambientSky(Vec3<f32>(0.115,0.17,0.272),Vec3<f32>(0.493,0.677,0.784),
            Vec3<f32>(0.916,0.639,0.453),0.38,0.72*0.48);
        let k=scattering.aerialAmount(13.5,2.0,25.0,0.091,1.0+0.39*0.63);
        let lit=scattering.scatterPaint(Vec3<f32>(0.12,0.21,0.31),0.4,sky,k);
        let tone=scattering.pigmentRange(Vec3<f32>(0.12,0.21,0.31),0.4,0.01,Vec3<f32>(0.26,0.62,0.12));
        let rim=scattering.solarExposure(-0.005,Vec2<f32>(-0.32,0.31),Vec2<f32>(0.02,0.51));
        let fog=scattering.horizonBand(0.1,0.00126,5.57);
        return Vec4<f32>(length(lit-Vec3<f32>(0.124212945,0.20848469,0.30290088)),
            length(tone-Vec3<f32>(0.4965,0.775,0.475)),length(rim-Vec2<f32>(0.5,1.0))+abs(fog-0.55374542),1.0);
    }
}
