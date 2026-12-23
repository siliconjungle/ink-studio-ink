module StudioSplatMaterial;
import "portcolor_texraised.ink" as r;
import "js_math.ink" as m;

fn v(a:List<f64>,i:u32)->f64 {return a.at_or(i,0f64);}
pub fn unit(a:List<f64>)->List<f64> {
    let d=m.hypot_all(a);
    return if d>1e-8f64 {[v(a,0)/d,v(a,1)/d,v(a,2)/d]} else {[0f64,0f64,0f64]};
}
pub fn matrix(a:f64,b:f64,c:f64,d:f64,e:f64,f:f64)->List<f64> {return [a,b,c,b,d,e,c,e,f];}
pub fn regularize(a:List<f64>)->List<f64> {
    let scale=m.max(v(a,0),m.max(v(a,4),v(a,8)));
    if !(scale>0f64) {return [];}
    let x=v(a,0)/scale;let y=v(a,4)/scale;let z=v(a,8)/scale;
    let b=v(a,1)/scale;let c=v(a,2)/scale;let e=v(a,5)/scale;
    let diag=m.max(m.abs(x-y),m.max(m.abs(x-z),m.abs(y-z)));
    if m.max(diag,m.max(m.abs(b),m.max(m.abs(c),m.abs(e))))<0.025f64 {return [];}
    return [x+0.001f64,b,c,v(a,3)/scale,y+0.001f64,e,v(a,6)/scale,v(a,7)/scale,z+0.001f64];
}
pub fn invertible(d:f64)->Bool {return d>1e-12f64;}
pub fn longest(a:List<f64>)->List<f64> {
    var best:List<f64>=[0f64,0f64,0f64];
    for i in 0..3 {
        let row=[v(a,i*3),v(a,i*3+1),v(a,i*3+2)];
        if r.dot(row,row)>r.dot(best,best) {best=row;}
    }
    return unit(best);
}
pub fn iterations()->List<u32> {return [0,1,2,3,4,5];}

fn triple(a:List<f64>,i:u32)->List<f64> {return [v(a,i),v(a,i+1),v(a,i+2)];}
fn reverse(a:List<f64>)->List<f64> {return [-v(a,0),-v(a,1),-v(a,2)];}
record Basis {axis:List<f64>,u:List<f64>,v:List<f64>,}
fn basis(axis:List<f64>,u:List<f64>)->Basis {return Basis{axis:axis,u:u,v:r.cross(axis,u)};}
fn project(offset:List<f64>,now:Basis,rest:Basis,along:f64,radial:f64)->List<f64> {
    let t=r.dot(offset,now.axis)*along;
    let across=r.dot(offset,now.u)*radial;
    let up=r.dot(offset,now.v)*radial;
    var result:Buffer<f64>=Buffer.empty();
    for k in 0..3 {
        result=result.push(v(rest.axis,k)*t+v(rest.u,k)*across+v(rest.v,k)*up);
    }
    return result.freeze();
}
pub fn axes()->List<List<f64>> {return [[1f64,0f64,0f64],[0f64,1f64,0f64],[0f64,0f64,1f64]];}
pub fn curve_offsets(stored:List<f64>,axis:List<f64>,authored:List<f64>,half:f64,radius:f64,at:List<f64>)->List<List<f64>> {
    let flip=length(authored)==3&&r.dot(authored,axis)<0f64;
    let now=basis(if flip {reverse(axis)} else {axis},triple(stored,12));
    let rest=basis(triple(stored,4),triple(stored,8));
    let along=v(stored,3)/m.max(1e-8f64,half);
    let radial=v(stored,7)/radius;
    var result:Buffer<List<f64>>=Buffer.empty();
    for direction in axes() {result=result.push(project(direction,now,rest,along,radial));}
    result=result.push(project(at,now,rest,along,radial));
    return result.freeze();
}
pub fn affine(rest:List<f64>,columns:List<List<f64>>)->List<List<f64>> {
    let x=columns.at_or(0,[]);let y=columns.at_or(1,[]);let z=columns.at_or(2,[]);let moved=columns.at_or(3,[]);
    var rows:Buffer<List<f64>>=Buffer.empty();
    var identity:Bool=true;
    for k in 0..3 {
        let row=[v(x,k),v(y,k),v(z,k),v(rest,k)-v(moved,k)];
        for j in 0..4 {
            let expected=if k==j {1f64} else {0f64};
            if !(m.abs(v(row,j)-expected)<1e-8f64) {identity=false;}
        }
        rows=rows.push(row);
    }
    if identity {return [];}
    return rows.freeze();
}
pub fn slot(count:f64,index:f64,size:f64)->List<f64> {return [index*4f64,count+size/4f64];}
pub fn material_index(id:f64)->f64 {return id-1f64;}
