module Studio.RenderEffectFixture;
import "../src/render_effect_field.ink" as fx;
import "../src/geometry_domain.ink" as domain;
import "../src/rig.ink" as r;

fn layout()->domain.Grid {
    return domain.Grid{width:4,height:3,dx:0.5f64,dz:1f64,ox: -1f64,oz: -1.5f64};
}
fn channels()->List<fx.Channel> {
    return [fx.Channel{name:"warm",decay:0.5f64,sum:true},fx.Channel{name:"frost",decay:0.2f64,sum:false},fx.channel("mark")];
}
fn start()->Result<fx.Field,String> {
    let open=[true,true,true,true,true,false,true,true,true,true,true,true];
    return fx.field(layout(),open,channels());
}
fn lamp()->fx.Event {
    let b=fx.brush([fx.value("warm",0.75f64),fx.value("frost",1f64)]);
    return fx.event(-0.75f64,-1f64,0f64,fx.Brush{..b,radius:1.25f64,source:Some("lamp")});
}
fn bell()->fx.Event {
    let b=fx.brush([fx.value("warm",-0.65f64),fx.value("frost",0.83f64)]);
    let q=fx.Brush{..b,radius:0.8f64,velocity:fx.pair(0.5f64,0f64),source:Some("bell"),lifetime:Some(1f64)};
    return fx.event(-0.25f64,-1f64,0.5f64,q);
}
fn ring()->fx.Event {
    let b=fx.brush([fx.value("warm",0.38f64),fx.value("frost",0.5f64)]);
    let q=fx.Brush{..b,radius:0.5f64,width:Some(0.625f64),ring:true,speed:0.5f64,source:Some("ring")};
    return fx.event(0.25f64,0f64,0f64,q);
}
fn sigil()->fx.Event {
    let m=fx.Footprint{width:2,height:2,data:[1f64,0.5f64,0.3f64,0.15f64],
        size:fx.pair(1.5f64,2.5f64),direction:fx.pair(0f64,1f64)};
    let b=fx.Brush{..fx.brush([fx.value("mark",1f64)]),mask:Some(m),source:Some("sigil")};
    return fx.event(0f64,0f64,0.3f64,b);
}
fn track()->fx.Stroke {
    let b=fx.brush([fx.value("warm",0.4f64),fx.value("mark",0.75f64)]);
    let keys=[r.point(0f64,-0.75f64,1f64),r.point(0.5f64,0.25f64,1f64),r.point(0.75f64,0.75f64,1f64)];
    return fx.Stroke{keys:keys,spacing:0.25f64,brush:fx.Brush{..b,radius:0.8f64,source:Some("chalk")}};
}
fn populated()->Result<fx.Field,String> {
    let s=start()?;
    return fx.populate(s,[lamp(),bell(),ring(),sigil()],[track()]);
}
