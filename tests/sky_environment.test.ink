module Studio.SkyEnvironmentTests;
import "../src/sky_environment.ink" as sky;
import "../src/portsky_core.ink" as k;
import "../src/rig.ink" as r;
import "../src/js_math.ink" as m;

// sky-environment.js ee23e527 sample/frame, using Slate catalogue Meadow
// swatches and explicit probe angles, cover and palette layers.
fn close(x:f64,y:f64)->Bool {return m.abs(x-y)<0.000000001f64;}
fn same(p:r.Point,x:f64,y:f64,z:f64)->Bool {return close(p.x,x)&&close(p.y,y)&&close(p.z,z);}
fn meadow()->sky.Profile {
    return sky.Profile{..sky.defaults(),zenith:sky.rgb(0x7eacbc),horizon:sky.rgb(0xfedca0),
        sunAzimuth: -0.7f64,sunAltitude:0.42f64,overcast:0.36f64};
}
fn test_weather_profile_linear_light_and_wrap()->Bool {
    let a=meadow();
    let b=sky.Profile{..a,zenith:sky.rgb(0xc56582),overcast:0.92f64,sunAzimuth:5f64};
    let p=sky.transition(a,b,0.25f64);
    return same(p.zenith,0.580324636487145f64,0.6196297551050177f64,0.6893502033214393f64) &&
        close(p.sunAzimuth,-0.8457963267948967f64) && close(p.overcast,0.5f64) && sky.transition(a,b,1f64)==b;
}
fn test_meadow_disk_and_scattered_glow()->Bool {
    let s=sky.frame(meadow(),sky.backdrop());
    return same(s.sun,-0.5882280453703096f64,0.40776045305957015f64,0.6983689422937412f64) &&
        close(s.sunStrength,0.384f64) && close(s.orthoFov,0.6632251157578452f64) &&
        same(sky.shade(s,s.sun),0.788943469241215f64,0.7826980055018077f64,0.7012406105268674f64) &&
        same(sky.scattering(s,s.sun),0.6563274134883985f64,0.7052958884994951f64,0.6736830685391292f64);
}
fn test_scattering_below_horizon()->Bool {
    let s=sky.frame(meadow(),sky.backdrop());
    let ray=r.point(0f64,-0.6f64,0.8f64);
    return same(sky.shade(s,ray),0.18953725490196072f64,0.2454274509803922f64,0.3008235294117647f64) &&
        same(sky.scattering(s,ray),0.8674747587599235f64,0.7821390181590026f64,0.6188455883026831f64) &&
        sky.scattering(s,r.point(0f64,-1f64,0f64))==s.horizon;
}
fn test_reflection_keeps_ramp_and_splat()->Bool {
    let layer=sky.splat(-0.7f64,0.42f64,0.21f64,0.15f64,sky.rgb(0x40bbee),0.31f64,1f64,sky.rgb(0xffffff));
    let field=sky.palette("sunlight",0.35f64);
    let b=sky.Backdrop{..sky.backdrop(),splats:[layer],ramp:sky.palette("elevation",0.4f64),field:field};
    let original=sky.frame(meadow(),b);
    let s=sky.frame(meadow(),sky.Backdrop{..b,field:sky.Palette{..field,reflections:false}});
    let mirror=sky.forReflection(s);
    return sky.forReflection(original)==original && sky.forReflection(mirror)==mirror &&
        same(sky.shade(s,s.sun),0.5225878758026372f64,0.8301425800449632f64,0.7246220804175096f64) &&
        same(sky.shade(mirror,s.sun),0.5994422511594119f64,0.7985014471883295f64,0.7069376092945825f64) &&
        same(sky.shade(mirror,r.point(0f64,0.6f64,0.8f64)),0.4273822022459932f64,0.7521717839041687f64,0.6214657398822282f64);
}
fn test_aerial_override_and_transmission()->Bool {
    let yes=sky.settings(true);
    let source=sky.Settings{..yes,start:Some(7f64),density:Some(0.04f64)};
    let patch=sky.Settings{..yes,density:Some(0.08f64)};
    let profile=sky.Settings{..yes,contrast:Some(0.2f64)};
    let a=sky.Air{start:7f64,density:0.08f64,contrast:0.2f64};
    return sky.aerial(source,Some(patch),profile)==Ok(Some(a)) &&
        sky.aerial(source,Some(sky.settings(false)),profile)==Ok(None) &&
        sky.aerial(yes,Some(sky.Settings{..yes,density:Some(0f64)}),yes)==Ok(None) &&
        sky.aerial(yes,None,sky.Settings{..yes,contrast:Some(1f64)})==Ok(None) &&
        close(k.transmission(a.contrast,a.density,20f64),0.3615172143957243f64) &&
        k.transmission(a.contrast,a.density,-2f64)==1f64;
}

fn checkSeek(t:sky.Timeline)->Bool {
    let p=sky.sample(t,2f64);
    let s=sky.frame(p,sky.backdrop());
    return close(p.overcast,0.46370370370370373f64) && close(p.sunAzimuth,-0.8079972791073309f64) &&
        same(p.zenith,0.5595865359991324f64,0.6344482937772614f64,0.7021790813628288f64) &&
        same(sky.shade(s,s.sun),0.7694319468377008f64,0.7469479722123714f64,0.6813597048444852f64) &&
        sky.sample(t,8f64)==meadow() && close(sky.sample(t,1f64).overcast,0.5f64);
}
fn test_interrupted_weather_capture_and_seek()->Bool {
    let a=meadow();
    let b=sky.Profile{..a,zenith:sky.rgb(0xc56582),overcast:0.92f64,sunAzimuth:5f64};
    let mist=sky.Event{at:0f64,duration:4f64,smooth:false,target:b};
    let clear=sky.Event{at:1f64,duration:3f64,smooth:true,target:a};
    return match sky.compile(a,[clear,mist]) {
        Ok(t)=>checkSeek(t),
        Err(reason)=>false,
    };
}
fn bodies()->sky.Celestial {
    let sun=sky.Body{..sky.body("s","sun",0f64,0.03f64),radius:0.07f64,opacity:0.8f64,glow:0.4f64};
    let mask=sky.Body{..sky.body("m","eclipse",0f64,0.03f64),target:"s",radius:0.035f64,opacity:0.7f64};
    let moon=sky.Body{..sky.body("l","moon",1f64,0.3f64),phase:0f64,opacity:0.92f64};
    return sky.celestials([sun,mask,moon],"s");
}
fn eclipsed(s:sky.Sky)->Bool {
    let moon=r.point(m.sin(1f64)*m.cos(0.3f64),m.sin(0.3f64),m.cos(1f64)*m.cos(0.3f64));
    return close(s.sunStrength,0.19368852366650308f64) &&
        same(sky.shade(s,s.sun),0.9018257020540646f64,0.8278862686496754f64,0.6871119041268271f64) &&
        same(sky.scattering(s,s.sun),0.8100342532005894f64,0.7622943491293875f64,0.6365623713982038f64) &&
        same(sky.shade(s,moon),0.1678709784146759f64,0.1972862750431944f64,0.26400449159480804f64);
}
fn test_replacement_sun_horizon_and_eclipse()->Bool {
    let s=sky.frame(meadow(),sky.backdrop());
    return sky.withCelestials(Some(s),bodies(),r.zero()).fold(fn(a)=>eclipsed(a),fn(unit)=>false);
}
fn test_visible_disk_without_backdrop()->Bool {
    let s=sky.withCelestials(None,bodies(),r.point(0.4f64,0.5f64,0.6f64));
    return s.fold(fn(a)=>a.sunStrength==0f64 &&
        same(sky.shade(a,a.sun),0.6899200000000001f64,0.6923325490196078f64,0.6682164705882353f64),fn(unit)=>false);
}

fn band(value:f64)->Option<r.Point> {
    if value<0.3f64 {return None;}
    return Some(sky.rgb(0x88cc22));
}
fn test_unpainted_band_preserves_scattering()->Bool {
    let s=sky.frame(meadow(),sky.Backdrop{..sky.backdrop(),field:sky.palette("elevation",1f64)});
    let up=sky.shadeWith(s,r.point(0f64,0.6f64,0.8f64),fn(t)=>t,fn(t)=>r.zero(),band);
    let down=sky.scatteringWith(s,r.point(0f64,-0.6f64,0.8f64),fn(t)=>t,fn(t)=>r.zero(),band);
    return same(up,0.5342732649596309f64,0.8002132617975634f64,0.1345655126081435f64) &&
        same(down,0.8674747587599235f64,0.7821390181590026f64,0.6188455883026831f64);
}
