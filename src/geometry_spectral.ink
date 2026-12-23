module StudioGeometrySpectral;

import "js_math.ink" as math;
import "geometry_math.ink" as m;
import "geometry_recipes.ink" as recipes;

record Signal {values:List<f64>,normal:f64,}
record Bin {frequency:f64,real:f64,quadrature:f64,amplitude:f64,phase:f64,}
fn window(samples:List<f64>,hann:Bool)->Signal {
    let size=f64_from_u32(length(samples));
    var normal:f64=0f64;
    var signal:Buffer<f64>=Buffer.empty();
    var i:f64=0f64;
    for sample in samples {
        let w=if hann {0.5f64-0.5f64*math.cos(m.tau()*i/size)} else {1f64};
        normal=normal+w;
        signal=signal.push(sample*w);
        i=i+1f64;
    }
    return Signal{values:signal.freeze(),normal:normal};
}
fn bin(signal:Signal,rate:f64,hz:f64)->Bin {
    let angle=m.tau()*hz/rate;
    let c=math.cos(angle);
    let s=math.sin(angle);
    var real:f64=0f64;
    var imag:f64=0f64;
    var x:f64=1f64;
    var y:f64=0f64;
    for value in signal.values {
        real=real+value*x;
        imag=imag-value*y;
        let next=x*c-y*s;
        y=y*c+x*s;
        x=next;
    }
    let weight=(if hz==0f64||hz==rate/2f64 {1f64} else {2f64})/signal.normal;
    let a=real*weight;
    let b=imag*weight;
    let amplitude=math.hypot(a,b);
    let phase=if amplitude>1e-12f64 {math.atan2(b,a)} else {0f64};
    return Bin{frequency:hz,real:a,quadrature:b,amplitude:amplitude,phase:phase};
}
pub fn analyze(samples:List<f64>,rate:f64,frequencies:List<f64>,hann:Bool)->List<Bin> {
    let signal=window(samples,hann);
    return frequencies.map(fn(hz)=>bin(signal,rate,hz));
}

// Use a series near the origin, where quadrature would subtract nearly
// equal numbers. The largest angular derivative asks for order thirteen.
fn series(order:u32,x:f64)->f64 {
    var term:f64=1f64;
    for k in 0..13 {
        if k<order {term=term*(x/(2f64*f64_from_u32(k+1)));}
    }
    var sum:f64=term;
    for k in 0..12 {
        let i=f64_from_u32(k+1);
        term=term*((-x*x)/(4f64*i*(f64_from_u32(order)+i)));
        sum=sum+term;
    }
    return sum;
}
fn bessel(table:List<List<f64>>,order:u32,x:f64)->f64 {
    if x<=1f64 {return series(order,x);}
    let n=f64_from_u32(order);
    var sum:f64=0f64;
    for row in table {sum=sum+math.cos(n*row.at_or(0,0f64)-x*row.at_or(1,0f64));}
    return sum/f64_from_u32(length(table));
}
fn refine(table:List<List<f64>>,order:u32,left:f64,right:f64,positive:Bool)->f64 {
    var lo:f64=left;
    var hi:f64=right;
    for i in 0..45 {
        let mid=(lo+hi)*0.5f64;
        if (bessel(table,order,mid)>0f64)==positive {lo=mid;} else {hi=mid;}
    }
    return (lo+hi)*0.5f64;
}
pub fn roots(order:u32,radial:u32)->List<f64> {
    let table=recipes.quadrature();
    let stride=m.tau()/16f64;
    var left:f64=f64_from_u32(order);
    var previous:f64=bessel(table,order,left);
    var found:u32=0;
    var values:Buffer<f64>=Buffer.empty();
    for i in 0..164 {
        let right=left+stride;
        if right<=64f64&&found<radial {
            let value=bessel(table,order,right);
            if (previous>0f64)!=(value>0f64) {
                values=values.push(refine(table,order,left,right,previous>0f64));
                found=found+1;
            }
            left=right;
            previous=value;
        }
    }
    return values.freeze();
}
record Knot {value:f64,slope:f64,}
fn derivative(table:List<List<f64>>,order:u32,x:f64)->f64 {
    if order==0 {return -bessel(table,1,x);}
    return (bessel(table,order-1,x)-bessel(table,order+1,x))*0.5f64;
}
pub fn radial(order:u32,zero:f64)->List<Knot> {
    let table=recipes.quadrature();
    var values:Buffer<Knot>=Buffer.empty();
    for i in 0..513 {
        let x=zero*f64_from_u32(i)/512f64;
        let value=if i==512 {0f64} else {bessel(table,order,x)};
        let slope=derivative(table,order,x)*zero/512f64;
        values=values.push(Knot{value:value,slope:slope});
    }
    return values.freeze();
}
fn interpolate(table:List<Knot>,radius:f64)->Knot {
    let x=math.min(512f64,radius*512f64);
    let i=m.unsigned(math.min(511f64,floor(x)));
    let t=x-f64_from_u32(i);
    let p=table.at_or(i,Knot{value:0f64,slope:0f64});
    let q=table.at_or(i+1,p);
    let u=p.slope+q.slope+2f64*(p.value-q.value);
    let v=3f64*(q.value-p.value)-2f64*p.slope-q.slope;
    let value=((u*t+v)*t+p.slope)*t+p.value;
    let slope=((3f64*u*t+2f64*v)*t+p.slope)*512f64;
    return Knot{value:value,slope:slope};
}
