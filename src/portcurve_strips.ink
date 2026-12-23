module StudioStreetStrips;
import "js_math.ink" as m;
import "js_number.ink" as js;

record Component {origin:List<f64>,angle:f64,radius:f64,strength:f64,falloff:f64,radial:Bool,ring:Bool,}
record Tensor {major:List<f64>,minor:List<f64>,strength:f64,}
record Join {valid:Bool,normal:List<f64>,exterior:List<List<f64>>,}
record Vertex {index:u32,point:List<f64>,}
record Clipped {same:Bool,vertices:List<Vertex>,}

fn x(p:List<f64>)->f64 {return p.at_or(0,0f64);}
fn z(p:List<f64>)->f64 {return p.at_or(1,0f64);}
fn delta(p:List<f64>,q:List<f64>)->List<f64> {return [x(p)-x(q),z(p)-z(q)];}
fn norm(p:List<f64>)->f64 {return m.hypot_all(p);}
fn unit(p:List<f64>,d:f64)->List<f64> {return [x(p)/d,z(p)/d];}
fn dot(p:List<f64>,q:List<f64>)->f64 {return x(p)*x(q)+z(p)*z(q);}
fn eps()->f64 {return 0.00000001f64;}

pub fn tensor(fields:List<Component>,px:f64,pz:f64,fallback:f64)->Tensor {
    var a:f64=0f64;
    var b:f64=0f64;
    for field in fields {
        let dx=px-x(field.origin);
        let dz=pz-z(field.origin);
        let distance=norm([dx,dz]);
        let decay=m.max(0f64,1f64-distance/field.radius);
        if decay>0f64 && (distance>eps() || !field.radial) {
            let extra=if field.ring {1.5707963267948966f64} else {0f64};
            let theta=if field.radial {field.angle+(m.atan2(dz,dx)+extra)} else {field.angle};
            let weight=field.strength*m.pow(decay,field.falloff);
            a=a+weight*m.cos(2f64*theta);
            b=b+weight*m.sin(2f64*theta);
        }
    }
    let strength=norm([a,b]);
    let angle=if strength>eps() {m.atan2(b,a)/2f64} else {fallback};
    let dx=m.cos(angle);
    let dz=m.sin(angle);
    return Tensor{major:[dx,dz],minor:[dz*(-1f64),dx],strength:strength};
}
fn offset(p:List<f64>,axis:List<f64>,along:f64,side:f64)->List<f64> {
    return [x(p)+along*x(axis)-side*z(axis),z(p)+along*z(axis)+side*x(axis)];
}
pub fn distance(a:List<f64>,b:List<f64>)->f64 {return norm(delta(b,a));}
pub fn footprint(start:List<f64>,end:List<f64>,width:f64,extension:f64,len:f64)->List<List<f64>> {
    if len<=eps() {return [];}
    let axis=unit(delta(end,start),len);
    let lo=extension*(-1f64);
    let hi=len+extension;
    let left=width*(-1f64);
    return [offset(start,axis,lo,left),offset(start,axis,hi,left),offset(start,axis,hi,width),offset(start,axis,lo,width)];
}
fn arc(center:List<f64>,width:f64,turn:f64,u:List<f64>,angle:f64)->List<List<f64>> {
    let sign=m.sign(turn);
    let from=m.atan2(sign*(-1f64)*x(u),sign*z(u));
    let slices=ceil(m.abs(turn)/angle);
    var out:Buffer<List<f64>>=Buffer.empty();
    out=out.push(center);
    var i:f64=0f64;
    for tick in 0..65 {
        if i<=slices {
            let phi=from+turn*i/slices;
            out=out.push([x(center)+width*m.cos(phi),z(center)+width*m.sin(phi)]);
        }
        i=i+1f64;
    }
    return out.freeze();
}
pub fn join(before:List<f64>,at:List<f64>,after:List<f64>,width:f64,angle:f64,a:f64,b:f64)->Join {
    if a<=eps() || b<=eps() {return Join{valid:false,normal:[],exterior:[]};}
    let u=unit(delta(at,before),a);
    let v=unit(delta(after,at),b);
    let cross=x(u)*z(v)-z(u)*x(v);
    if m.abs(cross)<=eps() {return Join{valid:false,normal:[],exterior:[]};}
    let turn=m.atan2(cross,dot(u,v));
    let sum=[x(u)+x(v),z(u)+z(v)];
    return Join{valid:true,normal:unit(sum,norm(sum)),exterior:arc(at,width,turn,u,angle)};
}
fn intersection(p:List<f64>,q:List<f64>,d:f64,next:f64)->List<f64> {
    let t=d/(d-next);
    return [x(p)+(x(q)-x(p))*t,z(p)+(z(q)-z(p))*t];
}
fn crosses(d:f64,next:f64)->Bool {
    return (d<0f64-eps() && next>eps()) || (d>eps() && next<0f64-eps());
}
pub fn clip(poly:List<List<f64>>,center:List<f64>,normal:List<f64>,incoming:Bool)->Clipped {
    let sign=if incoming {1f64} else {-1f64};
    let dist=poly.map(fn(p)=>sign*dot(delta(p,center),normal));
    var inside:Bool=true;
    var outside:Bool=true;
    for d in dist {
        inside=inside && d<=eps();
        outside=outside && d>=0f64-eps();
    }
    if inside || outside {return Clipped{same:inside,vertices:[]};}
    var out:Buffer<Vertex>=Buffer.empty();
    var i:u32=0;
    for p in poly {
        let j=rem_or(i+1,length(poly),0);
        let d=dist.at_or(i,0f64);
        let next=dist.at_or(j,0f64);
        if d<=eps() {out=out.push(Vertex{index:i,point:[]});}
        if crosses(d,next) {
            out=out.push(Vertex{index:length(poly),point:intersection(p,poly.at_or(j,p),d,next)});
        }
        i=i+1;
    }
    return Clipped{same:false,vertices:out.freeze()};
}
