module Studio.RenderDrivenFixture;

import "std:json" as json;
import "../src/render_look_templates.ink" as templates;
import "render_look_fixture.ink" as f;

fn step(kind:String,key:String,name:String)->List<json.Member> {
    return [f.pair("type",json.text(kind)),f.pair(key,f.param(name))];
}
fn stack()->json.Json {
    let exposure=json.object(step("exposure","stops","stops"));
    let color=json.object(step("saturation","factor","sat").concat([f.pair("amount",f.param("amount"))]));
    let steps=json.array([exposure,color]);
    return json.object([f.pair("name",json.text("Well")),f.pair("amount",f.number("0.8")),f.pair("steps",steps)]);
}
fn mask()->json.Json {
    let range=json.array([f.number("0"),f.param("top")]);
    return json.object([f.pair("type",json.text("axis")),f.pair("axis",json.text("x")),f.pair("range",range),
        f.pair("invert",f.param("invert")),f.pair("interpolation",json.text("linear"))]);
}
fn paint()->templates.Layout {
    return templates.Layout{..templates.empty(),stack:Some(stack()),mask:Some(mask())};
}
fn frame()->templates.Layout {
    return templates.Layout{..paint(),maskOverride:Some(json.boolean(false))};
}
fn scene(doc:templates.Layout,t:f64)->Result<templates.Resolved,String> {
    let s=f.scene(t)?;
    return templates.resolve(doc,f.first(s));
}
