module Studio.PropsSamplesTest;
import "../src/props_samples.ink" as samples;
import "../src/props_geometry.ink" as geo;
import "../src/props_starter.ink" as s;
import "../src/props_library.ink" as p;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as m;
import "../src/geometry_sdf.ink" as sdf;

// Counts and endpoints from the pinned makeSculpt.takeSolids sample(f)
// callbacks. Keep primitive order so a mismatch cannot hide in a total.
fn shapes(key:String)->List<geo.Solid> {
    let q=p.site(r.point(-0.84f64,0.12f64,1.325f64),1.25f64,0.63f64);
    let style=p.look(0.05f64,["stone","leaf","moss","bloom","cap","stem","bark","wood","iron","planks","cloth","clay","litter"]);
    let items=s.place(key,q,style).fold(fn(v)=>v.fold(fn(b)=>[b],fn(u)=>[]),fn(e)=>[]);
    return geo.solids(items);
}
fn get(key:String,i:u32)->geo.Solid {
    return shapes(key).at_or(i,geo.native(sdf.ball(r.zero(),None,r.identity().x),"",0f64));
}
fn counts(key:String)->List<u32> {return shapes(key).map(fn(obj)=>length(samples.samples(obj)));}
fn point(items:List<r.Point>,i:u32,x:f64,y:f64,z:f64)->Bool {
    return m.dist(items.at_or(i,r.zero()),r.point(x,y,z))<1e-12f64;
}
fn test_face_grid_is_clipped_and_visits_inclusive_edges_in_order()->Bool {
    let rock=get("pebble",0);
    let dots=samples.samples(rock);
    return length(dots)==622 &&
        point(dots,0,-0.7056010594094679f64,0.2564856603432692f64,1.462971504963437f64) &&
        point(dots,621,-0.6525241414944255f64,0.07033334205977525f64,1.2541394280464873f64) &&
        samples.candidates(rock,0f64)==[] && samples.candidates(rock,-0.1f64)==[] &&
        length(samples.candidates(rock,rock.res*2f64))<622;
}
fn test_leaf_candidates_start_on_the_ellipsoid_and_preserve_lobe_order()->Bool {
    let leaf=get("tuft",1);
    let dots=samples.samples(leaf);
    return length(dots)==50 && point(dots,0,-0.7433939523421238f64,0.2587340762724282f64,1.3629001392705715f64) &&
        point(dots,49,-0.7639969622352165f64,0.13386776576073095f64,1.346251905449429f64) &&
        counts("flowers")==[103,44,34,18];
}
fn test_profile_rows_include_both_caps_and_use_the_turned_radius()->Bool {
    let pot=get("pot",0);
    let dots=samples.samples(pot);
    return length(dots)==590 && point(dots,0,-0.7045454026383594f64,0.13116071428571427f64,1.325f64) &&
        point(dots,589,-0.8275f64,0.4325f64,1.3033493649053889f64) &&
        counts("bucket")==[442,424,424,206] && counts("stump")==[1037,450,192,192,192];
}
fn test_native_sculpt_samples_keep_the_tapers_caps_and_frame_pieces()->Bool {
    let dots=samples.samples(get("twig",0));
    return length(dots)==251 && point(dots,0,-1.0736847772357352f64,0.1575f64,1.2012933199894382f64) &&
        point(dots,250,-0.6295878268034164f64,0.1278125f64,1.5089020251109577f64) &&
        counts("mushroom")==[166,234] && counts("mushrooms")==[186,395,145,148,155,210] &&
        counts("crate")==[1230,120,120,120,120,136,136,136,136,136,136,136,136];
}
fn test_remaining_groups_preserve_all_draw_counts()->Bool {
    return counts("stones")==[1042,484,490] && counts("litter")==[301,301,301] &&
        counts("log")==[1201,504,297] && counts("sack")==[556,246] &&
        counts("twig")==[251,100] && counts("tuft")==[109,50];
}
