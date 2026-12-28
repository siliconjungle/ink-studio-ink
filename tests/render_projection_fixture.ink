module Studio.RenderProjectionFixture;

import "std:json" as j;
import "../src/render_effect_projection.ink" as pose;
import "../src/render_effect_surface.ink" as surface;
import "../src/rig.ink" as r;
import "../src/splats_effects.ink" as fx;
import "../src/surface_look.ink" as look;
import "../src/render_effect_registry.ink" as reg;

fn member(k:String,value:j.Json)->j.Member {return j.Member{key:k,value:value};}
fn number(k:String,s:String)->j.Member {return member(k,j.number(s));}
fn label(k:String,s:String)->j.Member {return member(k,j.text(s));}
fn pair(a:String,b:String)->j.Json {return j.array([j.number(a),j.number(b)]);}
fn palette()->look.Palette {return look.Palette{colors:[],roles:[]};}
fn stop(x:String,c:String)->j.Json {
    return j.object([number("at",x),label("color",c)]);
}
fn bands(green:String,width:String)->j.Json {
    let stops=j.array([stop("0.1","#ff0000"),stop(green,"#00ff00"),stop("0.6","#0000ff")]);
    let edge=j.object([number("width",width),label("color","#ffffff")]);
    return j.object([member("stops",stops),member("edge",edge)]);
}
fn stepped()->List<j.Member> {
    return [label("type","projected"),label("pattern","bands"),label("field","ink"),
        label("bandChannel","dye"),member("bands",bands("0.3","0.04"))];
}
fn source()->reg.Input {
    return reg.Input{name:"ink",channels:["dye"],volume:false,revision:1,data:j.null()};
}
fn supplied()->Result<reg.Registry,String> {return reg.supplied(reg.empty(),source());}
fn read(q:reg.Read)->Result<f64,String> {
    if q.source.name!="ink" || q.channel!="dye" {return Err("Expected the sampled dye channel");}
    return Ok(q.position.x+q.time);
}
fn rgba(green:String)->j.Json {
    let red=j.array([j.number("255"),j.number("0"),j.number("0"),j.number("255")]);
    let next=j.array([j.number("0"),j.number(green),j.number("34"),j.number("255")]);
    return j.object([number("width","1"),number("height","1"),number("fps","2"),member("repeat",j.boolean(true)),
        member("frames",j.array([red,next]))]);
}
fn raster()->List<j.Member> {
    return [label("type","projected"),label("pattern","raster"),member("ink",j.boolean(true)),
        member("outputPalette",j.array([j.text("#ff0000"),j.text("#00ff22")])),member("raster",rgba("255"))];
}
fn fade()->List<j.Member> {return [label("type","projected"),label("pattern","fade")];}
fn registry()->Result<reg.Registry,String> {return reg.context(reg.empty().fields,["fade"]);}
fn layers(a:List<j.Member>,b:List<j.Member>)->j.Json {
    let ab=j.object([member("first",j.object(a)),member("second",j.object(b))]);
    return j.object([member("layers",ab)]);
}
fn incident(u:f64,t:f64)->surface.Incident {
    let up=r.point(0f64,1f64,0f64);
    let s=fx.Surface{position:r.point(0.25f64,0f64,3.125f64),normal:up,view:up,rgb:r.zero(),visible:true};
    return surface.Incident{slot:1,index:0,time:t,visibility:1f64,local:r.point(u,0f64,0.15f64),normal:up,sample:s};
}
fn brush(space:String)->List<j.Member> {
    return [label("type","projected"),label("field","ink"),member("scroll",pair("-0.5","2")),
        number("scale","0.5"),member("warpChannels",j.array([j.text("dye"),j.text("dye")])),
        number("warp","0.3"),label("maskChannel","dye"),label("revealChannel","dye"),
        label("pattern","brush"),member("ink",j.boolean(true)),label("space",space)];
}
fn strokes()->Result<reg.Registry,String> {
    let c=reg.context(reg.empty().fields,["brush"])?;
    return reg.supplied(c,source());
}
fn painted(i:pose.Event)->Result<pose.Pixel,String> {
    if i.name!="brush" || reg.at(i.field,"dye")!=i.u+i.time {return Err("Expected the registered brush and the raw field sample");}
    return Ok(pose.Pixel{..i.initial,rgb:r.point(i.x,i.y,i.time),amount:1.5f64});
}
