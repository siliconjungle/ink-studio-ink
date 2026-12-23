module StudioLensPaint;
import "portlens_spectrum.ink" as s;
import "rig.ink" as r;
import "js_math.ink" as m;

fn v(row:List<f64>,i:u32)->f64 {return row.at_or(i,0f64);}
fn response(i:u32,table:List<f64>)->r.Point {return r.point(v(table,i*3),v(table,i*3+1),v(table,i*3+2));}
fn project(row:List<f64>,matrix:List<r.Point>)->r.Point {
    var sum:r.Point=r.zero();
    var i:u32=0;
    for value in row {
        sum=r.add(sum,r.scale(matrix.at_or(i,r.zero()),value));
        i=i+1;
    }
    return sum;
}
fn matrix()->List<r.Point> {
    let table=s.response();
    return buffer_fill(36,0).freeze().map_indexed(fn(i)=>fn(value)=>response(i,table));
}
fn update(row:List<f64>,i:u32,value:f64,delta:r.Point,weights:r.Point)->f64 {
    let a=if i==0 {value} else {v(row,i-1)};
    let b=if i==35 {value} else {v(row,i+1)};
    let next=value-2f64*(r.dot(weights,delta)+0.00012f64*(2f64*value-a-b));
    return m.max(0.000001f64,m.min(1f64-0.000001f64,next));
}
fn iterate(row:List<f64>,target:r.Point,weights:List<r.Point>)->List<f64> {
    let delta=r.sub(project(row,weights),target);
    return row.map_indexed(fn(i)=>fn(x)=>update(row,i,x,delta,weights.at_or(i,r.zero())));
}
pub fn fit(rgb:List<f64>)->List<f64> {
    let target=r.point(s.linear(v(rgb,0)),s.linear(v(rgb,1)),s.linear(v(rgb,2)));
    let weights=matrix();
    var row:List<f64>=buffer_fill(36,(target.x+target.y+target.z)/3f64).freeze();
    for tick in buffer_fill(1400,0).freeze() {row=iterate(row,target,weights);}
    return row;
}
pub fn display(row:List<f64>)->List<f64> {
    let rgb=project(row,matrix());
    return [s.encoded(rgb.x),s.encoded(rgb.y),s.encoded(rgb.z)];
}
pub fn error(a:List<f64>,b:List<f64>)->f64 {
    return m.max(m.abs(v(a,0)-v(b,0)),m.max(m.abs(v(a,1)-v(b,1)),m.abs(v(a,2)-v(b,2))));
}
pub fn resample(values:List<f64>,waves:List<f64>)->List<f64> {
    var output:Buffer<f64>=Buffer.empty();
    var at:u32=0;
    for i in 0..36 {
        let wavelength=380f64+f64_from_u32(i)*10f64;
        for tick in waves {
            if at+1<length(waves) && v(waves,at+1)<wavelength {at=at+1;}
        }
        let a=v(waves,at);
        let b=v(waves,at+1);
        let value=v(values,at);
        output=output.push(if a==b {value} else {value+(v(values,at+1)-value)*(wavelength-a)/(b-a)});
    }
    return output.freeze();
}
pub fn scale(values:List<f64>,strength:f64)->List<f64> {return values.map(fn(x)=>x*strength);}
pub fn absorption(values:List<f64>,scatter:List<f64>)->List<f64> {
    return values.map_indexed(fn(i)=>fn(x)=>s.ratio(m.max(0.000001f64,x))*v(scatter,i));
}
pub fn reflect(values:List<f64>,scatter:List<f64>)->List<f64> {
    return values.map_indexed(fn(i)=>fn(x)=>s.reflect(x,v(scatter,i)));
}
pub fn normalized(weights:List<f64>)->List<f64> {
    var peak:f64=0f64;
    for weight in weights {peak=m.max(peak,weight);}
    let limit=peak;
    var sum:f64=0f64;
    for weight in weights {sum=sum+weight/limit;}
    let total=sum;
    return weights.map(fn(x)=>x/limit/total);
}
fn combine(a:List<f64>,b:List<f64>,weight:f64)->List<f64> {
    return a.map_indexed(fn(i)=>fn(x)=>x+v(b,i)*weight);
}
pub fn mix(rows:List<List<f64>>,weights:List<f64>)->List<f64> {
    var sum:List<f64>=buffer_fill(36,0f64).freeze();
    var i:u32=0;
    for row in rows {sum=combine(sum,row,v(weights,i));i=i+1;}
    return sum;
}
pub fn remainder(x:f64)->f64 {return 1f64-x;}
pub fn position(t:f64,a:f64,b:f64)->f64 {return (t-a)/(b-a);}
pub fn clamp(t:f64)->f64 {return r.sat(t);}
pub fn coordinates(count:u32)->List<f64> {
    return buffer_fill(count,0).freeze().map_indexed(fn(i)=>fn(x)=>f64_from_u32(i)/f64_from_u32(count-1));
}
