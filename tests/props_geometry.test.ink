module Studio.PropsGeometryTest;
import "../src/props_geometry.ink" as g;
import "../src/props_library.ink" as p;
import "../src/props_starter.ink" as s;
import "../src/rig.ink" as r;
import "../src/js_math.ink" as m;
import "../src/geometry_sdf.ink" as sdf;

// ee23e527 makeSculpt.takeSolids captured every maker at this same site.
fn site()->p.Site {return p.site(r.point(-0.84f64,0.12f64,1.325f64),1.25f64,0.63f64);}
fn materials()->p.Look {
    let roles=["stone","leaf","moss","bloom","cap","stem","bark","wood","iron","planks","cloth","clay","litter"];
    return p.Look{px:0.05f64,materials:roles.map(fn(k)=>p.material(k,string_concat("T",k)))};
}
fn build(key:String)->List<s.Built> {
    return s.place(key,site(),materials()).fold(fn(v)=>v.fold(fn(row)=>[row],fn(u)=>[]),fn(e)=>[]);
}
fn shapes(key:String)->List<g.Solid> {return g.solids(build(key));}
fn part(rows:List<g.Solid>,i:u32)->g.Solid {
    return rows.at_or(i,g.native(sdf.box(r.zero(),None,r.identity().x,0f64),"",0f64));
}
fn near(a:f64,b:f64)->Bool {return m.abs(a-b)<1e-12f64;}
fn offset(solid:g.Solid)->r.Point {return r.add(solid.center,r.point(0.09f64,-0.035f64,0.07f64));}
fn test_bucket_profile_hoops_and_lid_expand_in_sculpt_order()->Bool {
    let solids=g.solids(build("bucket"));
    let body=part(solids,0);
    let lid=part(solids,3);
    return solids.map(fn(v)=>v.mat)==["Twood","Tiron","Tiron","Twood"] &&
        near(body.bound,0.22543360996089293f64) && near(body.res,0.035f64) && near(lid.center.y,0.4325f64) &&
        near(g.distance(body,offset(body)),-0.037670922201369465f64) && near(g.distance(body,site().p),0f64) &&
        near(g.distance(lid,lid.center),-0.025f64) && near(g.distance(lid,offset(lid)),0.01f64);
}
fn test_crate_expands_to_a_core_four_posts_and_eight_rails()->Bool {
    let rows=g.solids(build("crate"));
    let core=part(rows,0);
    let last=part(rows,12);
    return length(rows)==13 && core.mat=="Tplanks" && foldl(rows.drop(1),true,fn(v)=>fn(ok)=>ok && v.mat=="Twood") &&
        near(core.bound,0.4377325851072342f64) && near(g.distance(core,site().p),0.021f64) &&
        near(last.center.x,-1.0887985399761237f64) && near(last.center.y,0.589530737735331f64) &&
        near(g.distance(last,last.center),-0.035f64) && near(g.surface(rows,last.center),-0.035f64);
}
fn test_native_tube_and_ellipsoid_retain_distinct_tapers_and_bounds()->Bool {
    let rows=shapes("mushroom");
    let tube=part(rows,0);
    let cap=part(rows,1);
    return length(rows)==2 && near(tube.bound,0.18572016793235868f64) && near(g.distance(tube,site().p),-0.05f64) &&
        near(g.distance(tube,offset(tube)),0.06332435196966113f64) && near(g.distance(cap,offset(cap)),-0.002274643597495025f64) &&
        near(g.surface(rows,cap.center),-0.07039008531835862f64) && g.surface([],r.zero())==1e9f64;
}
fn test_stump_and_pot_fields_keep_their_own_radial_profiles()->Bool {
    let pot=part(shapes("pot"),0);
    let bark=part(shapes("stump"),0);
    return near(pot.bound,0.2587530193060556f64) && near(g.distance(pot,offset(pot)),-0.0728597473068263f64) &&
        near(g.distance(pot,site().p),0f64) && near(bark.bound,0.3402889487205821f64) &&
        near(g.distance(bark,offset(bark)),-0.1305491242931096f64) && near(g.distance(bark,site().p),0f64);
}
fn test_stone_and_tuft_have_material_specific_reach_and_true_fields()->Bool {
    let rock=part(shapes("pebble"),0);
    let canopy=shapes("tuft");
    let lobe=part(canopy,1);
    return length(canopy)==2 && rock.mat=="Tstone" && near(rock.bound,0.1923496807264164f64) &&
        near(rock.reach,0.057704904217924916f64) && near(g.distance(rock,rock.center),-0.0853157370259292f64) &&
        lobe.mat=="Tleaf" && near(lobe.bound,0.18556789532177728f64) && near(lobe.reach,0.15f64) &&
        near(g.distance(lobe,lobe.center),-0.08632003021144752f64) && near(g.distance(lobe,offset(lobe)),0.03127873713972578f64);
}
