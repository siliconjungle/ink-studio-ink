module Studio.WeatherLightningTests;
import "../src/weather_lightning.ink" as l;
import "../src/rig.ink" as r;

// Studio ee23e527 lightning.js, cue followed by a zero-attack flash.
fn storm()->Result<l.Track,String> {
    let near=l.Event{..l.event("sky",r.point(2f64,1f64,8f64),0f64),time:None,cue:Some("storm")};
    let far=l.Event{..l.event("far",r.point(0f64,0f64,10f64),1.02f64),
        duration:0.6f64,color:0xff0055,radius:6f64,attack:0f64};
    return l.compile([far,near],[l.Cue{id:"storm",time:1f64,enabled:true}]);
}
fn close(q:r.Point,x:f64,y:f64,z:f64)->Bool {return r.magnitude(r.sub(q,r.point(x,y,z)))<1e-10f64;}
fn energy(f:l.Frame)->Bool {
    let at=r.point(0f64,0f64,6f64);
    let direct=l.light(f,at,None);
    let back=l.light(f,at,Some(r.point(0f64,0f64,-1f64)));
    return f.step==1f64 && l.light(f,r.point(22f64,0f64,0f64),None)==None &&
        direct.fold(fn(p)=>close(p,1.6604567712753373f64,1.5465123247366572f64,1.8041433834730176f64),fn(unit)=>false) &&
        back.fold(fn(p)=>close(p,0.19925481255304045f64,0.18558147896839886f64,0.21649720601676212f64),fn(unit)=>false);
}
fn halo(f:l.Frame)->Bool {
    let ray=r.point(0f64,0f64,1f64);
    let sky=r.point(0.12f64,0.26f64,0.33f64);
    return close(l.sky(f,r.zero(),ray,sky),0.8688870790558285f64,0.7093479119138835f64,0.9430147290301268f64) &&
        close(l.sky(f,r.point(0f64,-3f64,0f64),ray,sky),0.5039389909396461f64,0.590911668173681f64,0.725586490952221f64) &&
        l.sky(f,r.zero(),r.scale(ray,-1f64),sky)==sky;
}
fn test_sky_reflection_and_surface_energy()->Bool {
    return match storm() {
        Err(reason)=>false,
        Ok(t)=>l.frame(t,1.03f64).fold(fn(a)=>energy(a)&&halo(a),fn(unit)=>false),
    };
}
fn test_cue_boundaries_and_expiry()->Bool {
    return match storm() {
        Err(reason)=>false,
        Ok(t)=>l.eventsBetween(t,1f64,1.02f64).map(fn(q)=>q.id)==["far"] &&
            t.markers.map(fn(q)=>q.id)==["sky","far"] && l.frame(t,1f64)==None && l.frame(t,1.62f64)==None,
    };
}
fn rejected(t:Result<l.Track,String>)->Bool {
    return match t {Err(reason)=>true,Ok(track)=>false,};
}
fn test_ambiguous_and_disabled_cues()->Bool {
    let a=l.Cue{id:"storm",time:1f64,enabled:true};
    let b=l.Cue{..a,time:3f64};
    let e=l.Event{..l.event("sky",r.zero(),0f64),time:None,cue:Some("storm")};
    let single=l.compile([e],[a,l.Cue{..b,enabled:false}]);
    return rejected(l.compile([e],[a,b])) && rejected(l.compile([e,e],[a])) &&
        match single {Err(reason)=>false,Ok(t)=>t.markers.map(fn(q)=>q.time)==[1f64],};
}
