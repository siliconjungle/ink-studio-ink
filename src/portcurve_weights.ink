module StudioRational;
import "rig.ink" as r;
import "js_math.ink" as m;
record Axis {degree:u32,knots:List<f64>,}
record Basis {start:u32,weights:List<f64>,slopes:List<f64>,}
record Control {position:List<f64>,weight:f64,}
record Surface {u:Axis,v:Axis,controls:List<List<Control>>,}
record Sample {point:r.Point,tangentU:r.Point,tangentV:r.Point,normal:r.Point,len:f64,}
record Sum {value:r.Point,w:f64,}
fn knot(a:Axis,i:u32)->f64 {return a.knots.at_or(i,0f64);}
fn local(a:Axis,span:u32,t:f64,degree:u32)->List<f64> {
    var values:Buffer<f64>=Buffer.empty();
    values=values.push(1f64);
    for j in 0..5 {
        if j<degree {
            var saved:f64=0f64;
            for i in 0..5 {
                if i<=j {
                    let left=knot(a,span+i-j);
                    let right=knot(a,span+1+i);
                    let c=if right==left {0f64} else {values.at_or(i,0f64)/(right-left)};
                    values=values.set(i,saved+(right-t)*c);
                    saved=(t-left)*c;
                }
            }
            values=values.push(saved);
        }
    }
    return values.freeze();
}
fn slope(a:Axis,start:u32,lower:List<f64>,j:u32)->f64 {
    let i=start+j;
    let left=knot(a,i+a.degree)-knot(a,i);
    let right=knot(a,i+a.degree+1)-knot(a,i+1);
    let d=f64_from_u32(a.degree);
    let x=if j>0 && left!=0f64 {d*lower.at_or(j-1,0f64)/left} else {0f64};
    let y=if j<a.degree && right!=0f64 {d*lower.at_or(j,0f64)/right} else {0f64};
    return x-y;
}
pub fn basis(a:Axis,t:f64)->Basis {
    var span:u32=a.degree;
    for k in a.knots {
        if span<length(a.knots)-a.degree-2 && t>=knot(a,span+1) {span=span+1;}
    }
    let start=span-a.degree;
    let w=local(a,span,t,a.degree);
    let lower=local(a,span,t,a.degree-1);
    return Basis{start:start,weights:w,slopes:w.map_indexed(fn(i)=>fn(v)=>slope(a,start,lower,i))};
}
fn add(s:Sum,c:Control,scale:f64)->Sum {
    let p=r.point(c.position.at_or(0,0f64),c.position.at_or(1,0f64),c.position.at_or(2,0f64));
    let w=scale*c.weight;
    return Sum{value:r.add(s.value,r.scale(p,w)),w:s.w+w};
}
fn divide(p:r.Point,w:f64)->r.Point {return r.point(p.x/w,p.y/w,p.z/w);}
fn result(s:Sum,u:Sum,v:Sum)->Sample {
    let p=divide(s.value,s.w);
    let du=divide(r.sub(u.value,r.scale(p,u.w)),s.w);
    let dv=divide(r.sub(v.value,r.scale(p,v.w)),s.w);
    let n=r.cross(du,dv);
    let len=m.hypot_all([n.x,n.y,n.z]);
    return Sample{point:p,tangentU:du,tangentV:dv,normal:if len>0f64 {divide(n,len)} else {r.zero()},len:len};
}
fn evaluate(doc:Surface,a:Basis,b:Basis)->Sample {
    let zero=Sum{value:r.zero(),w:0f64};
    var s:Sum=zero;
    var u:Sum=zero;
    var v:Sum=zero;
    var y:u32=0;
    for vy in b.weights {
        let row=doc.controls.at_or(b.start+y,[]);
        var x:u32=0;
        for ux in a.weights {
            let c=row.at_or(a.start+x,Control{position:[],weight:0f64});
            s=add(s,c,ux*vy);
            u=add(u,c,a.slopes.at_or(x,0f64)*vy);
            v=add(v,c,ux*b.slopes.at_or(y,0f64));
            x=x+1;
        }
        y=y+1;
    }
    return result(s,u,v);
}
pub fn samples(doc:Surface,uv:List<List<f64>>)->List<Sample> {
    return uv.map(fn(p)=>evaluate(doc,basis(doc.u,p.at_or(0,0f64)),basis(doc.v,p.at_or(1,0f64))));
}
pub fn arcs(n:u32)->List<List<f64>> {
    return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(v)=>arc(6.283185307179586f64*(f64_from_u32(i)+0.5f64)/f64_from_u32(n)));
}
fn arc(a:f64)->List<f64> {return [m.cos(a),m.sin(a)];}

pub fn stitches(u:f64,v:f64,du:f64,dv:f64,radius:f64,arch:f64,n:u32)->List<List<f64>> {
    var knots:Buffer<List<f64>>=Buffer.empty();
    var active:Bool=true;
    var i:u32=0;
    for tick in buffer_fill(n+1,0).freeze() {
        let t=f64_from_u32(i)/f64_from_u32(n);
        let x=u+du*(2f64*t-1f64);
        let y=v+dv*(2f64*t-1f64);
        active=active && x>=0f64 && x<=1f64 && y>=0f64 && y<=1f64;
        if active {knots=knots.push([x,y,radius*(0.26f64+arch*m.sin(3.141592653589793f64*t))]);}
        i=i+1;
    }
    return knots.freeze();
}
