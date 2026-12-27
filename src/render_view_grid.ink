module Studio.RenderViewGrid;

// A regular source lattice decimated in four successive bands. The inner
// pitch is one source sample. Each break names the last vertex at the
// previous pitch. The formula is continuous even at a shortened edge cell.
record Bands {a:f64,b:f64,c:f64,d:f64,p:f64,q:f64,r:f64,s:f64,}
fn extra(v:f64)->f64 {return choose(v>0f64,v,0f64);}
pub fn bandDistanceCpu(g:Bands,i:f64)->f64 {
    return i+extra(i-g.a)*(g.p-1f64)+extra(i-g.b)*(g.q-g.p)+
        extra(i-g.c)*(g.r-g.q)+extra(i-g.d)*(g.s-g.r);
}
pub fn bandIndexCpu(g:Bands,x:f64,edge:f64)->f64 {
    let b=g.a+(g.b-g.a)*g.p;
    let c=b+(g.c-g.b)*g.q;
    let d=c+(g.d-g.c)*g.r;
    if x<=g.a {return x;}
    let at=if x<=b {g.a+f64_div(x-g.a,g.p)} else {
        if x<=c {g.b+f64_div(x-b,g.q)} else {
            if x<=d {g.c+f64_div(x-c,g.r)} else {g.d+f64_div(x-d,g.s)}
        }
    };
    let i=floor(at);
    let lo=bandDistanceCpu(g,i);
    let hi=bandDistanceCpu(g,i+1f64);
    if hi<=edge || edge<=lo {return at;}
    return i+f64_div(x-lo,edge-lo);
}

graphics {
    record ViewBands {breaks:Vec4<f32>,pitches:Vec4<f32>,}
    fn bandDistance(g:ViewBands,i:f32)->f32 {
        let extra=max(Vec4<f32>(i)-g.breaks,Vec4<f32>(0.0));
        return i+dot(extra,g.pitches-Vec4<f32>(1.0,g.pitches.xyz));
    }
    // Map a distance from the central knot back into draw coordinates.
    // Clamp the final interpolation interval, not just the height fetch:
    // this keeps projected contacts on the rendered outermost triangle.
    fn bandIndex(g:ViewBands,x:f32,edge:f32)->f32 {
        let k=g.breaks;
        if x<=k.x {return x;}
        let p=g.pitches;
        let b=k.x+(k.y-k.x)*p.x;
        let c=b+(k.z-k.y)*p.y;
        let d=c+(k.w-k.z)*p.z;
        var at=k.x+(x-k.x)/p.x;
        if x>b {at=k.y+(x-b)/p.y;}
        if x>c {at=k.z+(x-c)/p.z;}
        if x>d {at=k.w+(x-d)/p.w;}
        if x+p.w<=edge {return at;}
        let i=floor(at);
        let lo=bandDistance(g,i);
        let hi=bandDistance(g,i+1.0);
        if hi<=edge || edge<=lo {return at;}
        return i+(x-lo)/(edge-lo);
    }
}
