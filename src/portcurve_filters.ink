module StudioCorrelation;
import "js_math.ink" as m;
import "js_number.ink" as js;

record Spectrum {real:List<f64>,imag:List<f64>,}
record Complex {r:f64,j:f64,}
record Layout {w:u32,h:u32,}
fn ids(n:u32)->List<u32> {return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(v)=>i);}
fn zero()->Complex {return Complex{r:0f64,j:0f64};}
fn multiply(a:Complex,b:Complex)->Complex {
    return Complex{r:a.r*b.r-a.j*b.j,j:a.r*b.j+a.j*b.r};
}
fn wrapped(i:f64,n:u32)->u32 {return js.uint32(wrap(i,f64_from_u32(n)));}
pub fn kernel(g:Layout,taps:List<List<f64>>)->Spectrum {
    var plane:Buffer<f64>=buffer_fill(g.w*g.h,0f64);
    for tap in taps {
        let x=wrapped(-tap.at_or(0,0f64),g.w);
        let y=wrapped(-tap.at_or(1,0f64),g.h);
        let index=y*g.w+x;
        let value=plane.at_or(index,0f64)+tap.at_or(2,0f64);
        plane=plane.set(index,value);
    }
    return forward(g,plane.freeze());
}
record Index {src:u32,dst:u32,}
fn pad(size:u32,padded:u32,halo:u32)->List<Index> {
    var out:Buffer<Index>=Buffer.empty();
    for i in ids(size+2*halo) {
        let p=f64_from_u32(i)-f64_from_u32(halo);
        out=out.push(Index{src:wrapped(p,size),dst:wrapped(p,padded)});
    }
    return out.freeze();
}
pub fn spectrum(g:Layout,view:Layout,halo:Layout,values:List<f64>)->Spectrum {
    let columns=pad(view.w,g.w,halo.w);
    let rows=pad(view.h,g.h,halo.h);
    var plane:Buffer<f64>=buffer_fill(g.w*g.h,0f64);
    for y in rows {
        for x in columns {
            plane=plane.set(y.dst*g.w+x.dst,values.at_or(y.src*view.w+x.src,0f64));
        }
    }
    return forward(g,plane.freeze());
}
fn value(s:Spectrum,i:u32)->Complex {return Complex{r:s.real.at_or(i,0f64),j:s.imag.at_or(i,0f64)};}
fn reverse(n:u32)->List<u32> {
    var out:Buffer<u32>=buffer_fill(n,0);
    for i in ids(n) {let prior=out.at_or(wrapping_shr(i,1),0);out=out.set(i,wrapping_shr(prior,1) | ((i & 1)*wrapping_shr(n,1)));}
    return out.freeze();
}
fn root(i:u32,n:u32,sign:f64)->Complex {
    let angle=6.283185307179586f64*f64_from_u32(i)/f64_from_u32(n);
    return Complex{r:m.cos(angle),j:sign*m.sin(angle)};
}
record Pair {a:u32,b:u32,root:Complex,}
fn butterflies(n:u32,span:u32,roots:List<Complex>)->List<Pair> {
    let width=quot_or(span,2,0);
    let spacing=quot_or(n,span,0);
    var out:Buffer<Pair>=Buffer.empty();
    for k in ids(quot_or(n,2,0)) {
        let j=rem_or(k,width,0);
        let a=quot_or(k,width,0)*span+j;
        out=out.push(Pair{a:a,b:a+width,root:roots.at_or(j*spacing,zero())});
    }
    return out.freeze();
}
record Plan {permutation:List<u32>,stages:List<List<Pair>>,}
fn plan(n:u32,sign:f64)->Plan {
    let roots=ids(quot_or(n,2,0)).map(fn(i)=>root(i,n,sign));
    var stages:Buffer<List<Pair>>=Buffer.empty();
    var span:u32=2;
    // 512 cells plus two halos of at most 64 samples pad to at most 1024.
    for level in 0..10 {
        if span<=n {stages=stages.push(butterflies(n,span,roots));}
        span=span*2;
    }
    return Plan{permutation:reverse(n),stages:stages.freeze()};
}
fn axis(source:List<Complex>,layout:Plan)->List<Complex> {
    var data:Buffer<Complex>=Buffer.empty();
    for i in layout.permutation {data=data.push(source.at_or(i,zero()));}
    for pairs in layout.stages {
        for pair in pairs {
            let v=data.at_or(pair.a,zero());
            let p=multiply(data.at_or(pair.b,zero()),pair.root);
            data=data.set(pair.b,Complex{r:v.r-p.r,j:v.j-p.j});
            data=data.set(pair.a,Complex{r:v.r+p.r,j:v.j+p.j});
        }
    }
    return data.freeze();
}
fn transpose(rows:List<List<Complex>>,w:u32)->List<List<Complex>> {
    return ids(w).map(fn(i)=>rows.map(fn(row)=>row.at_or(i,zero())));
}
fn transform(source:List<List<Complex>>,g:Layout,sign:f64)->List<List<Complex>> {
    let horizontal=plan(g.w,sign);
    let vertical=plan(g.h,sign);
    let rows=source.map(fn(row)=>axis(row,horizontal));
    let columns=transpose(rows,g.w).map(fn(col)=>axis(col,vertical));
    return transpose(columns,g.h);
}
pub fn forward(g:Layout,values:List<f64>)->Spectrum {
    let xs=ids(g.w);
    let input=ids(g.h).map(fn(y)=>xs.map(fn(x)=>Complex{r:values.at_or(y*g.w+x,0f64),j:0f64}));
    let output=transform(input,g,-1f64);
    var re:Buffer<f64>=Buffer.empty();
    var im:Buffer<f64>=Buffer.empty();
    for row in output {for a in row {re=re.push(a.r);im=im.push(a.j);}}
    return Spectrum{real:re.freeze(),imag:im.freeze()};
}
pub fn correlate(g:Layout,view:Layout,source:Spectrum,kernel:Spectrum)->List<f64> {
    let xs=ids(g.w);
    let input=ids(g.h).map(fn(y)=>xs.map(fn(x)=>multiply(value(source,y*g.w+x),value(kernel,y*g.w+x))));
    let output=transform(input,g,1f64);
    let divisor=f64_from_u32(g.w*g.h);
    var out:Buffer<f64>=Buffer.empty();
    for y in ids(view.h) {
        let row=output.at_or(y,[]);
        for x in ids(view.w) {out=out.push(row.at_or(x,zero()).r/divisor);}
    }
    return out.freeze();
}
fn wrap(x:f64,n:f64)->f64 {return js.remainder(js.remainder(x,n)+n,n);}
fn offset(x:f64,n:f64,periodic:Bool)->f64 {
    return if periodic {m.abs(wrap(x+n/2f64,n)-n/2f64)} else {m.abs(x)};
}
record Brush {x:f64,y:f64,radius:f64,periodic:Bool,flat:Bool,replace:Bool,}
fn apply(g:Layout,b:Brush,i:u32,before:f64,value:f64,coverage:f64,blocked:u32)->f64 {
    if blocked==1 || coverage==0f64 {return before;}
    let dy=offset(f64_from_u32(quot_or(i,g.w,0))-b.y,f64_from_u32(g.h),b.periodic);
    let dx=offset(f64_from_u32(rem_or(i,g.w,0))-b.x,f64_from_u32(g.w),b.periodic);
    let d=m.hypot_all([dy,dx])/b.radius;
    if d>1f64 {return before;}
    let amount=coverage*(if b.flat {1f64} else {(1f64-d)*(1f64-d)*(1f64+2f64*d)});
    let delta=if b.replace {value-before} else {value};
    return m.max(0f64,m.min(1f64,before+amount*delta));
}
pub fn inject(g:Layout,b:Brush,current:List<f64>,value:f64,coverage:List<f64>,blocked:List<u32>)->List<f64> {
    return current.map_indexed(fn(i)=>fn(x)=>apply(g,b,i,x,value,coverage.at_or(i,0f64),blocked.at_or(i,0)));
}
pub fn blend(before:f64,after:f64,coverage:f64)->f64 {
    return before+coverage*(m.max(0f64,m.min(1f64,after))-before);
}
pub fn bilinear(tx:f64,ty:f64,a:f64,b:f64,c:f64,d:f64)->f64 {
    return (1f64-ty)*((1f64-tx)*a+tx*b)+ty*((1f64-tx)*c+tx*d);
}
pub fn normalize(weights:List<f64>,mode:u32)->List<f64> {
    var total:f64=0f64;
    var norm:f64=0f64;
    for x in weights {norm=norm+m.abs(x);total=total+x;}
    let divisor=if mode==0 {total} else {if mode==1 {norm} else {1f64}};
    if norm<=0f64 || !is_finite(norm/divisor) || divisor==0f64 || norm/m.abs(divisor)>1000000f64 {return [];}
    return weights.map(fn(x)=>x/divisor);
}
