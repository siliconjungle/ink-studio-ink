module Studio.RenderSplatFieldsTests;
import "../src/render_splat_settings.ink" as s;
import "../src/render_splat_fields.ink" as fx;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as g;
import "render_splat_fixture.ink" as f;

// tests/animated-splat-fields.test.js:26 and :46. Preserve physical slot
// order, since the birth serial determines both identity and placement.
fn visible(data:List<f32>)->List<r.Point> {
    var points:Buffer<r.Point>=Buffer.empty();
    var i:u32=0;
    while i<length(data) limit 16384 {
        if data.at_or(i+3,0.0)>0.0 {
            let p=r.point(f64_from_f32(data.at_or(i,0.0)),f64_from_f32(data.at_or(i+1,0.0)),f64_from_f32(data.at_or(i+2,0.0)));
            points=points.push(p);
        }
        i=i+16;
    }
    return points.freeze();
}
fn period(t:f64)->Result<fx.Frame,String> {
    let p=s.compile(f.raw([f.timed()]))?;
    return fx.frame(p,t);
}
fn occupied(t:f64)->u32 {return period(t).fold(fn(a)=>length(visible(a.data)),fn(e)=>999);}
fn test_finite_birth_window_includes_the_last_birth_and_expires_its_live_tail()->Bool {
    return occupied(1.9f64)==0 && occupied(2.6f64)==3 && occupied(3.6f64)==0;
}
fn gust(q:fx.Travel)->fx.Wind {return fx.Wind{dx:0f64,dz:4f64*(q.time-q.birth)};}
fn wake(t:f64,wind:Bool)->Result<fx.Frame,String> {
    let p=s.compile(f.raw([f.path()]))?;
    if !wind {return fx.frame(p,t);}
    return fx.write(p,0,t,fx.blank(p,true),fn(q)=>gust(q));
}
fn path(t:f64,wind:Bool)->List<r.Point> {
    return wake(t,wind).fold(fn(a)=>visible(a.data),fn(e)=>[r.zero()]);
}
fn test_wake_remembers_the_birth_location_when_flying_without_wind()->Bool {
    return path(1.25f64,false)==[r.point(1f64,0.75f64,0f64),r.point(2f64,0.25f64,0f64)];
}
fn test_the_wake_uses_each_birth_time_for_wind_travel()->Bool {
    return path(1.25f64,true)==[r.point(1f64,0.75f64,1.5f64),r.point(2f64,0.25f64,0.5f64)];
}
fn test_the_last_splat_dies_after_a_non_looping_route_ends()->Bool {
    return length(path(5f64,false))==0;
}
fn ribbon()->Result<fx.Frame,String> {
    let p=s.compile(f.raw([f.ribbon("3")]))?;
    return fx.frame(p,0.9f64);
}
fn depth(rows:List<r.Point>)->Bool {
    var valid:Bool=true;
    var spread:Bool=false;
    for point in rows {
        valid=valid && g.abs(point.x)<=1f64 && point.y>=0f64 && point.y<=2f64 && g.abs(point.z)<=1.5f64;
        spread=spread || g.abs(point.z)>1f64;
    }
    return valid && spread;
}
fn test_ribbon_elevation_is_positive_and_depth_exceeds_one_meter()->Bool {
    return ribbon().fold(fn(a)=>depth(visible(a.data)),fn(e)=>false);
}
