module Studio.GeometryRoutesHeightsTests;
import "../src/geometry_routes_heights.ink" as t;
import "../src/geometry_routes_sections.ink" as c;
import "../src/geometry_routes_bands.ink" as fit;
import "../src/geometry_routes_sweep.ink" as sweep;
import "../src/geometry_profile.ink" as p;
import "../src/geometry_plans.ink" as plan;
import "../src/geometry_math.ink" as m;
import "../src/js_math.ink" as js;
import "../src/rig.ink" as v;

fn path()->List<p.UV> {return [p.uv(-1f64,0f64),p.uv(0f64,0f64),p.uv(0f64,1f64)];}
fn deck()->c.Band {return c.band(-0.4f64,0.4f64,-0.12f64,0.04f64);}
fn inside()->c.Band {return c.band(0.3f64,0.4f64,0f64,0.64f64);}
fn outside()->c.Band {return c.band(-0.4f64,-0.3f64,0f64,0.64f64);}
fn section()->c.Section {return c.bands([deck(),inside()]);}
fn spec(s:c.Section)->t.Options {return t.Options{..t.defaults(s,0.2f64,0.65f64),spacing:0.045f64};}
fn ground(x:f64,z:f64)->f64 {return 0.2f64+js.max(0f64,0.24f64-js.hypot(x,z)*0.42f64);}
fn ceiling(x:f64,z:f64)->f64 {return if js.hypot(x-0.24f64,z+0.24f64)<0.15f64 {0.76f64} else {1.28f64};}
fn free(x:f64,z:f64,low:f64,high:f64)->Option<c.Range> {
    return Some(c.range(ground(x,z)-low,ceiling(x,z)-high));
}
fn unwrap(result:Result<t.Outcome,String>)->t.Outcome {
    return result.fold(fn(x)=>x,fn(err)=>t.Outcome{status:"invalid",samples:0,stations:[]});
}
fn check(rows:List<p.UV>,o:t.Options)->t.Outcome {
    return unwrap(t.sectionHeightBands(rows,o,fn(x,z,low,high)=>free(x,z,low,high)));
}
fn at(rows:List<t.Station>,i:u32)->t.Station {
    return rows.at_or(i,t.Station{point:p.uv(0f64,0f64),band:fit.band(0f64,0f64,0f64)});
}
fn test_keep_bends()->Bool {
    let result=t.sectionHeightBands(path(),spec(section()),fn(x,z,low,high)=>free(x,z,low,high));
    let fit0=unwrap(result);
    let retained=fit0.stations.filter(fn(q)=>q.band.keep).map(fn(q)=>q.point);
    let bend=at(fit0.stations,23).band;
    return retained==path() && fit0.status=="ok" && fit0.samples==1480 && length(fit0.stations)==47 &&
        bend.at==1f64 && bend.min>0.54f64 && m.abs(bend.min-0.56f64)<1e-12f64 && bend.max==0.64f64;
}
fn place(row:t.Station,y:f64)->v.Point {return v.point(row.point.x,y,row.point.y);}
fn clearance(pt:v.Point)->f64 {return js.min(pt.y-ground(pt.x,pt.z)+0.015f64,ceiling(pt.x,pt.z)-pt.y);}
fn profile(result:Result<Option<fit.Fit>,String>)->fit.Fit {
    return result.fold(fn(x)=>x,fn(err)=>None).fold(fn(x)=>x,fn(u)=>fit.Fit{indices:[],elevations:[]});
}
fn test_clear_fitted_profile()->Bool {
    let stations=check(path(),spec(section())).stations;
    let line=profile(fit.fitHeightBands(stations.map(fn(q)=>q.band),0.65f64,12));
    let points=line.indices.map_indexed(fn(i)=>fn(id)=>place(at(stations,id),line.elevations.at_or(i,0f64)));
    let o=sweep.Options{..sweep.defaults(section()),spacing:0.045f64,maxSamples:24000};
    let result=sweep.sweepPath(points,o,fn(pt)=>clearance(pt));
    return result.map(fn(x)=>x.status)==Ok("ok") && result.map(fn(x)=>x.samples)==Ok(10348) &&
        line.indices==[0,23,46] && line.elevations==[0.32f64,0.56f64,0.32f64];
}
fn test_rail_side()->Bool {
    let spec0=spec(c.bands([deck(),inside(),outside()]));
    let both=unwrap(t.sectionHeightBands(path(),spec0,fn(x,z,low,high)=>free(x,z,low,high)));
    let reversed=plan.reverse(path());
    let clear=check(reversed,spec(c.bands([deck(),outside()])));
    let blocked=check(reversed,spec(section()));
    return both.status=="blocked" && both.samples==1067 && both.stations==[] &&
        clear.status=="ok" && clear.samples==1480 && blocked.status=="blocked" && blocked.samples==891;
}
fn test_height_budgets()->Bool {
    let o=spec(section());
    let low=t.Options{..o,maxSamples:10};
    let limited=unwrap(t.sectionHeightBands(path(),low,fn(x,z,l,h)=>free(x,z,l,h)));
    let stations=check(path(),t.Options{..o,maxStations:10});
    let exact=check(path(),t.Options{..o,maxStations:47,maxSamples:1480});
    return limited==t.Outcome{status:"budget",samples:10,stations:[]} &&
        stations==t.Outcome{status:"budget",samples:0,stations:[]} && exact.status=="ok" && exact.samples==1480;
}
fn test_round_join()->Bool {
    let o=spec(c.deck(0.1f64,0.01f64,0.15f64));
    let result=unwrap(t.sectionHeightBands(path(),o,fn(x,z,low,high)=>free(x,z,low,high)));
    return result.status=="ok" && result.samples==318 && at(result.stations,23).band.min==0.45f64;
}
fn noRange(path0:List<p.UV>,o:t.Options)->Result<t.Outcome,String> {
    return t.sectionHeightBands(path0,o,fn(x,z,l,h)=>None);
}
fn test_invalid_clearance()->Bool {
    let o=spec(section());
    let invalid=t.sectionHeightBands(path(),o,fn(x,z,l,h)=>Some(c.range(0f64,js.nan())));
    return invalid==Err("Section clearance must return a center height interval or null") &&
        noRange([p.uv(1f64,2f64),p.uv(1f64,2f64)],o)==Err("Section height bands need nonzero horizontal spans") &&
        noRange(path(),t.Options{..o,maxStations:1}).fold(fn(ok)=>false,fn(err)=>true);
}
fn test_no_height_constraint()->Bool {
    let o=t.defaults(c.deck(0f64,0f64,0f64),-1f64,1f64);
    let result=unwrap(t.sectionHeightBands(path(),o,fn(x,z,l,h)=>None));
    return result.status=="ok" && result.samples==20 && length(result.stations)==19 &&
        foldl(result.stations,true,fn(q)=>fn(ok)=>ok && q.band.min== -1f64 && q.band.max==1f64);
}
