module Studio.RenderLookFixture;

import "std:json" as json;
import "../src/render_field_query.ink" as q;
import "../src/render_look_inputs.ink" as inputs;
import "../src/pixel_values.ink" as v;

// ee23e527 look-inputs.js. The strength and mask read the same lamp.
// Two different parameter paths share the same weather probe.
fn pair(name:String,x:json.Json)->json.Member {return json.Member{key:name,value:x};}
fn obj(name:String,x:json.Json)->json.Json {return json.object([pair(name,x)]);}
fn number(text:String)->json.Json {return json.number(text);}
fn param(name:String)->json.Json {return obj("$param",json.text(name));}
fn lamp()->q.Address {
    return q.Address{field:"world/signal",target:q.Target.Unset,args:Some(obj("port",json.text("lamp")))};
}
fn weather()->q.Address {
    let target=q.Target.Selector(obj("entity",json.text("quay")));
    return q.Address{field:"weather/light",target:target,args:Some(obj("season",json.text("summer")))};
}
fn miss()->q.Address {return q.Address{field:"missing",target:q.Target.Unset,args:None};}
fn signal(key:String)->inputs.Driver {
    return inputs.Driver{..inputs.driver(inputs.Origin.Signal("lamp")),path:[key]};
}
fn live(index:String)->inputs.Driver {
    return inputs.Driver{..inputs.driver(inputs.Origin.Query(weather())),path:["bands",index]};
}
fn time()->inputs.Driver {return inputs.driver(inputs.Origin.Time);}
fn switched()->inputs.Driver {
    let yes=inputs.Key{at:0f64,value:json.boolean(true)};
    let no=inputs.Key{at:0.5f64,value:json.boolean(false)};
    return inputs.keyed(time(),[yes,no,inputs.Key{..yes,at:2f64}],true);
}
fn ramp(d:inputs.Driver,x:f64,y:f64)->inputs.Driver {
    return inputs.keyed(d,[inputs.key(0f64,x),inputs.key(1f64,y)],false);
}
fn named(key:String,d:inputs.Driver)->inputs.Parameter {return inputs.Parameter{name:key,input:d};}
fn defaults()->List<json.Member> {
    return [pair("stops",number("0.125")),pair("top",number("2")),pair("invert",json.boolean(false)),
        pair("sat",number("0.25")),pair("amount",number("1")),pair("required",number("0.5"))];
}
fn binding()->inputs.Binding {
    let lift=inputs.keyed(time(),[inputs.key(0f64,-1f64),inputs.key(1f64,1f64),inputs.key(2f64,0.5f64)],false);
    let controls=[named("stops",lift),named("top",ramp(signal("heat"),0.25f64,1.25f64)),named("invert",switched()),
        named("sat",ramp(live("0"),0f64,2f64)),named("amount",live("1")),
        named("required",inputs.driver(inputs.Origin.Query(miss())))];
    return inputs.Binding{strength:0.4f64,values:defaults(),control:Some(ramp(signal("enabled"),0.25f64,0.75f64)),params:controls};
}
fn probe(a:q.Address)->q.Reply {
    if a==lamp() {return q.ok(json.object([pair("enabled",json.boolean(true)),pair("heat",number("0.25"))]));}
    if a==weather() {return q.ok(obj("bands",json.array([number("0.6"),number("0.125")])));}
    return q.Reply{status:"missing",value:number("0")};
}
fn capture(p:inputs.Plan)->inputs.Session {
    return inputs.capture(p,fn(a)=>probe(a));
}
fn scene(t:f64)->Result<inputs.Session,String> {
    let plan=inputs.session(t,[binding()])?;
    return Ok(capture(plan));
}
fn first(s:inputs.Session)->inputs.ResultRow {
    return s.rows.at_or(0,inputs.ResultRow{strength:0f64,params:[],controlled:false});
}
fn read(s:inputs.Session,name:String)->f64 {return v.number(v.get(first(s).params,name));}
fn flag(s:inputs.Session,name:String)->Bool {return v.flag(first(s).params,name,false);}
