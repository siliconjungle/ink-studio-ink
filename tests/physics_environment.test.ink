module StudioPhysicsEnvironmentTests;
import "../src/physics_environment.ink" as e;
import "../src/physics_terrain.ink" as terrain;
import "../src/geometry_math.ink" as g;
import "../src/rig.ink" as r;

// p39-noise-fields.js and p63-environment-fields.js, Studio
// ee23e527e767bd90a47edc8a817c6774dbfd7a83.
fn close(x:f64,y:f64)->Bool {return g.abs(x-y)<0.00000000001f64;}
fn near(x:r.Point,y:r.Point)->Bool {return g.dist(x,y)<0.00000000001f64;}
fn sampled(field:Result<terrain.Field,String>,point:List<f64>)->terrain.Sample {
    let empty=terrain.Sample{value:0f64,gradient:[]};
    return field.fold(fn(f)=>terrain.sample(f,point).fold(fn(q)=>q,fn(err)=>empty),fn(err)=>empty);
}
fn profile()->e.Profile {
    return e.Profile{..e.coatingDefaults(),bias:0.08f64,depth:0.17f64,
        retention:[e.retain("pine",0.72f64),e.retain("soil",0.88f64)]};
}
fn weather()->e.Settings {
    return e.Settings{..e.defaults(),hour:1f64,rate:-0.5f64,latitude:43f64,declination:4f64,north:-390f64,
        snow:0.83f64,autumn:0.12f64,wind:e.Wind{x:-0.45f64,z:0.2f64},profile:Some(profile())};
}
fn sunrise(s:e.Environment)->Bool {
    return s.hour==6.375f64 && close(s.clock.ambient,0.7842400061206944f64) &&
        close(s.clock.twilight,0.897751946580712f64) && close(s.clock.daylight,0.6628750095635851f64) &&
        near(s.clock.sun,r.point(0.8519218004438517f64,0.11908437755896381f64,0.5099491709473605f64)) &&
        near(s.clock.tint,r.point(1.0682991424721255f64,0.943787541035603f64,0.8833296877819994f64)) &&
        s.profile.fold(fn(p)=>length(p.retention)==9 && length(p.retention.filter(fn(v)=>v.role=="soil" && v.amount==0.88f64))==1,
            fn(unit)=>false);
}
fn test_reverse_scene_clock_handles_wrapping_and_material_overrides()->Bool {
    let reverse=e.Settings{..e.defaults(),hour:24f64,rate:1.25f64,north:720f64};
    return e.evaluate(weather(),37.25f64).fold(fn(s)=>sunrise(s),fn(err)=>false) &&
        e.evaluate(reverse,-43.7f64).fold(fn(s)=>close(s.hour,17.375f64) && s.profile==None,fn(err)=>false);
}
fn coated(q:e.Coated)->Bool {
    return close(q.amount,0.53784f64) && close(q.depth,0.09068272954722f64) &&
        near(q.shape.p,r.point(-0.43622267979455953f64,-0.2885761826469827f64,2.719549894454735f64)) &&
        near(q.color,r.point(0.48319896380904287f64,0.5585648402991943f64,0.6043822294514228f64)) &&
        near(q.shape.cov.x,r.point(0.014519899524206568f64,-0.0003149163824652881f64,0.0023349018146011672f64)) &&
        near(q.shape.cov.y,r.point(-0.0003149163824652881f64,0.021325652385457132f64,0.0021529750229941367f64)) &&
        near(q.shape.cov.z,r.point(0.0023349018146011672f64,0.0021529750229941367f64,0.021215732502533686f64));
}
fn hill(s:e.Environment)->Bool {
    let field=terrain.periodicField(2,-17f64,[Some(8f64),Some(5f64)]);
    let sample=sampled(field,[-0.42f64,2.73f64]);
    let at=r.point(-0.42f64,sample.value,2.73f64);
    let normal=r.point(-sample.gradient.at_or(0,0f64),1f64,-sample.gradient.at_or(1,0f64));
    let p=s.profile.fold(fn(q)=>q,fn(unit)=>e.coatingDefaults());
    let snow=e.Exposure{..e.sample(normal,s.snow),exposure:0.9f64,texture:0.7f64,material:"pine"};
    let cov=r.axes(r.point(0.014f64,0.001f64,0.002f64),r.point(0.001f64,0.018f64,0.003f64),r.point(0.002f64,0.003f64,0.021f64));
    return close(at.y,-0.32960616331855475f64) && close(normal.x,-0.39538599650863526f64) &&
        close(normal.z,-0.2546943813820862f64) && e.deposit(snow,0.1f64,p.slope).fold(fn(q)=>close(q,0.766422f64),fn(err)=>false) &&
        e.coated(snow,at,cov,r.point(0.2f64,0.3f64,0.4f64),p).fold(fn(q)=>coated(q),fn(err)=>false);
}
fn test_periodic_hill_gradient_drives_deposition_color_and_footprint()->Bool {
    return e.evaluate(weather(),37.25f64).fold(fn(s)=>hill(s),fn(err)=>false);
}
fn test_extinction_crosses_fog_floor_and_preserves_faint_scatter()->Bool {
    let fog=e.defaults().fog;
    let a=r.point(-1f64,-1f64,0f64);
    let b=r.point(1f64,1f64,2f64);
    let beam=e.Beam{p:r.point(0f64,0f64,1f64),radius:0.5f64,intensity:1.4f64};
    let faint=e.Beam{p:r.point(0.5f64,0f64,0f64),radius:0.1f64,intensity:1e-18f64};
    return e.opticalDepth(a,b,fog).fold(fn(q)=>close(q,0.12323268350536958f64),fn(err)=>false) &&
        e.scatterLight(a,b,beam,fog).fold(fn(q)=>close(q,0.03695896902837879f64),fn(err)=>false) &&
        e.scatterLight(r.zero(),r.point(1f64,0f64,0f64),faint,fog).fold(fn(q)=>close(q/5.44048483142468e-21f64,1f64),fn(err)=>false);
}
fn test_mixed_periods_and_signed_seeds_reproduce_gradients()->Bool {
    let field=terrain.periodicField(4,305419896f64,[None,Some(5f64),Some(3f64),None]);
    let a=sampled(field,[-7.75f64,0.375f64,-0.125f64,7.25f64]);
    let b=sampled(field,[-7.75f64,5.375f64,2.875f64,7.25f64]);
    let c=sampled(terrain.simplexField(3,-2147483648f64),[0.75f64,-1.25f64,2.375f64]);
    return a==b && close(a.value,-0.08030755743855322f64) && close(a.gradient.at_or(1,0f64),0.21397619148578778f64) &&
        close(a.gradient.at_or(3,0f64),-0.16838871459117985f64) && close(c.value,0.009360498952905714f64) &&
        close(c.gradient.at_or(0,0f64),1.583219952286667f64) && close(c.gradient.at_or(2,0f64),-0.1426361745204681f64);
}
fn rejected(s:e.Settings)->Bool {return e.evaluate(s,0f64).fold(fn(q)=>false,fn(err)=>true);}
fn test_reject_bad_profiles_fog_and_lattice_coordinates()->Bool {
    let fog=e.defaults().fog;
    let invalid=e.Fog{..fog,medium:e.Medium{..fog.medium,height:0.01f64}};
    let bad=e.Profile{..profile(),retention:[e.retain("9wood",0.7f64)]};
    let field=terrain.simplexField(3,0f64);
    return rejected(e.Settings{..weather(),profile:Some(bad)}) && rejected(e.Settings{..weather(),fog:invalid}) &&
        rejected(e.Settings{..weather(),rate:25f64}) &&
        terrain.periodicField(2,0f64,[None,Some(0f64)]).fold(fn(q)=>false,fn(err)=>true) &&
        terrain.simplexField(5,0f64).fold(fn(q)=>false,fn(err)=>true) &&
        terrain.simplexField(3,-4294967296f64).fold(fn(q)=>false,fn(err)=>true) &&
        field.fold(fn(q)=>terrain.sample(q,[0f64,1f64]).fold(fn(v)=>false,fn(err)=>true),fn(err)=>false);
}
