module Studio.ShadeMixture;

import "rig.ink" as r;
import "shade_paint.ink" as paint;
import "shade_spectrum.ink" as spectrum;

// Ramps and tables only need RGB. Gather the up-to-four pigment columns
// by wavelength once, then project without allocating three new 36-band
// arrays or rebuilding a paint record for each grid point.
record Columns {a:f64,b:f64,c:f64,d:f64,}
record Band {absorption:Columns,scattering:Columns,response:r.Point,}
fn columns(samples:List<List<f64>>,i:u32)->Columns {
    return Columns{a:samples.at_or(0,[]).at_or(i,0f64),b:samples.at_or(1,[]).at_or(i,0f64),
        c:samples.at_or(2,[]).at_or(i,0f64),d:samples.at_or(3,[]).at_or(i,0f64)};
}
pub fn bands(o:spectrum.Observer,paints:List<paint.Paint>)->List<Band> {
    let a=paints.map(fn(p)=>p.absorption);
    let s=paints.map(fn(p)=>p.scattering);
    return o.response.map_indexed(fn(i)=>fn(rgb)=>Band{absorption:columns(a,i),scattering:columns(s,i),response:rgb});
}
fn dot(x:Columns,w:Columns)->f64 {return x.a*w.a+x.b*w.b+x.c*w.c+x.d*w.d;}
pub fn project(rows:List<Band>,weights:List<f64>)->Result<List<f64>,String> {
    let mass=paint.normalized(weights)?;
    let w=Columns{a:mass.at_or(0,0f64),b:mass.at_or(1,0f64),c:mass.at_or(2,0f64),d:mass.at_or(3,0f64)};
    var red:f64=0f64;
    var green:f64=0f64;
    var blue:f64=0f64;
    var valid:Bool=true;
    for row in rows {
        let k=dot(row.absorption,w);
        let s=dot(row.scattering,w);
        valid=valid && paint.extinction(k,s);
        let v=spectrum.reflect(k,s);
        red=red+v*row.response.x;
        green=green+v*row.response.y;
        blue=blue+v*row.response.z;
    }
    if !valid {return Err("Paint: mixture coefficients must be finite and have positive extinction");}
    return Ok(spectrum.rgb(r.point(red,green,blue)));
}
