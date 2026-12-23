module StudioResonantAssets;
import "portagents_modal.ink" as mesh;
import "portagents_observations.ink" as lexical;
import "rig.ink" as r;
import "geometry_math.ink" as v;
import "js_math.ink" as m;

fn positive(value:f64)->Bool {return is_finite(value)&&value>0f64;}
fn indices(n:u32)->List<u32> {return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(unused)=>i);}
fn maxCoord(p:r.Point)->f64 {return m.max(m.max(m.abs(p.x),m.abs(p.y)),m.abs(p.z));}
fn limit(a:r.Point,b:r.Point,span:f64)->f64 {
    return span*1e-8f64+1.7763568394002505e-15f64*m.max(maxCoord(a),maxCoord(b));
}
fn clamp(value:f64)->f64 {return m.max(0f64,m.min(1f64,value));}
record Candidate {hz:f64,order:List<u32>,decay:f64,}
record Analytic {axes:List<r.Point>,modes:List<Candidate>,normalization:f64,error:u32,}
fn key(hz:f64)->List<u32> {
    let bits=f64_bits(hz);
    return [word_narrow_u64_to_u32(wrapping_shr(bits,32)),word_narrow_u64_to_u32(bits&4294967295)];
}
fn candidates(count:u32,sizes:List<f64>,speed:f64,decay:f64,perHz:f64)->List<Candidate> {
    let line=length(sizes)==1;
    let rows=indices(count);
    let columns=if line {indices(1)} else {rows};
    var values:Buffer<Candidate>=Buffer.empty();
    for i in rows {
        let a=f64_from_u32(i+1)/sizes.at_or(0,1f64);
        for j in columns {
            let b=f64_from_u32(j+1)/sizes.at_or(1,1f64);
            let hz=speed*0.5f64*(if line {a} else {m.hypot_all([a,b])});
            let order=if line {[i+1]} else {[i+1,j+1]};
            values=values.push(Candidate{hz:hz,order:order,decay:decay+perHz*hz});
        }
    }
    let all=values.freeze();
    let sorted=lexical.order(all.map(fn(row)=>key(row.hz)));
    return sorted.take(count).map(fn(i)=>all.at_or(i,Candidate{hz:0f64,order:[],decay:0f64}));
}
pub fn analytic(raw:List<r.Point>,sizes:List<f64>,count:u32,speed:f64,density:f64,decay:f64,perHz:f64)->Analytic {
    let axes=raw.map(fn(p)=>r.scale(p,1f64/v.len(p)));
    let line=length(sizes)==1;
    let size=sizes.at_or(0,1f64)*sizes.at_or(1,1f64);
    let normalization=sqrt((if line {2f64} else {4f64})/(density*size));
    var error:u32=0;
    if !positive(normalization) {error=3;}
    if !line&& !(m.abs(r.dot(axes.at_or(0,r.zero()),axes.at_or(1,r.zero())))<=1e-10f64) {error=2;}
    for p in raw {if !positive(v.len(p)) {error=1;}}
    return Analytic{axes:axes,normalization:normalization,error:error,
        modes:if error==0 {candidates(count,sizes,speed,decay,perHz)} else {[]}};
}
pub fn validAxes(axes:List<r.Point>)->Bool {
    let valid=foldl(axes,true,fn(axis)=>fn(ok)=>ok&&m.abs(v.len(axis)-1f64)<1e-9f64);
    return valid&&(length(axes)==1||m.abs(r.dot(axes.at_or(0,r.zero()),axes.at_or(1,r.zero())))<1e-9f64);
}
fn gain(s:List<f64>,order:List<u32>,norm:f64)->f64 {
    var value:f64=norm;
    var i:u32=0;
    for u in s {
        let theta=3.141592653589793f64*f64_from_u32(order.at_or(i,0))*u;
        value=value*(if u==0f64||u==1f64 {0f64} else {m.sin(theta)});
        i=i+1;
    }
    return value;
}
pub fn analyticSite(origin:r.Point,axes:List<r.Point>,sizes:List<f64>,norm:f64,orders:List<List<u32>>,point:r.Point)->List<f64> {
    let delta=r.sub(point,origin);
    let precision=limit(origin,point,m.max(sizes.at_or(0,0f64),sizes.at_or(1,0f64)));
    var off:r.Point=delta;
    var ratios:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    var inside:Bool=true;
    for axis in axes {
        let u=r.dot(delta,axis);
        let size=sizes.at_or(i,0f64);
        off=v.mad(off,axis,-u);
        if !(u>= -precision&&u<=size+precision) {inside=false;}
        ratios=ratios.push(clamp(u/size));
        i=i+1;
    }
    if !inside|| !(v.len(off)<=precision) {return [];}
    let s=ratios.freeze();
    return orders.map(fn(order)=>gain(s,order,norm));
}

record Cell {point:r.Point,ids:List<u32>,basis:mesh.Simplex,}
record Locator {cells:List<Cell>,tolerance:f64,error:u32,}
pub fn locator(vertices:List<r.Point>,elements:List<List<u32>>)->Locator {
    var low:r.Point=vertices.at_or(0,r.zero());
    var high:r.Point=low;
    for p in vertices {
        low=r.point(m.min(low.x,p.x),m.min(low.y,p.y),m.min(low.z,p.z));
        high=r.point(m.max(high.x,p.x),m.max(high.y,p.y),m.max(high.z,p.z));
    }
    var cells:Buffer<Cell>=Buffer.empty();
    var error:u32=0;
    for ids in elements {
        let points=ids.map(fn(i)=>vertices.at_or(i,r.zero()));
        let basis=mesh.simplex(points,length(ids)==3);
        if error==0 {error=basis.error;}
        cells=cells.push(Cell{point:points.at_or(0,r.zero()),ids:ids,basis:basis});
    }
    return Locator{cells:cells.freeze(),tolerance:limit(low,high,v.len(r.sub(high,low))),error:error};
}
fn weights(cell:Cell,point:r.Point,tolerance:f64)->List<f64> {
    let delta=r.sub(point,cell.point);
    if length(cell.ids)==3&&m.abs(r.dot(delta,cell.basis.normal))>tolerance {return [];}
    let tail=cell.basis.tails.map(fn(g)=>r.dot(g,delta));
    let first=1f64-foldl(tail,0f64,fn(x)=>fn(a)=>a+x);
    var values:Buffer<f64>=buffer([clamp(first)]);
    var ok:Bool=first>= -1e-8f64&&first<=1.00000001f64;
    for x in tail {
        if x< -1e-8f64||x>1.00000001f64 {ok=false;}
        values=values.push(clamp(x));
    }
    return if ok {values.freeze()} else {[]};
}
fn interpolate(ids:List<u32>,shape:List<f64>,values:List<f64>,scale:f64)->f64 {
    var total:f64=0f64;
    var i:u32=0;
    for j in ids {
        total=total+shape.at_or(j,0f64)*values.at_or(i,0f64)/scale;
        i=i+1;
    }
    return total;
}
pub fn meshSite(loc:Locator,shapes:List<List<f64>>,point:r.Point)->List<f64> {
    var output:List<f64>=[];
    for cell in loc.cells {
        if length(output)==0 {
            let values=weights(cell,point,loc.tolerance);
            if length(values)>0 {
                let scale=foldl(values,0f64,fn(x)=>fn(a)=>a+x);
                output=shapes.map(fn(shape)=>interpolate(cell.ids,shape,values,scale));
            }
        }
    }
    return output;
}
