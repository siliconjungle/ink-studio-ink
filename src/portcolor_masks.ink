module StudioMaterialMasks;
import "portcolor_texraised.ink" as r;
import "portcolor_noise.ink" as random;
import "js_math.ink" as m;
import "js_number.ink" as n;

fn v(a:List<f64>,i:u32)->f64 {return a.at_or(i,0f64);}
fn unit(a:List<f64>)->List<f64> {
    let d=m.hypot_all(a);
    return if d>1e-9f64 {[v(a,0)/d,v(a,1)/d,v(a,2)/d]} else {[0f64,1f64,0f64]};
}
fn normal(a:List<f64>)->List<f64> {
    return if m.hypot_all(a)>1e-8f64 {unit(a)} else {[0f64,1f64,0f64]};
}
record Frame {t:List<f64>,b:List<f64>,}
fn basis(a:List<f64>,tangent:List<f64>)->Frame {
    let axis=normal(a);
    let fallback=if m.abs(v(axis,0))<0.8f64 {[1f64,0f64,0f64]} else {[0f64,0f64,1f64]};
    let raw=if length(tangent)==3 {tangent} else {fallback};
    let k= -r.dot(raw,axis);
    let t=[v(raw,0)+v(axis,0)*k,v(raw,1)+v(axis,1)*k,v(raw,2)+v(axis,2)*k];
    let direction=if m.hypot_all(t)>1e-8f64 {unit(t)} else {unit(r.cross(fallback,axis))};
    return Frame{t:direction,b:r.cross(axis,direction)};
}
pub fn uv(p:List<f64>,origin:List<f64>,a:List<f64>,t:List<f64>)->List<f64> {
    let f=basis(a,t);
    let d=[v(p,0)-v(origin,0),v(p,1)-v(origin,1),v(p,2)-v(origin,2)];
    return [r.dot(d,f.t),r.dot(d,f.b)];
}
pub fn rotate(u:f64,w:f64,angle:f64,x:f64,y:f64,size:f64)->List<f64> {
    let c=m.cos(angle);let s=m.sin(angle);
    return [(u*c+w*s)/x,(-u*s+w*c)/y,size/x,size/y];
}
record Plane {axis:u32,sign:f64,weight:f64,u:f64,v:f64,footprint:List<f64>,}
pub fn planes(pos:List<f64>,origin:List<f64>,scale:List<f64>,a:List<f64>,sharp:f64,size:f64)->List<Plane> {
    let axis=normal(a);
    let powers=[m.pow(m.abs(v(axis,0)),sharp),m.pow(m.abs(v(axis,1)),sharp),m.pow(m.abs(v(axis,2)),sharp)];
    let sum=v(powers,0)+v(powers,1)+v(powers,2);
    var out:Buffer<Plane>=Buffer.empty();
    for i in 0..3 {
        let weight=v(powers,i)/sum;
        if n.truthy(weight) {
            let x:u32=if i==0 {2} else {0};let y:u32=if i==1 {2} else {1};
            out=out.push(Plane{axis:i,weight:weight,sign:m.sign(v(axis,i)),
                u:(v(pos,x)-v(origin,x))/v(scale,x),v:(v(pos,y)-v(origin,y))/v(scale,y),
                footprint:[size/v(scale,x),size/v(scale,y)]});
        }
    }
    return out.freeze();
}
pub fn accumulate(prev:List<f64>,values:List<f64>,weight:f64)->List<f64> {
    var i:u32=0;var result:Buffer<f64>=Buffer.empty();
    for x in values {result=result.push(v(prev,i)+x*weight);i=i+1;}
    return result.freeze();
}

pub fn strata(samples:u32,seed:u32)->List<List<f64>> {
    let label:List<u32>=[116,104,114,101,115,104,111,108,100,45,102,111,111,116,112,114,105,110,116];
    var state:u32=random.seeded(seed,label);
    var rows:Buffer<List<f64>>=Buffer.empty();
    let size=f64_from_u32(samples);
    for i in 0..121 {
        if i<samples*samples {
            let index=f64_from_u32(i);
            state=random.plus(state,0x6d2b79f5);
            let x=(n.remainder(index,size)+0.27f64+0.46f64*random.dice(state))/size-0.5f64;
            state=random.plus(state,0x6d2b79f5);
            let y=(floor(index/size)+0.27f64+0.46f64*random.dice(state))/size-0.5f64;
            rows=rows.push([x,y]);
        }
    }
    return rows.freeze();
}
fn offset(p:List<f64>,f:Frame,i:u32,size:f64,u:f64,w:f64)->f64 {
    return v(p,i)+size*(v(f.t,i)*u+v(f.b,i)*w);
}
pub fn locations(p:List<f64>,a:List<f64>,t:List<f64>,size:f64,rows:List<List<f64>>)->List<List<f64>> {
    if size==0f64||length(rows)==1 {return [];}
    let f=basis(a,t);
    var points:Buffer<List<f64>>=Buffer.empty();
    for row in rows {
        let u=v(row,0);let w=v(row,1);
        points=points.push([offset(p,f,0,size,u,w),offset(p,f,1,size,u,w),offset(p,f,2,size,u,w)]);
    }
    return points.freeze();
}
pub fn footprint(size:f64,samples:f64)->f64 {return size/samples;}
fn smooth(level:f64,feather:f64,x:f64)->f64 {
    let lo=level-feather*0.5f64;let hi=level+feather*0.5f64;
    if hi<=lo {return if x>=lo {1f64} else {0f64};}
    let u=r.clamp((x-lo)/(hi-lo));
    return u*u*(3f64-2f64*u);
}
pub fn cover(values:List<f64>,level:f64,feather:f64,invert:Bool)->f64 {
    var total:f64=0f64;
    for value in values {total=total+smooth(level,feather,value);}
    let amount=total/f64_from_u32(length(values));
    return if invert {1f64-amount} else {amount};
}
pub fn outline(signed:f64,outer:f64,inner:f64,feather:f64)->List<f64> {
    let edge=if signed>0f64 {outer} else {inner};
    let d=m.abs(signed);
    let value=if edge==0f64 {0f64} else {if feather>0f64 {1f64-smooth(edge,feather,d)} else {if d<=edge {1f64} else {0f64}}};
    return if signed>0f64 {[value,0f64]} else {[0f64,value]};
}
