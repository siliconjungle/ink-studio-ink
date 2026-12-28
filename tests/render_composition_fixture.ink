module Studio.RenderCompositionFixture;

import "std:json" as json;
import "render_look_fixture.ink" as f;
import "../src/render_stage_material.ink" as mat;
import "../src/render_stage_scene.ink" as scene;
import "../src/render_stage_optics.ink" as optics;
import "../src/render_stage_composition.ink" as compose;
import "../src/render_stage_settings.ink" as settings;
import "../src/render_stage_driver.ink" as driver;
import "../src/render_stage_select.ink" as pick;
import "../src/render_stage_stack.ink" as look;
import "../src/render_color_stages.ink" as c;
import "../src/render_shadow_art.ink" as art;
import "../src/surface_look.ink" as paint;

// Input to the original rendering/color-stages.js upload. World data
// holds live glass, surfaceData carries owner in its first float, and
// anim.base holds the rest centers and packed 0x604020 splat colors.
fn world()->mat.World {
    let centers:List<f32>=[0.0,0.49,0.5,0.54,0.56,1.0];
    let slots:List<f32>=[0.0,1.0,1.0,1.0,1.0,2.0];
    let data:Buffer<f32>=buffer_fill(96,0.0);
    var base:Buffer<f32>=buffer_fill(96,0.0);
    var owners:Buffer<f32>=buffer_fill(48,0.0);
    for i in 0..6 {
        base=base.set(i*16,centers.at_or(i,0.0)).set(i*16+7,6307872.0);
        owners=owners.set(i*8,slots.at_or(i,0.0));
    }
    let w=mat.World{..mat.world(6,data.set(75,256.0).freeze()),rest:Some(base.freeze())};
    return pick.bindSurfaces(w,owners.freeze());
}
fn meta()->art.Metadata {return art.Metadata{..art.unnamed(),surfaces:["Clerestory","Vault"]};}
fn assets()->settings.Resources {
    return settings.Resources{paint:paint.Palette{colors:[0x4a9821],roles:[]},tiles:[]};
}
fn stack(stops:String)->json.Json {
    let op=json.object([f.pair("type",json.text("exposure")),f.pair("stops",f.number(stops))]);
    return json.object([f.pair("name",json.text("Exposure")),f.pair("steps",json.array([op]))]);
}
fn glass(stage:String)->json.Json {
    let key=json.object([f.pair("mediumKind",json.text("glass")),f.pair("medium",json.text("Clerestory"))]);
    return json.object([f.pair("stage",json.text(stage)),f.pair("order",f.number("1")),
        f.pair("select",key),f.pair("stack",stack("1"))]);
}
fn globalRows()->json.Json {
    let first=json.object([f.pair("stage",json.text("lit")),f.pair("order",f.number("-2")),f.pair("stack",stack("-1"))]);
    return json.array([first,glass("material"),glass("lit")]);
}
fn palette(stage:String,colors:List<json.Json>)->json.Json {
    let mask=json.object([f.pair("type",json.text("axis")),f.pair("axis",json.text("x")),
        f.pair("range",json.array([f.number("0"),f.number("1")])),f.pair("interpolation",json.text("linear"))]);
    return json.object([f.pair("stage",json.text(stage)),f.pair("weight",f.number("0.95")),
        f.pair("mask",mask),f.pair("palette",f.obj("palette",json.array(colors)))]);
}
fn localRows()->json.Json {
    let material=palette("material",[json.text("#e34410")]);
    let lit=palette("lit",[json.text("#204060"),json.text("#8060a0")]);
    return json.object([f.pair("id",json.text("Clerestory")),f.pair("renderStages",json.array([material,lit]))]);
}
fn vault()->json.Json {
    let options=f.obj("palette",json.array([json.text("moss")]));
    let row=json.object([f.pair("stage",json.text("lit")),f.pair("palette",options)]);
    return json.object([f.pair("id",json.text("Vault")),f.pair("paletteRoles",f.obj("moss",f.number("0"))),
        f.pair("renderStages",json.array([row]))]);
}
fn medium(name:String)->json.Member {return f.pair("select",f.obj("medium",json.text(name)));}
fn opticalRows()->json.Json {
    let kind=f.obj("mediumKind",json.text("reflection"));
    let last=json.object([f.pair("select",kind),f.pair("order",f.number("1")),f.pair("stack",stack("1"))]);
    let inks=json.array([json.text("#110022"),json.text("#536d87"),json.text("#fcfcfc")]);
    let both=json.object([medium("mirror"),f.pair("stack",stack("-1")),f.pair("palette",inks),f.pair("weight",f.number("0.5"))]);
    let water=json.object([medium("Lake"),f.pair("stack",stack("1"))]);
    let other=json.object([medium("Other"),f.pair("stack",stack("-3"))]);
    return json.array([last,both,water,other]);
}
fn pool()->c.Pool {
    return c.Pool{..c.dry(),linked:true,wet:true,first:8,end:17,
        tint:c.rgb(0.1f64,0.25f64,0.625f64),deepTint:c.rgb(0.04f64,0.09f64,0.2f64),
        surface:c.rgb(0.2f64,0.35f64,0.75f64),extinction:c.rgb(0.3f64,0.2f64,0.1f64),near:2f64,far:5f64};
}
fn base()->c.Upload {return c.Upload{..c.defaults(),pool:pool(),optics:true,maximum:6,capacity:6};}
fn names()->optics.Media {return optics.names("Lake","mirror");}
fn plans()->Result<List<driver.Plan>,String> {
    let a=scene.surface(localRows(),assets(),None)?;
    let b=scene.surface(vault(),assets(),None)?;
    return Ok([a,b]);
}
fn linked(o:driver.Optics,u:c.Upload)->Result<look.Source,String> {
    let main=scene.prepare(globalRows(),assets(),None)?;
    let local=plans()?;
    let selected=compose.prepare(world(),meta(),[],main,local,o,names(),u)?;
    return compose.display(selected,3,2);
}
fn render(u:c.Upload)->Result<look.Source,String> {
    let o=optics.prepare(opticalRows(),assets())?;
    return linked(o,u);
}
fn quiet(o:driver.Optics,u:c.Upload)->Result<look.Source,String> {
    let main=driver.Plan{layers:[],book:look.book([])};
    let selected=compose.prepare(mat.world(0,[]),art.unnamed(),[],main,[],o,names(),u)?;
    return compose.display(selected,3,2);
}
