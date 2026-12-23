module StudioReaction;
import "noise.ink" as noise;
import "js_math.ink" as m;
import "portcurve_neural.ink" as hashes;

record Link {a:u32,b:u32,weight:f64,}
record Field {u:List<f64>,v:List<f64>,}
record Graph {offset:List<u32>,ids:List<u32>,weights:List<f64>,totals:List<f64>,}
record Controls {dt:f64,du:f64,dv:f64,feed:List<f64>,kill:List<f64>,}
fn ids(n:u32)->List<u32> {return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(v)=>i);}
fn saturate(x:f64)->f64 {return m.max(0f64,m.min(1f64,x));}
record Layout {offset:List<u32>,totals:List<f64>,}
fn layout(n:u32,links:List<Link>)->Layout {
    var total:Buffer<f64>=buffer_fill(n,0f64);
    var cursor:Buffer<u32>=buffer_fill(n,0);
    for edge in links {
        let a=total.at_or(edge.a,0f64)+edge.weight;
        let b=total.at_or(edge.b,0f64)+edge.weight;
        let degreeA=cursor.at_or(edge.a,0)+1;
        let degreeB=cursor.at_or(edge.b,0)+1;
        total=total.set(edge.a,a);
        total=total.set(edge.b,b);
        cursor=cursor.set(edge.a,degreeA);
        cursor=cursor.set(edge.b,degreeB);
    }
    var offsets:Buffer<u32>=Buffer.empty();
    var used:u32=0;
    for i in ids(n) {
        let degree=cursor.at_or(i,0);
        offsets=offsets.push(used);
        used=used+degree;
    }
    offsets=offsets.push(used);
    return Layout{offset:offsets.freeze(),totals:total.freeze()};
}
fn graph(n:u32,links:List<Link>)->Graph {
    let plan=layout(n,links);
    var cursor:Buffer<u32>=Buffer.empty();
    for i in plan.offset {cursor=cursor.push(i);}
    let used=length(links)*2;
    var neighbors:Buffer<u32>=buffer_fill(used,0);
    var weights:Buffer<f64>=buffer_fill(used,0f64);
    for edge in links {
        let i=cursor.at_or(edge.a,0);
        let j=cursor.at_or(edge.b,0);
        neighbors=neighbors.set(i,edge.b);
        neighbors=neighbors.set(j,edge.a);
        weights=weights.set(i,edge.weight);
        weights=weights.set(j,edge.weight);
        cursor=cursor.set(edge.a,i+1);
        cursor=cursor.set(edge.b,j+1);
    }
    return Graph{offset:plan.offset,ids:neighbors.freeze(),weights:weights.freeze(),totals:plan.totals};
}
record Pair {u:f64,v:f64,}
fn neighbor(j:u32,g:Graph,field:Field,sum:Pair)->Pair {
    let k=g.ids.at_or(j,0);
    let w=g.weights.at_or(j,0f64);
    return Pair{u:sum.u+field.u.at_or(k,0f64)*w,v:sum.v+field.v.at_or(k,0f64)*w};
}
fn react(i:u32,weight:f64,g:Graph,controls:Controls,field:Field)->Pair {
    let start=g.offset.at_or(i,0);
    let size=g.offset.at_or(i+1,0)-start;
    let sum=repeat_until(size,Pair{u:0f64,v:0f64},fn(x)=>false,
        fn(j)=>fn(x)=>neighbor(start+j,g,field,x));
    let a=field.u.at_or(i,0f64);
    let b=field.v.at_or(i,0f64);
    let lapU=if weight>0f64 {sum.u/weight-a} else {0f64};
    let lapV=if weight>0f64 {sum.v/weight-b} else {0f64};
    let reaction=a*b*b;
    let feed=controls.feed.at_or(i,0f64);
    let kill=controls.kill.at_or(i,0f64);
    return Pair{
        u:saturate(a+controls.dt*(controls.du*lapU-reaction+feed*(1f64-a))),
        v:saturate(b+controls.dt*(controls.dv*lapV+reaction-(feed+kill)*b))};
}
fn wave(g:Graph,controls:Controls,field:Field)->Field {
    var u:Buffer<f64>=Buffer.empty();
    var v:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for weight in g.totals {
        let result=react(i,weight,g,controls,field);
        u=u.push(result.u);
        v=v.push(result.v);
        i=i+1;
    }
    return Field{u:u.freeze(),v:v.freeze()};
}
pub fn solve(initial:Field,links:List<Link>,controls:Controls,steps:u32)->Field {
    let g=graph(length(initial.u),links);
    return repeat_until(steps,initial,fn(s)=>false,fn(i)=>fn(s)=>wave(g,controls,s));
}
pub fn gridPoints(width:u32,height:u32)->List<List<u32>> {
    return ids(width*height).map(fn(i)=>[rem_or(i,width,0),quot_or(i,width,0)]);
}
pub fn gridLinks(width:u32,height:u32,wrap:Bool,allowed:List<Bool>)->List<Link> {
    var result:Buffer<Link>=Buffer.empty();
    for i in ids(width*height) {
        if allowed.at_or(i,false) {
            let x=rem_or(i,width,0);
            let y=quot_or(i,width,0);
            for j in 0..4 {
                let a=if j==3 {x} else {if j==1 {x+1} else {x+2}};
                let b=if j==0 {y} else {y+1};
                if wrap || (a>0 && a<=width && b<height) {
                    let k=rem_or(b,height,0)*width+rem_or(a+width-1,width,0);
                    if allowed.at_or(k,false) {
                        let w=if j<2 {4f64} else {1f64};
                        result=result.push(Link{a:i,b:k,weight:w});
                    }
                }
            }
        }
    }
    return result.freeze();
}
fn isCenter(width:u32,height:u32,grid:Bool,i:u32)->Bool {
    let n=width*height;
    let cx=floor(f64_from_u32(width)/2f64);
    let cy=floor(f64_from_u32(height)/2f64);
    let radius=m.max(1f64,m.min(4f64,floor(m.min(f64_from_u32(width),f64_from_u32(height))/7f64)));
    let dx=f64_from_u32(rem_or(i,width,0))-cx;
    let dy=f64_from_u32(quot_or(i,width,0))-cy;
    return if grid {m.hypot_all([dx,dy])<=radius} else {i==quot_or(n,2,0)};
}
pub fn initial(width:u32,height:u32,grid:Bool,allowed:List<Bool>,spots:List<u32>,explicit:Bool,seed:u32,tag:List<u32>)->Field {
    let h=hashes.signature(tag,seed);
    let origin=if h==0 {1} else {h};
    let n=width*height;
    var marked:Buffer<Bool>=buffer_fill(n,false);
    for spot in spots {marked=marked.set(spot,true);}
    var draws:u32=0;
    var u:Buffer<f64>=Buffer.empty();
    var v:Buffer<f64>=Buffer.empty();
    for i in ids(n) {
        let active=if explicit {marked.at_or(i,false)} else {isCenter(width,height,grid,i)};
        if allowed.at_or(i,true) && active {
            let a=noise.fraction(noise.random_word(origin,draws));
            let b=noise.fraction(noise.random_word(origin,draws+1));
            draws=draws+2;
            u=u.push(0.48f64+0.04f64*a);
            v=v.push(if grid {0.28f64+0.03f64*b} else {0.24f64+0.025f64*b});
        } else {
            u=u.push(1f64);
            v=v.push(0f64);
        }
    }
    return Field{u:u.freeze(),v:v.freeze()};
}
