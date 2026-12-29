module Studio.GeometryRoutesBandsTests;
import "../src/geometry_routes_bands.ink" as b;
import "../src/js_math.ink" as js;

fn targets()->List<b.Band> {
    return [b.band(0f64,0.3f64,0.3f64),b.Band{..b.band(1f64,0f64,1.4f64),preferred:Some(0.3f64)},
        b.Band{..b.band(2f64,1.05f64,1.4f64),keep:true},b.Band{..b.band(2.8f64,0.35f64,1.4f64),preferred:Some(0.4f64)},
        b.band(4f64,0.3f64,0.3f64)];
}
fn test_grade_fit()->Bool {
    let samples=targets();
    let fit=b.fitHeightBands(samples,0.65f64,5);
    let expected=b.Fit{indices:[0,2,4],elevations:[0.3f64,1.05f64,0.3f64]};
    return b.fitHeightBands(samples,0.35f64,256)==Ok(None) && b.fitHeightBands(samples,0.65f64,2)==Ok(None) &&
        fit==Ok(Some(expected));
}
fn test_level_and_invalid()->Bool {
    let first=b.Band{..b.band(0f64,0.5f64,2f64),preferred:Some(1f64)};
    let second=b.band(1f64,0.8f64,0.9f64);
    let level=b.Fit{indices:[0,1],elevations:[0.9f64,0.9f64]};
    let bad=b.Band{..first,preferred:Some(js.infinity())};
    return b.fitHeightBands([first,second],0f64,256)==Ok(Some(level)) &&
        b.fitHeightBands([second,first],1f64,256).fold(fn(ok)=>false,fn(err)=>true) &&
        b.fitHeightBands([bad,second],1f64,256).fold(fn(ok)=>false,fn(err)=>true);
}
fn test_mandatory_and_infeasible()->Bool {
    let a=b.band(0f64,0f64,1f64);
    let c=b.band(2f64,0f64,1f64);
    let mid=b.Band{..b.band(1f64,0f64,1f64),keep:true};
    return b.fitHeightBands([a,mid,c],1f64,2)==Ok(None) &&
        b.fitHeightBands([a,b.Band{..mid,keep:false},c],1f64,2)==Ok(Some(b.Fit{indices:[0,2],elevations:[0f64,0f64]})) &&
        b.fitHeightBands([a,b.band(1f64,1f64,0f64)],1f64,256)==Ok(None) &&
        b.fitHeightBands([a,c],-1f64,256).fold(fn(ok)=>false,fn(err)=>true);
}
