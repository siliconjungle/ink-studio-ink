module Studio.SurfaceLookTest;
import "../src/facing_colors.ink" as f;
import "../src/rig.ink" as r;
import "std:json" as j;
import "../src/surface_look.ink" as s;
fn test_architecture_palette()->Bool {
    return s.packed(j.number("1"),[0x747f93,0xc4b79e])==Some(0xc4b79e) &&
        s.packed(j.text("#C4b79E"),[])==Some(0xc4b79e);
}

fn field(key:String,x:j.Json)->j.Member {return j.Member{key:key,value:x};}
fn num(scalar:String)->j.Json {return j.number(scalar);}
fn palette()->List<u32> {return [0x747f93,0xc4b79e,0x77708e,0x354e68,0xa05645,0x637769,0xbb864c,0x815a43];}
fn roles()->j.Json {
    return j.object([field("wood",j.array([num("7"),num("6"),num("1")]))]);
}
fn aliases()->j.Json {
    return j.object([field("timber",j.text("wood")),field("bright",j.text("wood.highlight"))]);
}
fn layer()->j.Json {
    let views=j.object([field("right",j.text("bright")),field("left",num("0")),field("front",j.text("#66594c")),
        field("back",j.array([num("-0.2"),num("0.8"),num("1.4")]))]);
    let axes=j.object([field("front",j.array([num("3"),num("0"),num("4")]))]);
    return j.object([field("type",j.text("directionalColor")),field("views",views),field("axes",axes),
        field("strength",num("0.72")),field("blendAngle",num("15"))]);
}
fn shift()->j.Json {
    let first=j.object([field("maxAngle",num("45")),field("steps",num("1"))]);
    let last=j.object([field("maxAngle",num("90")),field("steps",num("-1"))]);
    return j.object([field("mode",j.text("shift")),field("bands",j.array([first,last]))]);
}
fn settings()->j.Json {
    return j.object([field("paletteRoles",aliases()),field("layers",j.object([field("paint",layer())])),field("facingColors",shift())]);
}
fn ramp()->Option<j.Json> {
    return Some(j.array([j.text("timber.0"),j.text("timber.midtone"),j.text("bright")]));
}
fn world(spec:j.Json)->s.World {
    let item=s.Surface{settings:spec,facingRamp:ramp()};
    return s.World{count:1,pal:palette(),paletteRoles:roles(),surfaces:[item],
        surfaceData:[1.0,0.0,1.0,0.0,1.0,0.0,0.0,0.0],pix:[1.0],bid:[13]};
}
// The two original app.js callbacks supplied to FacingColors.table.
// Test profile over SlateArchitecture's palette, including the witch hut's stone.
fn matches(t:f.Binding)->Bool {
    let a=t.data;
    return t.rows==1 && t.height==3 && t.posed==[f.Posed{index:0,base:0,slot:Some(1)}] &&
        a.at_or(3,0.0)== -2.0 && a.drop(2048).take(12)==[2.0,3.0,1.0,1.0,1.0,0.0,0.0,0.7071067690849304,-1.0,0.0,0.0,0.0] &&
        a.drop(2084).take(12)==[0.5058823823928833,0.3529411852359772,0.26274511218070984,0.0,
            0.7333333492279053,0.5254902243614197,0.2980392277240753,0.0,0.7686274647712708,0.7176470756530762,0.6196078658103943,0.0] &&
        a.drop(2340).take(24)==[1.0,0.0,0.0,0.2617993950843811,0.0,0.0,1.0,0.7200000286102295,
            0.45490196347236633,0.49803921580314636,0.5764706134796143,1.0,0.7686274647712708,0.7176470756530762,0.6196078658103943,1.0,
            0.4000000059604645,0.3490196168422699,0.2980392277240753,1.0,0.0,0.800000011920929,1.0,1.0];
}
fn test_surface_to_texture()->Bool {
    return s.prepareViewColors(world(settings())).fold(fn(b)=>b.fold(fn(t)=>matches(t),fn(e)=>false),fn(e)=>false);
}
fn test_original_no_signed_views()->Bool {
    let threads=j.object([field("type",j.text("directionalColor")),field("color",j.text("#d9579a"))]);
    let raw=j.object([field("layers",j.object([field("threads",threads)]))]);
    return s.prepareViewColors(world(raw)).fold(fn(b)=>b==None,fn(e)=>false) &&
        s.prepareDirection(raw,palette(),roles()).fold(fn(d)=>d==None,fn(e)=>false) &&
        s.prepareFacing(raw,palette(),roles(),None,false).fold(fn(x)=>x==None,fn(e)=>false);
}
fn test_inherited_ramp()->Bool {
    return s.prepareFacing(settings(),palette(),roles(),ramp(),false).fold(fn(a)=>a.fold(fn(p)=>
        f.shade(p,f.rgb(0x815a43),r.identity().y,r.identity().y)==f.rgb(0xbb864c),fn(e)=>false),fn(e)=>false);
}
fn test_signed_colors()->Bool {
    return s.prepareDirection(settings(),palette(),roles()).fold(fn(a)=>a.fold(fn(d)=>
        d.right==r.identity().x && d.front==r.identity().z &&
        d.colors==[Some(f.rgb(0x747f93)),Some(f.rgb(0xc4b79e)),Some(f.rgb(0x66594c)),Some(r.point(0f64,0.8f64,1f64))],
        fn(e)=>false),fn(e)=>false);
}

fn test_reject_invalid_views_and_roles()->Bool {
    let twice=j.object([field("layers",j.object([field("coat",layer()),field("lining",layer())]))]);
    let unknown=j.object([field("paletteRoles",j.object([field("rim",j.text("wood.03"))]))]);
    let masked=j.object([field("type",j.text("directionalColor")),field("mask",j.text("rain")),
        field("views",j.object([field("front",num("0"))]))]);
    let spec=j.object([field("layers",j.object([field("a",masked)]))]);
    return s.prepareDirection(twice,palette(),roles()).fold(fn(d)=>false,fn(e)=>true) &&
        s.prepareDirection(unknown,palette(),roles()).fold(fn(d)=>false,fn(e)=>true) &&
        s.prepareDirection(spec,palette(),roles()).fold(fn(d)=>false,fn(e)=>true);
}
fn test_missing_ramp_only_at_validation()->Bool {
    let spec=j.object([field("facingColors",shift())]);
    return s.prepareFacing(spec,palette(),roles(),None,true).fold(fn(a)=>a!=None,fn(e)=>false) &&
        s.prepareFacing(spec,palette(),roles(),None,false).fold(fn(a)=>false,fn(e)=>true) &&
        s.prepareFacing(spec,palette(),roles(),Some(j.array([])),true).fold(fn(a)=>false,fn(e)=>true);
}
fn test_alias_literal_and_role_precedence()->Bool {
    let local=j.object([field("chalk",j.text("#c4b79E")),field("wood.shadow",num("3"))]);
    let first=j.object([field("maxAngle",num("30")),field("color",j.text("wood.shadow"))]);
    let next=j.object([field("maxAngle",num("75")),field("color",j.text("chalk"))]);
    let last=j.object([field("maxAngle",num("90")),field("color",j.null())]);
    let spec=j.object([field("paletteRoles",local),field("facingColors",j.object([field("bands",j.array([first,next,last]))]))]);
    return s.prepareFacing(spec,palette(),roles(),None,false).fold(fn(a)=>a.fold(fn(p)=>
        f.shade(p,r.zero(),r.identity().x,r.identity().x)==f.rgb(0x354e68) &&
        f.shade(p,r.zero(),r.identity().x,r.point(1f64,0f64,1f64))==f.rgb(0xc4b79e) &&
        f.shade(p,r.zero(),r.identity().x,r.identity().z)==r.zero(),fn(e)=>false),fn(e)=>false);
}
fn test_missing_surface_buffer_skips_unresolved_profile()->Bool {
    let data=s.World{..world(settings()),surfaceData:[],pal:[],paletteRoles:j.null()};
    return s.prepareViewColors(data).fold(fn(b)=>b==None,fn(e)=>false);
}

// Object.entries in FacingColors.prepareDirection also enumerates arrays.
// A disabled layer is skipped, but a second active layer must be rejected.
fn test_ordered_direction_layers()->Bool {
    let off=j.object([field("type",j.text("directionalColor")),field("views",j.boolean(false))]);
    let one=j.object([field("paletteRoles",aliases()),field("layers",j.array([off,layer()]))]);
    let two=j.object([field("paletteRoles",aliases()),field("layers",j.array([layer(),layer()]))]);
    return s.prepareDirection(one,palette(),roles())==s.prepareDirection(settings(),palette(),roles()) &&
        s.prepareViewColors(world(one)).fold(fn(b)=>b.fold(fn(t)=>t.height==3 && t.data.at_or(2051,0.0)==1.0,fn(e)=>false),fn(e)=>false) &&
        s.prepareDirection(two,palette(),roles()).fold(fn(d)=>false,fn(e)=>true);
}
