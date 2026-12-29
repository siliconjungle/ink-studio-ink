module Studio.GeometryRoutesBands;
import "js_math.ink" as js;
import "portcurve_bands.ink" as kernel;

// p9c-route-height-bands. Reachability runs backwards, then a forward
// pass selects the nearest preferred height still able to reach the end.
record Band {at:f64,min:f64,max:f64,preferred:Option<f64>,keep:Bool,}
record Fit {indices:List<u32>,elevations:List<f64>,}
pub fn band(at:f64,low:f64,high:f64)->Band {
    return Band{at:at,min:low,max:high,preferred:None,keep:false};
}
fn valid(points:List<Band>)->Bool {
    var prior:f64= -js.infinity();
    var ok:Bool=true;
    for s in points {
        ok=ok && s.at>prior && is_finite(s.at) && is_finite(s.min) && is_finite(s.max) &&
            s.preferred.fold(fn(y)=>is_finite(y),fn(e)=>true);
        prior=s.at;
    }
    return ok;
}
fn station(row:Band)->kernel.Station {
    return kernel.Station{at:row.at,min:row.min,max:row.max,preferred:row.preferred.fold(fn(y)=>y,fn(e)=>row.min),keep:row.keep};
}
pub fn fitHeightBands(points:List<Band>,maxGrade:f64,maxPoints:u32)->Result<Option<Fit>,String> {
    if length(points)<2 || length(points)>4096 || !is_finite(maxGrade) || maxGrade<0f64 || maxPoints<2 || maxPoints>4096 {
        return Err("Route height bands need bounded stations, grade and point budget");
    }
    if !valid(points) {return Err("Route height bands need increasing finite stations and valid targets");}
    let result=kernel.fit(points.map(fn(row)=>station(row)),maxGrade,maxPoints);
    if !result.valid {return Ok(None);}
    return Ok(Some(Fit{indices:result.indices,elevations:result.elevations}));
}
