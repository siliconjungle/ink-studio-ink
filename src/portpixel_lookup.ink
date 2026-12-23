module StudioPortPixelLookup;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "rig.ink" as r;

record Plane { slope:r.Point,base:f64,min_corner:f64, }
pub fn color(value:f64)->r.Point {
    return r.point(m.fround(n.unsigned_right(value,16f64)/255f64),
        m.fround(n.bit_and(n.unsigned_right(value,8f64),255f64)/255f64),
        m.fround(n.bit_and(value,255f64)/255f64));
}
pub fn compare(a:r.Point,b:r.Point)->Plane {
    let w=r.point(m.fround(0.30f64),m.fround(0.55f64),m.fround(0.15f64));
    let slope=r.point(2f64*w.x*(b.x-a.x)/32f64,2f64*w.y*(b.y-a.y)/32f64,2f64*w.z*(b.z-a.z)/32f64);
    let base=w.x*(a.x*a.x-b.x*b.x)+w.y*(a.y*a.y-b.y*b.y)+w.z*(a.z*a.z-b.z*b.z);
    return Plane{slope:slope,base:base,min_corner:m.min(0f64,slope.x)+m.min(0f64,slope.y)+m.min(0f64,slope.z)};
}
// A candidate can be removed only when some competitor beats it over
// the entire cube, with margin for shader roundoff.
pub fn candidates(ids:List<u32>,comparisons:List<List<Plane>>,corner:r.Point,size:f64)->List<u32> {
    var kept:Buffer<u32>=Buffer.empty();
    let zero=Plane{slope:r.zero(),base:0f64,min_corner:0f64};
    for id in ids {
        let row=comparisons.at_or(id,[]);
        var keep:Bool=true;
        for other in ids {
            if keep {
                let plane=row.at_or(other,zero);
                keep=r.dot(plane.slope,corner)+plane.base+plane.min_corner*size<=2e-6f64;
            }
        }
        if keep { kept=kept.push(id); }
    }
    return kept.freeze();
}
pub fn upload(bound:Bool,present:Bool,same:Bool)->Bool { return !bound || (present && !same); }
pub fn texture_unit(base:f64,index:f64)->f64 { return base+index; }
