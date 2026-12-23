module StudioFootprintFields;
import "geometry_math.ink" as m;
import "rig.ink" as r;
record UV {x:f64,y:f64,}
fn uv(x:f64,y:f64)->UV {return UV{x:x,y:y};}
fn none()->UV {return uv(0f64,0f64);}
fn steps(count:u32)->List<u32> {return buffer_fill(count,0).freeze().map_indexed(fn(i)=>fn(v)=>i);}
record Style {matrix:List<f64>,reach:f64,}
pub fn style(angle:f64,x:f64,y:f64,softness:f64)->Style {
    let c=m.cos(angle);
    let s=m.sin(angle);
    return Style{matrix:[c/x,s/x,-s/y,c/y],reach:1.1774100225154747f64*sqrt(2f64)*r.max(x,y)*(1f64+softness)};
}
fn vertex(angle:f64,radius:f64)->UV {return uv(m.cos(angle)*radius,m.sin(angle)*radius);}
pub fn star(tips:u32,inner:f64)->List<UV> {
    let pi=3.141592653589793f64;
    return steps(tips*2).map(fn(i)=>vertex(-pi/2f64+f64_from_u32(i)*pi/f64_from_u32(tips),if (i&1)==0 {1f64} else {inner}));
}
fn next(s:u32)->u32 {return s*1664525+1013904223;}
pub fn chip(seed:u32)->List<UV> {
    var s:u32=seed^2654435769;
    var v:Buffer<UV>=Buffer.empty();
    for i in 0..7 {
        s=next(s);
        let a=(f64_from_u32(i)+f64_from_u32(s)/4294967296f64*0.35f64)*3.141592653589793f64*2f64/7f64;
        s=next(s);
        v=v.push(vertex(a,0.65f64+f64_from_u32(s)/4294967296f64*0.35f64));
    }
    return v.freeze();
}
pub fn area(points:List<UV>)->f64 {
    var sum:f64=0f64;
    var i:u32=0;
    for p in points {
        let q=points.at_or(rem_or(i+1,length(points),0),none());
        sum=sum+p.x*q.y-p.y*q.x;
        i=i+1;
    }
    return m.abs(sum);
}
fn polygon(vertices:List<UV>,x:f64,y:f64)->f64 {
    var a:UV=vertices.at_or(length(vertices)-1,none());
    var best:f64=1e12f64;
    var inside:Bool=false;
    for b in vertices {
        let dx=b.x-a.x;
        let dy=b.y-a.y;
        let d=dx*dx+dy*dy;
        let t=r.sat(((x-a.x)*dx+(y-a.y)*dy)/(if d==0f64 {1f64} else {d}));
        let u=x-a.x-t*dx;
        let v=y-a.y-t*dy;
        best=r.min(best,u*u+v*v);
        if (a.y>y)!=(b.y>y)&&x<dx*(y-a.y)/dy+a.x {inside=!inside;}
        a=b;
    }
    return if inside {-sqrt(best)} else {sqrt(best)};
}
fn coord(i:u32)->f64 {return f64_from_u32(i)/127f64*3f64-1.5f64;}
fn distance(vertices:List<UV>,x:f64,y:f64)->f64 {
    if length(vertices)==0 {return m.len(r.point(x,y,0f64))-1f64;}
    return polygon(vertices,x,y);
}
pub fn tile(vertices:List<UV>)->List<f64> {
    return steps(16384).map(fn(i)=>distance(vertices,coord(i&127),coord(quot_or(i,128,0))));
}

// Lower envelope of squared-distance parabolas along each scanline.
record Site {x:f64,y:f64,start:f64,}
fn missing()->Site {return Site{x:0f64,y:0f64,start:1e18f64};}
fn crossing(v:Site,x:f64,y:f64)->f64 {return (y+x*x-(v.y+v.x*v.x))/(2f64*x-2f64*v.x);}
fn insert(stack:List<Site>,x:f64,y:f64)->List<Site> {
    let k=repeat_until(length(stack),length(stack),fn(i)=>i==0||crossing(stack.at_or(i-1,missing()),x,y)>stack.at_or(i-1,missing()).start,
        fn(j)=>fn(i)=>i-1);
    let z=if k==0 {-1e18f64} else {crossing(stack.at_or(k-1,missing()),x,y)};
    return stack.take(k).concat([Site{x:x,y:y,start:z}]);
}
fn pass(input:List<f64>,start:u32,stride:u32,rows:List<u32>,initial:Buffer<f64>)->Buffer<f64> {
    var stack:List<Site>=[];
    for i in rows {stack=insert(stack,f64_from_u32(i),input.at_or(start+i*stride,0f64));}
    var out:Buffer<f64>=initial;
    var k:u32=0;
    for q in rows {
        let x=f64_from_u32(q);
        k=repeat_until(128,k,fn(j)=>stack.at_or(j+1,missing()).start>=x,fn(i)=>fn(j)=>j+1);
        let v=stack.at_or(k,missing());
        out=out.push((x-v.x)*(x-v.x)+v.y);
    }
    return out;
}
fn edt(input:List<f64>)->List<f64> {
    let rows=steps(128);
    var temp:Buffer<f64>=Buffer.empty();
    for y in rows {temp=pass(input,y*128,1,rows,temp);}
    let field=temp.freeze();
    var result:Buffer<f64>=Buffer.empty();
    for x in rows {result=pass(field,x,128,rows,result);}
    return result.freeze();
}
fn inside(alpha:List<u32>,w:u32,h:u32,i:u32)->Bool {
    let x=floor((coord(i&127)+1f64)*0.5f64*f64_from_u32(w));
    let y=floor((1f64-coord(quot_or(i,128,0)))*0.5f64*f64_from_u32(h));
    if x<0f64||y<0f64||x>=f64_from_u32(w)||y>=f64_from_u32(h) {return false;}
    return alpha.at_or(m.unsigned(y)*w+m.unsigned(x),0)>=128;
}
fn signed(on:Bool,a:List<f64>,b:List<f64>,i:u32)->f64 {
    let j=(i&127)*128+quot_or(i,128,0);
    let d=if on {-(sqrt(b.at_or(j,0f64))-0.5f64)} else {sqrt(a.at_or(j,0f64))-0.5f64};
    return d*3f64/127f64;
}
pub fn mask(alpha:List<u32>,w:u32,h:u32)->List<f64> {
    let bits=steps(16384).map(fn(i)=>inside(alpha,w,h,i));
    let a=edt(bits.map(fn(on)=>if on {0f64} else {1e12f64}));
    let b=edt(bits.map(fn(on)=>if on {1e12f64} else {0f64}));
    return bits.map_indexed(fn(i)=>fn(on)=>signed(on,a,b,i));
}

pub fn validIndex(ids:List<u32>,limit:u32)->Bool {
    var ok:Bool=true;
    for i in ids {if i>limit {ok=false;}}
    return ok;
}
pub fn validFrames(frames:List<f64>)->Bool {
    var ok:Bool=true;
    for v in frames {if !is_finite(v)||m.abs(v)>1e6f64 {ok=false;}}
    return ok;
}
pub fn pick(ids:List<u32>,selection:List<u32>)->List<u32> {
    return selection.map(fn(i)=>ids.at_or(i,0));
}
pub fn gather(frames:List<f64>,selection:List<u32>)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for i in selection {
        for k in 0..6 {out=out.push(frames.at_or(i*6+k,0f64));}
    }
    return out.freeze();
}
pub fn renderRows(ids:List<u32>,frames:List<f64>,count:u32)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for i in steps(count) {
        out=out.push(f64_from_u32(ids.at_or(i,0)));
        var present:Bool=false;
        for k in 0..6 {
            let v=frames.at_or(i*6+k,0f64);
            if v!=0f64 {present=true;}
            out=out.push(v);
        }
        out=out.push(if present {1f64} else {0f64});
    }
    return out.freeze();
}
record Run {first:u32,end:u32,id:u32,}
pub fn runs(ids:List<u32>,count:u32,frames:Bool)->List<Run> {
    var first:u32=0;
    var out:Buffer<Run>=Buffer.empty();
    for i in steps(count) {
        let id=ids.at_or(i,0);
        if frames||i+1==count||ids.at_or(i+1,0)!=id {
            out=out.push(Run{first:first,end:i+1,id:id});
            first=i+1;
        }
    }
    return out.freeze();
}
pub fn sameRun(framed:Bool,previous:Bool,end:f64,first:f64,id:u32,last:u32)->Bool {
    return !framed&&!previous&&end==first&&id==last;
}
pub fn assign(ids:List<u32>,selection:List<u32>,id:u32)->List<u32> {
    var values:Buffer<u32>=buffer(ids);
    for i in selection {values=values.set(i,id);}
    return values.freeze();
}
pub fn dimensions(count:f64)->UV {
    let cols=r.min(8f64,r.max(1f64,count));
    return uv(cols,r.max(1f64,ceil(count/cols)));
}
// Emit bounded runs for host array copies, including reversed and duplicate rows.
record Slice {first:u32,end:u32,dest:u32,}
pub fn selection(rows:List<u32>)->List<Slice> {
    var runs:Buffer<Slice>=Buffer.empty();
    var dest:u32=0;
    var i:u32=0;
    for row in rows {
        if i+1==length(rows)||rows.at_or(i+1,0)!=row+1 {
            runs=runs.push(Slice{first:rows.at_or(dest,0),end:row+1,dest:dest});
            dest=i+1;
        }
        i=i+1;
    }
    return runs.freeze();
}
