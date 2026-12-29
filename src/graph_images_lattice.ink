module Studio.GraphImageLattice;
import "portfield_noise.ink" as f;
import "physics_terrain.ink" as t;
import "js_number.ink" as n;
import "js_math.ink" as m;

// Image bakes only need the value. Cache each row/column's cell pair
// and fade for the common 2-D Perlin carrier, including octave stacks.
// Keep the original corner order and the signed hash of open axes.
record Axis {low:u32,high:u32,delta:f64,fade:f64,}
fn axis(value:f64,period:f64)->Axis {
    let cell=floor(value);
    let delta=value-cell;
    let low=n.uint32(t.repeat_axis(cell,period));
    let high=n.uint32(t.repeat_axis(cell+1f64,period));
    return Axis{low:low,high:high,delta:delta,fade:f.fade(delta)};
}
fn dot(table:t.Lattice,i:u32,j:u32,x:f64,y:f64)->f64 {
    let hash=t.finish(t.mix(t.mix(table.salt,i),j));
    let gradient=table.gradients.at_or(hash&7,[]);
    return f.at(gradient,0)*x+f.at(gradient,1)*y;
}
fn value(table:t.Lattice,x:Axis,y:Axis)->f64 {
    let u=x.delta;
    let v=y.delta;
    let a=x.fade;
    let b=y.fade;
    let p=dot(table,x.low,y.low,u,v)*((1f64-a)*(1f64-b));
    let q=dot(table,x.high,y.low,u-1f64,v)*(a*(1f64-b));
    let r=dot(table,x.low,y.high,u,v-1f64)*((1f64-a)*b);
    let s=dot(table,x.high,y.high,u-1f64,v-1f64)*(a*b);
    return f.signed((p+q+r+s)*1.65f64);
}
fn normalize(x:f64,ridged:Bool,unit:Bool)->f64 {
    if !unit {return x;}
    return if ridged {f.unit(x)} else {f.unit(0.5f64+0.5f64*x)};
}
fn perlin(plan:f.Plan,xs:List<f64>,ys:List<f64>,unit:Bool)->List<f64> {
    let u=xs.map(fn(x)=>f.mod(x,f.at(plan.c.periods,0)));
    let v=ys.map(fn(y)=>f.mod(y,f.at(plan.c.periods,1)));
    let ridged=plan.c.family=="ridged";
    var out:Buffer<f64>=buffer_fill(length(u)*length(v),0f64);
    for band in plan.bands {
        let columns=u.map(fn(x)=>axis(x*band.frequency,f.at(band.periods,0)));
        let rows=v.map(fn(y)=>axis(y*band.frequency,f.at(band.periods,1)));
        var i:u32=0;
        for row in rows {
            for column in columns {
                let first=value(band.a,column,row);
                let sample=if plan.high==0f64 {first} else {f.signed(plan.low*first+plan.high*value(band.b,column,row))};
                let ridge=1f64-m.abs(sample);
                let weighted=band.weight*(if ridged {ridge*ridge} else {sample});
                let old=out.at_or(i,0f64);
                out=out.set(i,old+weighted);
                i=i+1;
            }
        }
    }
    return out.freeze().map(fn(v)=>normalize(v/plan.total,ridged,unit));
}
