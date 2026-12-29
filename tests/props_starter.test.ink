module Studio.PropsStarterTest;
import "../src/props_library.ink" as p;
import "../src/props_starter.ink" as s;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as g;

// Calls recorded at the sculpt boundary of kpy-props.js ee23e527.
// Physical units include the size draw. Resolutions use the scene pixel.
fn sample()->p.Site {return p.site(r.point(-0.84f64,0.12f64,1.325f64),1.25f64,0.63f64);}
fn all()->p.Look {
    let roles=["stone","leaf","moss","bloom","cap","stem","bark","wood","iron","planks","cloth","clay","litter"];
    return p.Look{px:0.05f64,materials:roles.map(fn(k)=>p.material(k,string_concat("T",k)))};
}
fn frame(key:String)->p.Frame {
    let fallback=p.frame(p.prop("",[]),sample(),p.look(0f64,[]));
    let f=p.place<p.Frame>(s.starter(),key,sample(),all(),fn(v)=>v);
    return f.fold(fn(a)=>a.fold(fn(v)=>v,fn(u)=>fallback),fn(e)=>fallback);
}
fn part(items:List<s.Part>,i:u32)->s.Part {
    return items.at_or(i,s.Part{at:r.zero(),shape:s.Shape.Ball(r.zero()),mat:"",res:0f64});
}
fn near(a:f64,b:f64)->Bool {return g.abs(a-b)<1e-13f64;}
fn point(a:r.Point,x:f64,y:f64,z:f64)->Bool {return g.dist(a,r.point(x,y,z))<1e-13f64;}
fn tube(row:s.Part)->s.Tube {
    let none=s.Tube{end:r.zero(),base:0f64,tip:0f64};
    return match row.shape {
        s.Shape.Tube(t)=>t,s.Shape.Facet(t)=>none,s.Shape.Canopy(t)=>none,s.Shape.Ball(t)=>none,
        s.Shape.Lathe(t)=>none,s.Shape.Barrel(t)=>none,s.Shape.Crate(t)=>none,
    };
}
fn lathe(row:s.Part)->s.Lathe {
    let none=s.Lathe{h:0f64,profile:s.Profile.Flat(0f64),maxRadius:None};
    return match row.shape {
        s.Shape.Lathe(t)=>t,s.Shape.Facet(t)=>none,s.Shape.Canopy(t)=>none,s.Shape.Ball(t)=>none,
        s.Shape.Tube(t)=>none,s.Shape.Barrel(t)=>none,s.Shape.Crate(t)=>none,
    };
}
fn test_starter_only_and_weighted_copy_choose_eligible_makers()->Bool {
    let lib=s.starter();
    let subset=p.only(lib,["tuft","twig","pebble"]);
    let weighted=p.withWeights(lib,[p.value("tuft",0f64),p.value("twig",0f64),p.value("stones",0f64)]);
    let qs=buffer_fill(6,0).freeze().map_indexed(fn(i)=>fn(u)=>p.site(r.point(f64_from_u32(i)*0.37f64,0f64,-0.2f64),1f64,0f64));
    let style=p.look(0.05f64,["stone","leaf","wood"]);
    let o=p.Selection{seed:42f64,weights:[]};
    let mixed=s.assign(subset,qs,style,o);
    let rocks=s.assign(weighted,qs,style,o);
    return lib.name=="starter" && lib.keys==["pebble","stones","mushroom","mushrooms","tuft","flowers",
        "twig","litter","log","stump","bucket","crate","sack","pot"] &&
        mixed.map(fn(b)=>b.key)==["tuft","tuft","tuft","tuft","tuft","pebble"] &&
        mixed.map(fn(b)=>b.q)==qs && rocks.map(fn(b)=>b.key)==buffer_fill(6,"pebble").freeze() &&
        foldl(rocks,true,fn(b)=>fn(ok)=>ok && length(b.parts)==1);
}
fn test_stones_keep_independent_seeds_and_moss_top()->Bool {
    let small=s.pebble(frame("pebble"));
    let rock=part(small,0);
    let group=s.stones(frame("stones"));
    let last=part(group,2);
    let fewer=s.place("stones",p.site(r.zero(),1f64,0f64),p.look(0.05f64,["stone"]));
    let single=s.Facet{size:r.point(0.160291400605347f64,0.09350331701978574f64,0.1335761671711225f64),
        faces:6,seed:429,top:"",tilt:0.15f64,edge:0f64};
    let outer=s.Facet{size:r.point(0.13124999999999998f64,0.0875f64,0.11374999999999999f64),
        faces:7,seed:586,top:"Tmoss",tilt:0.2f64,edge:1f64};
    return length(small)==1 && rock.mat=="Tstone" && near(rock.res,0.035f64) && rock.shape==s.Shape.Facet(single) &&
        point(rock.at,-0.84f64,0.16007285015133674f64,1.325f64) &&
        length(group)==3 && point(last.at,-0.9756109106276577f64,0.155f64,1.5338833673006114f64) &&
        last.shape==s.Shape.Facet(outer) &&
        fewer.fold(fn(row)=>row.fold(fn(b)=>length(b.parts)==2,fn(u)=>false),fn(e)=>false);
}
fn test_cap_meets_leaning_stem_in_single_and_mixed_heights()->Bool {
    let solo=s.mushroom(frame("mushroom"));
    let cluster=s.mushrooms(frame("mushrooms"));
    let stem=tube(part(solo,0));
    let cap=part(solo,1);
    let last=part(cluster,5);
    return length(solo)==2 && length(cluster)==6 && part(solo,0).at==sample().p && part(solo,0).mat=="Tstem" &&
        stem.base==0.05f64 && stem.tip==0.04375f64 && cap.at==stem.end && cap.res==0.03f64 && cap.mat=="Tcap" &&
        point(cap.at,-0.8558449403559611f64,0.39073109737830236f64,1.313447220602524f64) &&
        cap.shape==s.Shape.Ball(r.point(0.13536554868915118f64,0.07039008531835862f64,0.13536554868915118f64)) &&
        point(part(cluster,2).at,-0.9220229583035053f64,0.12f64,1.5299083113169292f64) &&
        tube(part(cluster,4)).end==last.at && point(last.at,-1.0136267352729125f64,0.3762985776748974f64,1.2679371654167295f64);
}
fn test_tuft_and_flowers_keep_lobe_settings_and_offset_bloom()->Bool {
    let low=part(s.tuft(frame("tuft")),0);
    let pair=s.flowers(frame("flowers"));
    let bloom=part(pair,1);
    let tuft=s.Canopy{size:r.point(0.185565429784474f64,0.15701690212532415f64,0.185565429784474f64),
        lobes:2,cluster:3f64,bump:1f64,seed:631};
    let high=s.Canopy{..tuft,size:r.point(0.1125f64,0.06875f64,0.1125f64),cluster:2f64,seed:271};
    return low.shape==s.Shape.Canopy(tuft) && low.mat=="Tleaf" && low.at.y==0.23419411063659937f64 &&
        length(pair)==2 && part(pair,0).mat=="Tleaf" && bloom.mat=="Tbloom" && bloom.shape==s.Shape.Canopy(high) &&
        point(bloom.at,-0.824427587386851f64,0.345f64,1.3672936161306388f64) &&
        s.place("flowers",sample(),p.look(0.05f64,["leaf"]))==Ok(None);
}
fn test_twig_rotates_two_tapers_and_litter_spreads_three_leaves()->Bool {
    let twig=s.twig(frame("twig"));
    let base=part(twig,0);
    let fork=tube(part(twig,1));
    let leaves=s.litter(frame("litter"));
    let top=part(leaves,2);
    return length(twig)==2 && base.mat=="Twood" && base.res==0.025f64 &&
        point(base.at,-1.0605796128501321f64,0.1575f64,1.164172155300698f64) &&
        point(tube(base).end,-0.6291371420251526f64,0.1575f64,1.4991546292032991f64) &&
        fork.base==0.03125f64 && fork.tip==0.028125f64 && point(fork.end,-0.7997061007184003f64,0.1575f64,1.5477510049933547f64) &&
        length(leaves)==3 && part(leaves,0).at.x==sample().p.x && top.mat=="Tlitter" &&
        top.shape==s.Shape.Ball(r.point(0.19246068806751282f64,0.04375f64,0.1496916462747322f64)) &&
        point(top.at,-0.8177690187172829f64,0.1325f64,1.3410774561637222f64);
}
fn test_log_and_stump_use_optional_cut_wood_and_moss()->Bool {
    let log=s.log(frame("log"));
    let stump=s.stump(frame("stump"));
    let plain=p.look(0.05f64,["bark"]);
    let bare=s.log(p.Frame{..frame("log"),style:plain});
    let bark=s.stump(p.Frame{..frame("stump"),style:plain});
    let turned=lathe(part(stump,0));
    return log.map(fn(v)=>v.mat)==["Tbark","Twood","Tmoss"] && length(bare)==1 &&
        tube(part(log,0)).end==part(log,1).at && near(tube(part(log,0)).base,0.15336722482461485f64) &&
        point(part(log,2).at,-0.9579371782625691f64,0.38072428220184523f64,1.2390102662036429f64) &&
        length(stump)==5 && length(bark)==4 && near(turned.h,0.34799756662687287f64) &&
        near(s.radius(turned.profile,0f64),0.29243972374970323f64) && near(s.radius(turned.profile,1f64),0.25429541195626365f64) &&
        near(s.radius(lathe(part(stump,1)).profile,0.5f64),0.22377996252151205f64) &&
        point(tube(part(stump,4)).end,-0.6397880901544662f64,0.12f64,0.9665830271396985f64);
}
fn test_bucket_requires_iron_and_crate_can_fall_back_to_wood()->Bool {
    let style=p.look(0.05f64,["wood"]);
    let bucket=part(s.bucket(frame("bucket")),0);
    let crate=part(s.crate(frame("crate")),0);
    let bare=part(s.crate(p.Frame{..frame("crate"),style:style}),0);
    let boards=s.Crate{size:r.point(0.28379853997612375f64,0.25226536886766554f64,0.28379853997612375f64),edge:"Twood"};
    return s.place("bucket",sample(),style)==Ok(None) && bucket.mat=="Twood" && bucket.at==sample().p &&
        bucket.shape==s.Shape.Barrel(s.Barrel{h:0.3125f64,radius:0.1625f64,hoop:"Tiron"}) &&
        crate.mat=="Tplanks" && crate.at==bucket.at && crate.shape==s.Shape.Crate(boards) &&
        bare.mat=="wood" && bare.shape==s.Shape.Crate(s.Crate{..boards,edge:"wood"});
}
fn test_sack_tie_and_pot_lip_at_profile_threshold()->Bool {
    let sack=s.sack(frame("sack"));
    let tie=tube(part(sack,1));
    let bowl=part(s.pot(frame("pot")),0);
    let pot=lathe(bowl);
    return length(sack)==2 && part(sack,0).shape==s.Shape.Ball(r.point(0.1875f64,0.175f64,0.1625f64)) &&
        tie.base==0.05625f64 && tie.tip==0.075f64 && point(tie.end,-0.8298996561460981f64,0.495f64,1.3323643094742783f64) &&
        bowl.mat=="Tclay" && pot.h==0.3125f64 && pot.maxRadius==Some(0.20625f64) &&
        near(s.radius(pot.profile,0.5f64),0.20400505603231123f64) && near(s.radius(pot.profile,0.85f64),0.1307384426069073f64) &&
        near(s.radius(pot.profile,0.9f64),0.1f64) && near(s.radius(pot.profile,1f64),0.1f64);
}
