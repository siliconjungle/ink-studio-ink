module Studio.RenderMaterialFixture;

import "std:json" as j;
import "../src/pixel_values.ink" as v;
import "../src/geometry_math.ink" as g;

fn member(key:String,val:j.Json)->j.Member {return j.Member{key:key,value:val};}
fn set(key:String,val:j.Json)->j.Json {return j.object([member(key,val)]);}
fn text(key:String,val:String)->j.Member {return member(key,j.text(val));}
fn n(key:String,val:String)->j.Member {return member(key,j.number(val));}
fn num(key:String,val:String)->j.Json {return j.object([n(key,val)]);}
fn at(raw:j.Json,key:String)->j.Json {return v.get(v.fields(raw),key);}
fn number(raw:j.Json,key:String)->f64 {return v.number(at(raw,key));}
fn pair(a:String,b:String)->j.Json {return j.array([j.number(a),j.number(b)]);}
fn rgb(a:String,b:String,c:String)->j.Json {return j.array([j.number(a),j.number(b),j.number(c)]);}
fn channels(raw:j.Json)->List<f64> {return v.items(raw).map(fn(x)=>v.number(x));}
fn close(a:f64,b:f64)->Bool {return g.abs(a-b)<1e-10f64;}
fn sample()->j.Json {
    let coat=j.object([n("weight","0.8"),text("color","#ffcc88")]);
    return j.object([member("roughness",pair("0.1","0.7")),n("metalness","0.6"),n("ior","1.7"),member("coating",coat)]);
}
fn metal()->j.Json {
    return j.object([n("metalness","1"),member("roughness",pair("0.12","0.64")),n("transmission","1")]);
}
fn silk()->j.Json {
    return j.object([text("type","sheen"),text("color","#ffffff"),n("strength","0.2")]);
}
fn conductor()->j.Json {
    let surface=set("layers",set("silk",silk()));
    return j.object([member("r",j.array([j.number("0")])),member("surface",surface)]);
}
fn thin()->j.Json {
    return j.object([n("transmission","0.7"),n("ior","1.5"),n("thickness","0.0001")]);
}

fn rich()->j.Json {
    let coat=j.object([n("roughness","0"),n("ior","1.9"),text("color","#fa2b94"),n("weight","0.8")]);
    let controls=j.object([member("roughness",pair("0","0.75")),n("metalness","0.25"),n("ior","1.7"),
        n("transmission","0.8"),n("absorption","1.2"),n("thickness","2"),member("coating",coat)]);
    let optical=j.object([n("scattering","2"),text("scatteringColor","#e07080"),member("depth",num("scale","2.3")),
        text("reflectionColor","#badbed")]);
    return j.object([member("controls",controls),n("albedo","0"),member("optical",optical)]);
}
fn layer(raw:j.Json,key:String)->j.Json {return at(at(at(raw,"surface"),"layers"),key);}
fn spec(raw:j.Json)->j.Json {return layer(raw,"control-specular");}
fn coat(raw:j.Json)->j.Json {return layer(raw,"control-coating");}
fn tint(raw:j.Json)->List<f64> {return channels(at(at(raw,"surface"),"materialBaseColor"));}
