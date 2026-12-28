module Studio.RenderBakedFixture;

import "std:json" as json;
import "render_look_fixture.ink" as f;
import "render_table_fixture.ink" as t;

// Strict nested domains deliberately catch accidental filtering through
// the wrong table, including one representable value below the boundary.
fn shape(steps:List<json.Json>,amount:String)->List<json.Member> {
    return [t.key("name","Baked"),f.pair("steps",json.array(steps)),f.pair("amount",f.number(amount))];
}
fn source()->json.Json {
    let exposure=json.object([t.key("type","exposure"),f.pair("stops",f.number("0.75")),f.pair("amount",f.number("0.6"))]);
    return json.object(shape([exposure],"0.7"));
}
fn triple(value:String)->json.Json {return t.numbers([value,value,value]);}
fn op(tri:Bool,extra:List<json.Member>)->json.Json {
    let lo=if tri {"0.125"} else {"0.25"};
    let hi=if tri {"0.875"} else {"0.75"};
    let lookup=t.document([t.key("domainPolicy","error"),f.pair("domainMin",triple(lo)),
        f.pair("domainMax",triple(hi)),t.key("interpolation",if tri {"trilinear"} else {"tetrahedral"})]);
    return json.object([t.key("type","lut"),f.pair("lut",lookup)].concat(extra));
}
fn metrics(mode:String,rmse:String)->json.Json {
    return json.object([t.key("mode",mode),f.pair("maxChannelError",f.number("0.02")),f.pair("rmse",f.number(rmse))]);
}
fn mark(steps:List<json.Json>,amount:String,next:json.Json,error:json.Json)->json.Json {
    let baked=json.object([f.pair("source",next),f.pair("error",error)]);
    return json.object(shape(steps,amount).concat([f.pair("baked",baked)]));
}
fn bake(doc:json.Json,inner:Bool)->json.Json {
    return mark([op(inner,[])],if inner {"0.5"} else {"0.8"},doc,metrics("sampled","0.01"));
}
fn nested()->json.Json {return bake(bake(source(),true),false);}
