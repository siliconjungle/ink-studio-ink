module Studio.PropsLibraryTest;
import "../src/props_library.ink" as p;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as m;

// ee23e527 kpy-props.js with one custom maker. A non-BMP key takes two
// UTF-16 units in the position seed. The maker samples after size and vary.
fn logProp()->p.Prop {
    return p.Prop{..p.prop("🪵",["wood"]),weight:2.5f64,size:Some(p.span(0.7f64,1.4f64)),
        vary:[p.vary("len",-3f64,5f64),p.vary("cut",1f64,0.3f64)]};
}
fn shed()->p.Library {
    return p.library("shed",[logProp(),p.Prop{..p.prop("lo",[]),weight:0f64},
        p.prop("hi",[]),p.Prop{..p.prop("absent",["gold"]),weight:4f64}]);
}
fn site()->p.Site {return p.site(r.point(-1.243f64,0.52f64,2.04f64),1.23f64,0.91f64);}
fn near(x:f64,y:f64)->Bool {return m.abs(x-y)<1e-13f64;}
fn correct(f:p.Frame)->Bool {
    return f.q==site() && f.s==1.6455419813368934f64 && f.px==0.125f64 &&
        f.unit==0.20569274766711168f64 && p.resolve(f.style,"wood")=="oak" &&
        m.dist(p.at(f,4f64,2f64,-1.5f64),r.point(-0.4944350114091133f64,0.9313854953342233f64,2.5002161996690973f64))<1e-13f64 &&
        p.variation(f,"len")== -2.7371830102056265f64 && p.variation(f,"cut")==0.5287911232095213f64 &&
        p.rnd(f,0)==0.5976898584049195f64 && p.rnd(f,1)==0.40932182944379747f64;
}
fn test_place_keeps_site_and_passes_scaled_frame_and_remaining_stream()->Bool {
    let style=p.Look{px:0.125f64,materials:[p.material("wood","oak")]};
    let one=p.place<Bool>(shed(),"🪵",site(),style,fn(f)=>correct(f));
    return one==Ok(Some(true));
}
fn test_place_distinguishes_missing_role_from_unknown_prop()->Bool {
    let style=p.look(0.1f64,[]);
    let noMaterial=p.place<String>(shed(),"🪵",site(),style,fn(f)=>f.key);
    let unknown=p.place<String>(shed(),"boat",site(),style,fn(f)=>f.key);
    let zero=p.place<String>(shed(),"lo",site(),style,fn(f)=>f.key);
    return noMaterial==Ok(None) && unknown==Err("K.props.place: 'boat' is not in the library 'shed'") &&
        zero==Ok(Some("lo"));
}
fn test_library_uses_key_order_and_last_definition()->Bool {
    let lib=p.library("set",[p.prop("z",[]),p.prop("10",[]),p.prop("02",[]),p.prop("2",[]),
        p.prop("4294967295",[]),p.prop("4294967294",[]),p.Prop{..p.prop("z",["iron"]),weight:2f64}]);
    return lib.keys==["2","10","4294967294","z","02","4294967295"] && lib.name=="set" &&
        lib.props.at_or(3,p.prop("",[])).needs==["iron"] && lib.weights.at_or(3,p.value("",0f64))==p.value("z",2f64) &&
        p.library("empty",[]).props==[];
}
fn test_with_is_immutable_and_only_revives_zero_weight()->Bool {
    let lib=shed();
    let adjusted=p.withWeights(lib,[p.value("extra",0.4f64),p.value("🪵",0f64)]);
    let restricted=p.only(adjusted,["lo","hi","🪵","other"]);
    return lib.keys==["🪵","lo","hi","absent"] && lib.props==restricted.props &&
        lib.weights==[p.value("🪵",2.5f64),p.value("lo",0f64),p.value("hi",1f64),p.value("absent",4f64)] &&
        adjusted.weights==[p.value("🪵",0f64),p.value("lo",0f64),p.value("hi",1f64),p.value("absent",4f64),p.value("extra",0.4f64)] &&
        restricted.weights==[p.value("🪵",1f64),p.value("lo",1f64),p.value("hi",1f64),p.value("absent",0f64)];
}
fn test_place_orders_numeric_variations_and_handles_round_ties_and_zero_seed()->Bool {
    let row=p.Prop{..p.prop("10",[]),vary:[p.vary("z",-1f64,1f64),p.vary("9",10f64,15f64),p.vary("3",5f64,6f64)]};
    let lib=p.library("order",[row]);
    let q=p.site(r.point(-0.5f64/977f64,2.5f64/131f64,-0.5f64/557f64),2f64,0f64);
    let zero=p.site(r.point(0f64,-33f64/131f64,0f64),1f64,0f64);
    let first=p.place<p.Frame>(lib,"10",q,p.look(0f64,[]),fn(f)=>f);
    let second=p.place<f64>(lib,"10",zero,p.look(0f64,[]),fn(f)=>p.rnd(f,0));
    return first.fold(fn(frame)=>frame.fold(fn(f)=>f.unit==0.16f64 && f.px==0.08f64 &&
        near(p.at(f,1f64,0f64,0f64).x,0.15948822927328557f64) &&
        f.values==[p.value("3",5.95615846849978f64),p.value("9",14.713383452035487f64),p.value("z",-0.49037632159888744f64)] &&
        p.rnd(f,0)==0.1629726905375719f64,fn(u)=>false),fn(e)=>false) && second==Ok(Some(0.9810509674716741f64));
}
fn sample()->p.Library {
    return p.library("n",[p.prop("rock",["stone"]),p.Prop{..p.prop("twig",["wood"]),weight:3f64},
        p.Prop{..p.prop("lamp",["gold"]),weight:0f64},p.Prop{..p.prop("boulder",["stone","wood"]),weight:1.2f64}]);
}
fn sites()->List<p.Site> {
    let more=buffer_fill(8,0).freeze().map_indexed(fn(i)=>fn(u)=>
        p.site(r.point(f64_from_u32(i)-4f64,f64_from_u32(rem_or(i,3,0))*0.2f64,1f64),1.23f64,0.91f64));
    return [site()].concat(more);
}
fn test_assign_draws_per_location_with_materials_and_seed()->Bool {
    let style=p.look(0.05f64,["stone","wood"]);
    let qs=sites();
    let a=p.assign<String>(sample(),qs,style,p.defaults(),fn(f)=>f.key);
    let b=p.assign<String>(sample(),qs,style,p.Selection{seed: -2.45f64,weights:[]},fn(f)=>f.key);
    let reverse=p.assign<String>(sample(),[qs.at_or(1,site()),site(),qs.at_or(1,site())],style,p.defaults(),fn(f)=>f.key);
    return a==["boulder","twig","boulder","twig","twig","twig","rock","twig","boulder"] &&
        b==["boulder","twig","rock","twig","twig","twig","twig","twig","boulder"] &&
        reverse==["twig","boulder","twig"];
}
fn test_assign_weights_cannot_supply_missing_materials()->Bool {
    let opts=p.Selection{seed:0f64,weights:[p.value("rock",4f64),p.value("twig",0f64),p.value("lamp",100f64)]};
    let picked=p.assign<String>(sample(),sites(),p.look(0f64,["stone","wood"]),opts,fn(f)=>f.key);
    let stone=p.assign<String>(sample(),sites(),p.look(0f64,["stone"]),p.defaults(),fn(f)=>f.key);
    let none=p.assign<String>(sample(),sites(),p.look(0f64,["gold"]),p.defaults(),fn(f)=>f.key);
    return picked==["boulder","rock","boulder","rock","rock","rock","rock","rock","boulder"] &&
        stone==buffer_fill(9,"rock").freeze() && none==[];
}

// For (0,0,0) the first roll of dice(7919) is exactly the first weight.
fn test_assign_crosses_an_exact_weight_boundary_and_ignores_negative_weights()->Bool {
    let lib=p.library("edge",[p.Prop{..p.prop("never",[]),weight: -3f64},
        p.Prop{..p.prop("first",[]),weight:0.6900994984898716f64},
        p.Prop{..p.prop("second",[]),weight:0.3099005015101284f64}]);
    let q=p.site(r.zero(),1f64,0f64);
    let seen=p.assign<String>(lib,[q],p.look(0f64,[]),p.defaults(),fn(f)=>f.key);
    let more=p.Selection{seed:0f64,weights:[p.value("first",0.6900994984898716f64+1e-12f64)]};
    let next=p.assign<String>(lib,[q],p.look(0f64,[]),more,fn(f)=>f.key);
    return seen==["second"] && next==["first"];
}
