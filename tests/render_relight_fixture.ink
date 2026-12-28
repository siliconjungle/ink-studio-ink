module Studio.RenderRelightFixture;

import "std:json" as j;
import "render_material_fixture.ink" as f;
import "../src/render_relight_settings.ink" as lamp;
import "../src/splats_frames.ink" as posed;
import "../src/rig.ink" as r;

// Pinned plates(makeBuilder,KIT), tests/splat-relighting.test.js.
// Every one of the original 16-value rows, their normals and object IDs.
fn plate(x:f32)->List<f32> {
    return [x,0.0,0.0,3.0,0.20250000059604645,0.0,0.0,6316128.0,0.20250000059604645,
        0.0,0.0008999999845400453,0.0,0.0,0.0,0.0,0.0];
}
fn marker()->List<f32> {
    return [0.0,0.7400000095367432,0.03999999910593033,3.0,0.016899999231100082,0.0,0.0,2127648.0,
        0.016899999231100082,0.0,0.00039999998989515007,32.0,0.0,0.0,0.0,0.0];
}
fn plates()->posed.World {
    let data=plate(-0.8500000238418579).concat(plate(0.8500000238418579)).concat(marker());
    return posed.World{..posed.world(data),normals:[0.0,0.0,1.0,0.0,0.0,1.0,0.0,0.0,1.0]};
}
fn lights(item:j.Json)->j.Json {return f.set("lights",f.set("key",item));}
fn key()->j.Json {
    return j.object([f.member("at",f.rgb("-0.85","0","1")),f.n("range","1.65"),f.n("intensity","1.4"),f.text("color","#ff7878")]);
}
fn rig()->j.Json {return lights(key());}
fn shifted()->j.Json {return lights(f.set("at",f.rgb("0.85","0","1")));}
fn target(value:String)->j.Json {return f.set("object",j.text(value));}
fn mask(value:String)->j.Json {return lights(f.set("select",target(value)));}
fn at(time:String,elevation:String)->j.Json {
    return j.object([f.n("at",time),f.n("azimuth","0"),f.n("elevation",elevation)]);
}
fn sun()->j.Json {
    let keys=j.array([at("0","0.35"),at("4","-0.35")]);
    return j.object([f.text("id","main"),f.text("kind","sun"),f.text("color","#ffffff"),f.member("keys",keys)]);
}
fn sky()->j.Json {return j.object([f.text("primarySun","main"),f.member("bodies",j.array([sun()]))]);}
fn value(base:j.Json,change:j.Json)->Option<lamp.Settings> {
    return lamp.settings(Some(base),Some(change)).fold(fn(a)=>a,fn(issue)=>None);
}
fn point(x:f64)->lamp.Lamp {
    return lamp.Lamp{at:r.point(x,0f64,1f64),reach:1.65f64,reach2:1.65f64*1.65f64,
        intensity:1.4f64,color:r.point(1f64,120f64/255f64,120f64/255f64),select:None};
}
