module Studio.ShadePbrFixture;

import "std:json" as j;
import "../src/portauthor_document.ink" as doc;
import "../src/portauthor_data_text.ink" as data;
import "../src/shade_pbr.ink" as pbr;
import "../src/render_shadow_art.ink" as art;
import "../src/rig.ink" as r;
import "../src/js_math.ink" as math;
import "../src/portcolor_core.ink" as color;

fn json(text:String)->j.Json {return data.parse(text).fold(fn(raw)=>raw,fn(e)=>j.null());}
fn missing()->pbr.Plan {
    let env=pbr.Environment{sky:r.zero(),horizon:r.zero(),ground:r.zero(),intensity:0f64};
    return pbr.Plan{names:[],materials:[],bindings:[],defaultId:0,lights:[],environment:env,exposure:0f64,
        projections:[],specularSampling:false,hasBands:false};
}
fn plan(result:Result<Option<pbr.Plan>,String>)->pbr.Plan {
    return result.fold(fn(value)=>value.fold(fn(p)=>p,fn(unit)=>missing()),fn(e)=>missing());
}
fn load(text:String)->pbr.Plan {
    let input=json(text);
    let prepared=pbr.prepare(input,None,pbr.options());
    return plan(prepared);
}
fn close(a:f64,b:f64)->Bool {return math.abs(a-b)<1e-11f64;}
fn near(a:r.Point,b:r.Point)->Bool {return close(a.x,b.x) && close(a.y,b.y) && close(a.z,b.z);}
fn hex(p:r.Point)->u32 {
    return u32_from_f64(color.pack(p.x,p.y,p.z)).fold(fn(word)=>word,fn(e)=>16777216);
}
fn chart(object:String,material:String,part:String,id:String)->pbr.Chart {
    return pbr.Chart{objectId:art.Label.Text(object),materialId:art.Label.Text(material),partId:part,id:id};
}
fn cobalt()->j.Json {
    return json("{\"materials\":{\"cobalt\":{\"baseColor\":\"#263247\",\"roughness\":0.35,\"highlight\":{\"color\":\"#60d7ce\",\"threshold\":0.1}}},\"default\":\"cobalt\",\"environment\":{\"intensity\":0},\"lights\":[{\"direction\":[0,0,1],\"intensity\":2}]}");
}
fn alloy()->j.Json {
    return json("{\"materials\":{\"alloy\":{\"roughness\":0.46,\"metalness\":1},\"texel\":{}},\"bindings\":[{\"select\":{\"material\":\"alloy\"},\"material\":\"alloy\"},{\"select\":{\"material\":\"texel\"},\"material\":\"texel\"}],\"lights\":[{\"direction\":[0,0,1],\"intensity\":2.3}],\"environment\":{\"intensity\":0.28},\"projections\":[{\"material\":\"alloy\",\"origin\":[-2.7,0.11,0.18],\"u\":[5.6,0,0],\"v\":[0,0.35,0],\"reach\":0.5,\"feather\":0,\"channels\":{\"baseColor\":\"#30acac\",\"metalness\":0,\"roughness\":0.8}}]}");
}
fn sea()->pbr.Options {
    return pbr.Options{..pbr.options(),palette:[0x15262f,0x3b6a68,0x72a99b,0xc6e4cf,0x24454e],paletteRoles:json("{\"sea\":[0,4,2,3]}")};
}
fn ramp()->j.Json {
    return json("{\"materials\":{\"alloy\":{\"wrap\":0.16,\"lightingRamp\":{\"role\":\"sea\",\"positions\":[0,0.26,0.68,1],\"interpolation\":\"step\",\"weights\":[1,0.92,0.96,1]},\"highlight\":{\"strength\":0.6,\"lightingRamp\":{\"stops\":[[0,\"#154630\"],[0.27,\"#56ba9a\"],[1,\"#d8ffcc\"]],\"interpolation\":\"smooth\",\"weights\":[0,0.5,1]}}}}}");
}
fn band()->j.Json {
    return json("{\"materials\":{\"alloy\":{\"lightingRamp\":{\"stops\":[[0,\"#253742\"],[0.55,\"#b97652\"],[0.85,\"#f5cc8b\"]],\"interpolation\":\"step\"},\"shadowBand\":{\"strokes\":[{\"points\":[[-1,0,0]],\"radius\":0.5,\"bias\":0.3,\"softness\":0},{\"points\":[[1,0,0]],\"radius\":0.5,\"bias\":-0.3,\"softness\":0}]}}},\"default\":\"alloy\",\"lights\":[{\"direction\":[0.8,0,0.6]}],\"environment\":{\"intensity\":0}}");
}

fn spectrum(count:u32)->j.Json {
    let rows=buffer_fill(count,j.null()).freeze().map_indexed(fn(i)=>fn(q)=>
        j.array([j.number(doc.token(f64_from_u32(i)/f64_from_u32(count-1))),j.text("#0daacc")]));
    let curve=j.object([doc.member("stops",j.array(rows)),doc.member("interpolation",j.text("bezier"))]);
    let raw=j.object([doc.member("lightingRamp",curve)]);
    return j.object([doc.member("materials",j.object([doc.member("ink",raw)]))]);
}
