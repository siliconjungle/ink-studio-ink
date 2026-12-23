module StudioPortfieldTechnical;
import "geometry_profile.ink" as g;
import "js_math.ink" as m;
import "js_number.ink" as n;
record Line {a:g.UV,b:g.UV,major:Bool,}
fn step(p:g.UV,d:g.UV,k:f64)->g.UV {return g.uv(p.x+d.x*k,p.y+d.y*k);}
pub fn unit(x:f64,y:f64)->g.UV {
    let h=m.hypot(x,y);
    return g.uv(x/h,y/h);
}
pub fn arrow(a:g.UV,b:g.UV,w:f64,h:f64)->List<g.UV> {
    let dx=b.x-a.x;
    let dy=b.y-a.y;
    let len=m.hypot(dx,dy);
    if len<=1e-8f64 {return [];}
    if h<=1e-8f64 {return [a,b];}
    let size=m.min(len*0.75f64,h);
    let base=step(b,g.uv(dx/len,dy/len),-size);
    let side=g.uv(-(dy/len),dx/len);
    let half=w*0.5f64*(size/h);
    return [a,base,b,step(base,side,half),step(base,side,-half)];
}
pub fn grid(origin:g.UV,u:g.UV,v:g.UV,spacing:f64,span:f64,count:u32,major:u32)->List<Line> {
    var out:Buffer<Line>=Buffer.empty();
    for i in g.indices(count+1) {
        let p=step(origin,u,f64_from_u32(i)*spacing);
        out=out.push(Line{a:p,b:step(p,v,span),major:i==count || rem_or(i,major,0)==0});
    }
    return out.freeze();
}
pub fn rays(origin:g.UV,u:g.UV,v:g.UV,start:f64,span:f64,low:f64,high:f64,count:u32)->List<Line> {
    var out:Buffer<Line>=Buffer.empty();
    let tau=6.283185307179586f64;
    let delta=if m.abs(span)>=tau-1e-10f64 {m.sign(span)*tau/f64_from_u32(count)} else {span/f64_from_u32(count-1)};
    for i in g.indices(count) {
        let a=start+f64_from_u32(i)*delta;
        let c=m.cos(a);
        let s=m.sin(a);
        let axis=g.uv(u.x*c+v.x*s,u.y*c+v.y*s);
        out=out.push(Line{a:step(origin,axis,low),b:step(origin,axis,high),major:false});
    }
    return out.freeze();
}
record Grid {p:g.UV,u:g.UV,v:g.UV,s:f64,t:f64,}
fn at(grid:Grid,x:f64,y:f64)->g.UV {return step(step(grid.p,grid.u,x*grid.s),grid.v,y*grid.t);}
pub fn marks(grid:Grid,x:f64,y:f64,size:f64)->List<Line> {
    let p=at(grid,x,y);
    let k=size*0.5f64;
    return [Line{a:step(p,grid.u,-k),b:step(p,grid.u,k),major:true},
            Line{a:step(p,grid.v,-k),b:step(p,grid.v,k),major:true}];
}
fn cut(spans:List<g.UV>,start:f64,end:f64)->List<g.UV> {
    var out:Buffer<g.UV>=Buffer.empty();
    for span in spans {
        if end<=span.x || start>=span.y {out=out.push(span);}
        else {
            if span.x<start {out=out.push(g.uv(span.x,start));}
            if span.y>end {out=out.push(g.uv(end,span.y));}
        }
    }
    return out.freeze();
}
record Omit {x:f64,y:f64,w:f64,h:f64,}
fn point(grid:Grid,u:Bool,x:f64,y:f64)->g.UV {return if u {at(grid,x,y)} else {at(grid,y,x)};}
fn segment(grid:Grid,u:Bool,k:f64,a:f64,b:f64)->Line {
    return Line{a:point(grid,u,a,k),b:point(grid,u,b,k),major:false};
}
pub fn guide(grid:Grid,u:Bool,k:f64,a:f64,b:f64,on:f64,off:f64,omit:List<Omit>)->List<Line> {
    var spans:List<g.UV>=[g.uv(a,b)];
    for rect in omit {
        let start=if u {rect.x} else {rect.y};
        let end=start+(if u {rect.w} else {rect.h});
        let near=if u {rect.y} else {rect.x};
        let far=near+(if u {rect.h} else {rect.w});
        if k>near && k<far {spans=cut(spans,start,end);}
    }
    var out:Buffer<Line>=Buffer.empty();
    let period=on+off;
    for span in spans {
        if on==0f64 {out=out.push(segment(grid,u,k,span.x,span.y));}
        else {
            let first=floor((span.x-a)/period);
            let count=ceil((span.y-a)/period)-first;
            for i in g.indices(n.uint32(count)) {
                let start=a+(first+f64_from_u32(i))*period;
                let lo=m.max(span.x,start);
                let hi=m.min(span.y,start+on);
                if hi>lo {out=out.push(segment(grid,u,k,lo,hi));}
            }
        }
    }
    return out.freeze();
}

record Bounds {x:f64,y:f64,right:f64,bottom:f64,}
pub fn clip(x:f64,y:f64,right:f64,bottom:f64,w:f64,h:f64)->Bounds {
    return Bounds{x:m.max(0f64,floor(x)),y:m.max(0f64,floor(y)),right:m.min(w,ceil(right)),bottom:m.min(h,ceil(bottom))};
}
pub fn lineBox(ax:f64,ay:f64,bx:f64,by:f64,start:f64,end:f64)->Bounds {
    let reach=m.max(start,end)+0.5f64;
    return Bounds{x:m.min(ax,bx)-reach,y:m.min(ay,by)-reach,right:m.max(ax,bx)+reach,bottom:m.max(ay,by)+reach};
}
// Sign-aware ordering permits the integer radix sort to preserve binary64 positions.
fn sortable(x:f64)->u64 {
    let bits=f64_bits(x);
    return if bits>=9223372036854775808 {bits^18446744073709551615} else {bits^9223372036854775808};
}
fn coordinate(key:u64)->f64 {
    return f64_from_bits(if key>=9223372036854775808 {key^9223372036854775808} else {key^18446744073709551615});
}
fn intersections(edges:List<g.Edge>,at:f64)->List<f64> {
    var out:Buffer<u64>=Buffer.empty();
    for e in edges {
        if (e.a.y>at)!=(e.b.y>at) {out=out.push(sortable(e.a.x+e.dx*(at-e.a.y)/e.dy));}
    }
    return out.freeze().sort().map(fn(key)=>coordinate(key));
}
fn cover(buffer:Buffer<f64>,x0:f64,x1:f64,left:f64,right:f64)->Buffer<f64> {
    let start=m.max(x0,floor(left));
    let end=m.min(x1,ceil(right));
    var row:Buffer<f64>=buffer;
    for i in g.indices(n.uint32(m.max(0f64,end-start))) {
        let x=start+f64_from_u32(i);
        let index=n.uint32(x-x0);
        let prior=row.at_or(index,0f64);
        let delta=m.max(0f64,m.min(x+1f64,right)-m.max(x,left))*0.25f64;
        row=row.set(index,m.fround(prior+delta));
    }
    return row;
}
pub fn edges(rings:List<List<g.UV>>)->List<g.Edge> {return g.edges(rings);}
pub fn scan(edges:List<g.Edge>,x0:f64,x1:f64,y:f64)->List<f64> {
    var row:Buffer<f64>=buffer_fill(n.uint32(x1-x0),0f64);
    for sub in g.indices(4) {
        let at=y+(f64_from_u32(sub)+0.5f64)/4f64;
        let points=intersections(edges,at);
        for i in g.indices(quot_or(length(points),2,0)) {
            row=cover(row,x0,x1,points.at_or(2*i,0f64),points.at_or(2*i+1,0f64));
        }
    }
    return row.freeze().map(fn(x)=>m.max(0f64,m.min(1f64,x)));
}
