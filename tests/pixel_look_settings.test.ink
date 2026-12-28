module Studio.PixelLookSettingsTest;
import "std:json" as j;
import "../src/pixel_look_settings.ink" as authored;
import "../src/pixel_look.ink" as look;
import "../src/render_color_stages.ink" as c;

// PixelLook at ee23e527e767bd90a47edc8a817c6774dbfd7a83.
fn field(name:String,x:j.Json)->j.Member {return j.Member{key:name,value:x};}
fn rule(a:j.Json,b:j.Json)->j.Json {return j.object([field("from",a),field("to",b)]);}
fn palette()->List<u32> {return [0x060911,0x40546a,0x40546a,0xf6dc91,0x14305e,0xd9ddef];}
fn roles()->j.Json {
    return j.object([field("coat",j.array([j.number("0"),j.number("1"),j.number("3"),j.number("4")])),
        field("coat.highlight",j.array([j.number("5")])),field("trim",j.array([j.number("1"),j.number("4")])),
        field("gold",j.array([j.number("3")]))]);
}
fn overrides()->j.Json {
    return j.object([field("rules",j.array([rule(j.text("coat"),j.text("#176bfa")),
        rule(j.text("#40546a"),j.text("gold")),rule(j.text("coat.midtone"),j.text("coat.highlight")),
        rule(j.number("3"),j.number("0"))])),field("protect",j.array([j.text("trim.1")]))]);
}
fn checkGrade(remap:look.Remap)->Bool {
    let prior=[c.rgb(0.35f64,0.4f64,0.8f64),c.rgb(0.6f64,0.75f64,0.9f64),c.rgb(0.3f64,0.2f64,0.7f64),
        c.rgb(0.1f64,0.2f64,0.3f64),c.rgb(0.9f64,0.1f64,0.1f64),c.rgb(0.9f64,0.8f64,0.7f64)].map(fn(x)=>look.rounded(x));
    let p=look.Plan{..look.empty(),remap:remap};
    let s=look.Plan{..p,steps:[look.step("saturation",0.87f64)]};
    let a=look.colorGrade(palette(),prior,p);
    let b=authored.framePalette(palette(),prior,s,None,true,false);
    return a.fold(fn(colors)=>look.gradePalette(colors)==[0x176bfa,0xd9ddef,0xf6dc91,0,0x14305e,0xe5ccb2],fn(e)=>false) &&
        b.fold(fn(f)=>f.grade==f.colorGrade && look.gradePalette(f.grade)==[0x176bfa,0xd9ddef,0xf6dc91,0,0x14305e,0xe3ccb6] &&
            f.grade.at_or(5,look.swatch(0))==c.rgb(0.888949990272522f64,0.8019500374794006f64,0.7149499654769897f64),fn(e)=>false);
}
fn test_remap_then_animate()->Bool {
    return authored.prepareRemap(palette(),roles(),overrides()).fold(fn(r)=>checkGrade(r),fn(e)=>false);
}
fn bad(a:j.Json,b:j.Json)->Bool {
    let r=j.object([field("rules",j.array([rule(a,b)]))]);
    return authored.prepareRemap(palette(),roles(),r).fold(fn(x)=>false,fn(e)=>true);
}
fn test_selectors()->Bool {
    return bad(j.text("coat.01"),j.number("1")) && bad(j.text("coat.4"),j.number("1")) &&
        bad(j.number("6"),j.text("gold")) && bad(j.text("#abcdef"),j.text("gold")) &&
        bad(j.number("1"),j.text("trim")) && bad(j.number("0"),j.number("16777216"));
}
fn tone()->j.Json {
    let stops=j.array([j.array([j.number("0"),j.text("#000000")]),j.array([j.number("0.37"),j.text("#44c73D")]),
        j.array([j.number("1"),j.text("#fff1cd")])]);
    return j.object([field("cutoff",j.number("0.1")),field("amount",j.number("0.65")),
        field("preserveDots",j.boolean(false)),field("stops",stops)]);
}
fn test_tone_override()->Bool {
    let color=c.rgb(0.65f64,0.72f64,0.69f64);
    let taps=[-3f64,0f64,1f64,3f64];
    return authored.prepareTone(tone()).fold(fn(opt)=>opt.fold(fn(t)=>!t.settings.preserveDots &&
        t.palette==[0,0x44c73d,0xfff1cd] && taps.map(fn(x)=>look.toneIndex(t,color,x,-1f64))==[1,1,1,2],
        fn(unit)=>false),fn(e)=>false);
}
fn test_tone_suppresses_grade()->Bool {
    let prior=[look.swatch(0x314159)];
    let s=look.Plan{..look.empty(),steps:[look.step("saturation",0f64)]};
    return authored.prepareTone(j.text("stipple")).fold(fn(t)=>
        authored.framePalette(palette(),prior,s,t,true,false).fold(fn(a)=>a.grade==prior && a.colorGrade==[],fn(e)=>false) &&
        authored.framePalette(palette(),prior,s,t,true,true).fold(fn(a)=>a.grade==[] && a.tone==t,fn(e)=>false),fn(e)=>false);
}
fn test_settings_errors()->Bool {
    return authored.toneSettings(j.object([]))==Ok(Some(look.stipple())) &&
        authored.toneSettings(j.boolean(false))==Ok(None) &&
        authored.toneSettings(j.object([field("seed",j.number("1.5"))])).fold(fn(x)=>false,fn(e)=>true) &&
        authored.toneSettings(j.object([field("preserveDots",j.number("0"))])).fold(fn(x)=>false,fn(e)=>true) &&
        authored.toneSettings(j.object([field("unknown",j.boolean(false))])).fold(fn(x)=>false,fn(e)=>true);
}
