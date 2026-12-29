module Studio.GeometryRoutesProfileTests;
import "../src/geometry_routes_profile.ink" as t;
import "../src/geometry_routes_sections.ink" as c;
import "../src/geometry_profile.ink" as p;
import "../src/geometry_plans.ink" as plan;
import "../src/geometry_math.ink" as m;
import "../src/js_math.ink" as js;
import "../src/rig.ink" as v;

fn q(x:f64,y:f64)->p.UV {return p.uv(x,y);}
fn box(x:f64,y:f64)->List<p.UV> {return [q(-x,-y),q(x,-y),q(x,y),q(-x,y)];}
fn outline()->List<p.UV> {return box(0.6f64,0.5f64);}
fn start()->p.UV {return q(1f64,0f64);}
fn end()->p.UV {return q(5f64,0f64);}
fn options()->t.Options {
    return t.Options{section:c.deck(0.32f64,0.11f64,0.27f64),minHeight:0f64,maxHeight:4f64,maxGrade:0.5f64,clearance:0.03f64};
}
fn oblique(pt:v.Point)->p.UV {return q(pt.z+0.1f64*pt.y,pt.y-0.5f64*pt.x);}
fn vertical(pt:v.Point)->p.UV {return q(pt.z,pt.y);}
fn profile(input:Result<Option<t.Profile>,String>)->t.Profile {
    return input.fold(fn(x)=>x,fn(err)=>None).fold(fn(x)=>x,fn(u)=>t.Profile{heights:[]});
}
fn closest(f:t.Profile,target:p.UV)->p.UV {
    return t.closest(f,target).fold(fn(x)=>x,fn(err)=>q(js.infinity(),js.infinity()));
}
fn allowed(heights:p.UV)->Bool {
    var ok:Bool=m.abs(heights.y-heights.x)<=2f64+1e-8f64;
    for i in 0..21 {
        let u=f64_from_u32(i)/20f64;
        let y=heights.x+u*(heights.y-heights.x);
        for z in [-0.32f64,0f64,0.32f64] {
            for dy in [-0.11f64,0.27f64] {
                let pt=oblique(v.point(1f64+4f64*u,y+dy,z));
                ok=ok && m.abs(pt.x)<=0.57f64+1e-8f64 && m.abs(pt.y)<=0.47f64+1e-8f64;
            }
        }
    }
    return ok;
}
fn reversed()->t.Profile {
    return profile(t.profileSection(plan.reverse(outline()),end(),start(),options(),fn(pt)=>oblique(pt)));
}
fn test_oblique_chart()->Bool {
    let fitted=profile(t.profileSection(outline(),start(),end(),options(),fn(pt)=>oblique(pt)));
    let near=closest(fitted,q(0f64,0f64));
    let other=closest(reversed(),q(0f64,0f64));
    let corners=[near].concat(fitted.heights);
    return near.y>near.x+1.4f64 && length(fitted.heights)==4 && m.abs(near.x-0.14f64)<1e-10f64 &&
        m.abs(near.y-2.14f64)<1e-10f64 && foldl(corners,true,fn(x)=>fn(ok)=>ok && allowed(x)) &&
        m.abs(other.x-near.y)<1e-8f64 && m.abs(other.y-near.x)<1e-8f64;
}
fn fit(o:t.Options)->Result<Option<t.Profile>,String> {
    return t.profileSection(outline(),start(),end(),o,fn(pt)=>oblique(pt));
}
fn test_chart_limits()->Bool {
    let zero=t.Options{..options(),maxGrade:0f64};
    let result=t.profileSection(outline(),start(),end(),zero,fn(pt)=>oblique(pt));
    return result==Ok(None) && fit(t.Options{..options(),maxGrade:0.25f64})==Ok(None) &&
        fit(t.Options{..options(),section:c.deck(0.7f64,0.11f64,0.27f64)})==Ok(None);
}
fn level(above:f64)->Result<Option<t.Profile>,String> {
    let opts=t.Options{section:c.deck(0.4f64,0.2f64,above),minHeight: -2f64,maxHeight:2f64,maxGrade:0f64,clearance:0.05f64};
    return t.profileSection(box(1f64,1f64),q(0f64,0f64),q(4f64,0f64),opts,fn(pt)=>vertical(pt));
}
fn test_level_section()->Bool {
    let fit0=profile(level(0.8f64));
    let near=closest(fit0,q(1f64,2f64));
    let origin=q(0f64,0f64);
    return length(fit0.heights)==2 && foldl(fit0.heights,true,fn(h)=>fn(ok)=>ok && m.abs(h.x-h.y)<1e-9f64) &&
        m.abs(near.x-0.15f64)<1e-8f64 && m.abs(near.y-0.15f64)<1e-8f64 &&
        t.closest(fit0,origin)==Ok(origin) && level(2f64)==Ok(None);
}
fn rails(a:p.UV,b:p.UV)->Result<Option<t.Profile>,String> {
    let band=c.bands([c.band(-0.53f64,0.53f64,-0.14f64,0.01f64),c.band(0.33f64,0.48f64,0f64,0.67f64)]);
    let opts=t.Options{section:band,minHeight:0.28f64,maxHeight:0.43f64,maxGrade:0.15f64,clearance:0.008f64};
    let arch=[q(-0.8f64,0f64),q(0.8f64,0f64),q(0.8f64,1.4f64),q(-0.8f64,0.63f64)];
    return t.profileSection(arch,a,b,opts,fn(pt)=>vertical(pt));
}
fn test_rail_orientation()->Bool {
    let a=q(-1f64,0f64);
    let b=q(1f64,0f64);
    let open=profile(rails(a,b));
    let target=q(0.3f64,0.4f64);
    return t.closest(open,target)==Ok(target) && length(open.heights)==4 && rails(b,a)==Ok(None);
}
fn invalid(ring:List<p.UV>)->Result<Option<t.Profile>,String> {
    return t.profileSection(ring,start(),end(),options(),fn(pt)=>vertical(pt));
}
fn test_chart_errors()->Bool {
    let bad=t.profileSection(outline(),start(),end(),options(),fn(pt)=>q(js.nan(),pt.y));
    let bent=[q(0f64,0f64),q(2f64,0f64),q(1f64,0.5f64),q(2f64,1f64),q(0f64,1f64)];
    return bad==Err("A profile section chart must return finite planar coordinates") &&
        invalid([start(),end(),start()])==Err("Prism footprints need positive area") &&
        invalid([start(),end(),end(),q(1f64,1f64)])==Err("Prism footprints need distinct successive points") &&
        invalid(bent)==Err("Prism footprints must be convex") &&
        t.closest(profile(level(0.8f64)),q(0f64,js.infinity()))==Err("Profile section heights must be finite");
}
