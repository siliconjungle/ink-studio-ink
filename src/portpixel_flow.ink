module StudioOpticalFlow;
import "js_number.ink" as n;
import "js_math.ink" as m;
import "portpixel_core.ink" as uv;
record Plane { w:u32,h:u32,data:List<f64>, }
record Level { first:Plane,second:Plane,scale:f64, }
record Options { radius:f64,iterations:u32,regularization:f64,limit:f64,search:u32,levels:u32, }
record Vector { x:f64,y:f64, }
fn zero()->Vector { return Vector{x:0f64,y:0f64}; }
fn ticks(count:u32)->List<u32> { let z:u32=0; return buffer_fill(count,z).freeze(); }
fn clamp(x:f64,hi:f64)->f64 { return m.max(0f64,m.min(x,hi)); }
pub fn intensity(values:List<f64>,data:List<f64>,channels:u32,mask:Bool,lo:f64,hi:f64)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for v in values {
        i=i+channels;
        let alpha=if mask { clamp(data.at_or(i-1,0f64)/255f64,1f64) } else { 1f64 };
        out=out.push(m.fround(clamp((v-lo)/(hi-lo),1f64)*alpha));
    }
    return out.freeze();
}
fn tap(p:Plane,x:f64,y:f64)->f64 {
    let u=n.uint32(clamp(x,f64_from_u32(p.w-1)));
    let v=n.uint32(clamp(y,f64_from_u32(p.h-1)));
    return p.data.at_or(v*p.w+u,0f64);
}
fn sample(p:Plane,x:f64,y:f64,stride:u32,ch:u32)->f64 {
    let a=clamp(x,f64_from_u32(p.w-1));
    let b=clamp(y,f64_from_u32(p.h-1));
    let u=n.uint32(a);
    let v=n.uint32(b);
    let index=(v*p.w+u)*stride+ch;
    let r=if u+1<p.w { stride } else { 0 };
    let d=if v+1<p.h { p.w*stride } else { 0 };
    return uv.bilinear(p.data.at_or(index,0f64),p.data.at_or(index+r,0f64),
        p.data.at_or(index+d,0f64),p.data.at_or(index+d+r,0f64),a-floor(a),b-floor(b));
}
fn blur(p:Plane,horizontal:Bool)->Plane {
    let w=if horizontal { quot_or(p.w+1,2,0) } else { p.w };
    let h=if horizontal { p.h } else { quot_or(p.h+1,2,0) };
    var data:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for tick in ticks(w*h) {
        let x=f64_from_u32(rem_or(i,w,0));
        let y=f64_from_u32(quot_or(i,w,0));
        var sum:f64=0f64;
        var offset:f64= -2f64;
        for k in [1f64,4f64,6f64,4f64,1f64] {
            sum=sum+k*(if horizontal { tap(p,2f64*x+offset,y) } else { tap(p,x,2f64*y+offset) });
            offset=offset+1f64;
        }
        data=data.push(m.fround(sum/16f64));
        i=i+1;
    }
    return Plane{w:w,h:h,data:data.freeze()};
}
fn down(p:Plane)->Plane { return blur(blur(p,true),false); }
record Candidate { v:Vector,cost:f64, }
fn missing()->Candidate { return Candidate{v:zero(),cost:m.infinity()}; }
fn registration_cost(l:Level,v:Vector)->f64 {
    let w=f64_from_u32(l.first.w);
    let h=f64_from_u32(l.first.h);
    let step=m.max(1f64,floor(sqrt(w*h/1600f64)));
    let cols=ceil(m.max(0f64,w-m.abs(v.x))/step);
    let rows=ceil(m.max(0f64,h-m.abs(v.y))/step);
    if cols*rows<ceil(w/step)*ceil(h/step)*0.45f64 { return m.infinity(); }
    let width=n.uint32(cols);
    var error:f64=0f64;
    var i:u32=0;
    for tick in ticks(n.uint32(rows*cols)) {
        let x=m.max(0f64,-v.x)+f64_from_u32(rem_or(i,width,0))*step;
        let y=m.max(0f64,-v.y)+f64_from_u32(quot_or(i,width,0))*step;
        let delta=tap(l.first,x,y)-tap(l.second,x+v.x,y+v.y);
        error=error+delta*delta;
        i=i+1;
    }
    return error/(cols*rows)+(v.x*v.x+v.y*v.y)*0.000002f64;
}
// Only the eight best unique offsets seed each finer search. Entries
// discarded at a prior scale cannot displace the retained candidates.
fn rank(old:List<Candidate>,l:Level,v:Vector,limit:f64)->List<Candidate> {
    if v.x*v.x+v.y*v.y>limit*limit { return old; }
    var seen:Bool=false;
    for c in old { if c.v.x==v.x && c.v.y==v.y { seen=true; } }
    if seen { return old; }
    let cost=registration_cost(l,v);
    if cost>=old.at_or(7,missing()).cost { return old; }
    var out:Buffer<Candidate>=Buffer.empty();
    var added:Bool=false;
    for c in old {
        if !added && cost<c.cost { out=out.push(Candidate{v:v,cost:cost}); added=true; }
        if out.len()<8 { out=out.push(c); }
    }
    if !added { out=out.push(Candidate{v:v,cost:cost}); }
    return out.freeze();
}
fn offsets(reach:u32,spacing:f64)->List<Vector> {
    let side=reach*2+1;
    return ticks(side*side).map_indexed(fn(i)=>fn(t)=>Vector{
        x:(f64_from_u32(rem_or(i,side,0))-f64_from_u32(reach))*spacing,
        y:(f64_from_u32(quot_or(i,side,0))-f64_from_u32(reach))*spacing});
}
fn register(l:Level,o:Options,scale:f64)->Vector {
    if o.search==0 { return zero(); }
    var ranked:List<Candidate>=[];
    for v in offsets(o.search,scale) { ranked=rank(ranked,l,v,o.limit); }
    var spacing:f64=scale;
    for tick in 0..6 {
        if spacing>1f64 {
            spacing=spacing/2f64;
            let seeds=ranked;
            for c in seeds {
                for d in offsets(1,spacing) {
                    ranked=rank(ranked,l,Vector{x:c.v.x+d.x,y:c.v.y+d.y},o.limit);
                }
            }
        }
    }
    return ranked.at_or(0,missing()).v;
}
record Pixel { x:f64,y:f64,value:f64,dx:f64,dy:f64, }
record Patch { pixels:List<Pixel>,xx:f64,xy:f64,yy:f64,count:f64, }
fn patch(p:Plane,x:f64,y:f64,steps:List<f64>)->Patch {
    var pixels:Buffer<Pixel>=Buffer.empty();
    var xx:f64=0f64;
    var xy:f64=0f64;
    var yy:f64=0f64;
    for oy in steps {
        for ox in steps {
            let u=x+ox;
            let v=y+oy;
            if u>=0f64 && v>=0f64 && u<f64_from_u32(p.w) && v<f64_from_u32(p.h) {
                let dx=m.fround((tap(p,u+1f64,v)-tap(p,u-1f64,v))*0.5f64);
                let dy=m.fround((tap(p,u,v+1f64)-tap(p,u,v-1f64))*0.5f64);
                pixels=pixels.push(Pixel{x:u,y:v,value:tap(p,u,v),dx:dx,dy:dy});
                xx=xx+dx*dx;
                xy=xy+dx*dy;
                yy=yy+dy*dy;
            }
        }
    }
    let count=f64_from_u32(pixels.len());
    return Patch{pixels:pixels.freeze(),xx:xx,xy:xy,yy:yy,count:count};
}
record Residual { v:Vector,cost:f64,xt:f64,yt:f64,stop:Bool, }
fn residual(p:Plane,a:Patch,v:Vector)->Residual {
    var cost:f64=0f64;
    var xt:f64=0f64;
    var yt:f64=0f64;
    for pix in a.pixels {
        let x=pix.x+v.x;
        let y=pix.y+v.y;
        let d=pix.value-sample(p,x,y,1,0);
        cost=cost+d*d;
        if x< -0.5f64 || y< -0.5f64 || x>f64_from_u32(p.w)-0.5f64 || y>f64_from_u32(p.h)-0.5f64 {
            cost=cost+0.04f64;
        }
        xt=xt+pix.dx*d;
        yt=yt+pix.dy*d;
    }
    return Residual{cost:cost,xt:xt,yt:yt,v:v,stop:cost<=1e-10f64};
}
fn trial(p:Plane,a:Patch,v:Vector)->Candidate {
    return Candidate{v:v,cost:residual(p,a,v).cost+a.count*0.000006f64*(v.x*v.x+v.y*v.y)};
}
fn offer(old:Candidate,p:Plane,a:Patch,v:Vector)->Candidate {
    let q=trial(p,a,v);
    return if q.cost+1e-12f64<old.cost { q } else { old };
}
fn improve(p:Plane,a:Patch,r:Residual,reg:f64,limit:f64)->Residual {
    let sx=a.xx+reg*a.count;
    let sy=a.yy+reg*a.count;
    let det=sx*sy-a.xy*a.xy;
    let du=(sy*r.xt-a.xy*r.yt)/det;
    let dv=(sx*r.yt-a.xy*r.xt)/det;
    let len=m.hypot(du,dv);
    if len<0.008f64 { return Residual{..r,stop:true}; }
    var step:f64=m.min(1f64,2f64/len);
    var result:Residual=Residual{..r,stop:true};
    for tick in 0..3 {
        if result.cost==r.cost {
            let u=r.v.x+du*step;
            let v=r.v.y+dv*step;
            let bound=m.max(1f64,m.hypot(u,v)/limit);
            let next=residual(p,a,Vector{x:u/bound,y:v/bound});
            if next.cost+1e-10f64<r.cost { result=next; }
            step=step*0.5f64;
        }
    }
    return result;
}
record Search { global:Vector,limit:f64,steps:List<f64>,moves:List<Vector>, }
fn optimize(p:Plane,a:Patch,s:Search,o:Options,guess:Vector)->Residual {
    var best:Candidate=offer(trial(p,a,guess),p,a,zero());
    if s.global.x!=0f64 || s.global.y!=0f64 { best=offer(best,p,a,s.global); }
    if best.cost>1e-10f64 {
        for v in s.moves { best=offer(best,p,a,v); }
    }
    return repeat_until(o.iterations,residual(p,a,best.v),fn(r)=>r.stop,
        fn(i)=>fn(r)=>improve(p,a,r,o.regularization,s.limit));
}
fn search(l:Level,o:Options,global:Vector,coarse:Bool)->Search {
    let limit=o.limit/l.scale;
    let half=ceil(o.radius/2f64);
    let steps=if o.radius==1f64 { [-1f64,0f64,1f64] } else { [-o.radius,-half,0f64,half,o.radius] };
    let reach=if coarse && l.first.w*l.first.h<=16384 { n.uint32(m.min(f64_from_u32(o.search),floor(limit))) } else { 0 };
    let moves:List<Vector>=if reach==0 { [] } else { offsets(reach,1f64).filter(fn(v)=>v.x*v.x+v.y*v.y<=limit*limit) };
    return Search{limit:limit,steps:steps,moves:moves,global:Vector{x:global.x/l.scale,y:global.y/l.scale}};
}
record Flow { flow:Plane,confidence:List<f64>, }
fn confidence(p:Plane,a:Patch,r:Residual,x:f64,y:f64)->f64 {
    let u=x+r.v.x;
    let v=y+r.v.y;
    if u<0f64 || v<0f64 || u>f64_from_u32(p.w-1) || v>f64_from_u32(p.h-1) { return 0f64; }
    let texture=m.max(0f64,(a.xx+a.yy-m.hypot(a.xx-a.yy,2f64*a.xy))*0.5f64/a.count);
    return texture/(texture+0.0005f64)/(1f64+r.cost/a.count/0.0064f64);
}
fn expand(prev:Plane,x:f64,y:f64)->Vector {
    if prev.w==0 { return zero(); }
    return Vector{x:m.fround(2f64*sample(prev,x*0.5f64,y*0.5f64,2,0)),
        y:m.fround(2f64*sample(prev,x*0.5f64,y*0.5f64,2,1))};
}
fn refine(l:Level,o:Options,global:Vector,prev:Plane)->Flow {
    let s=search(l,o,global,prev.w==0);
    var values:Buffer<f64>=Buffer.empty();
    var weights:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for tick in l.first.data {
        let x=f64_from_u32(rem_or(i,l.first.w,0));
        let y=f64_from_u32(quot_or(i,l.first.w,0));
        let a=patch(l.first,x,y,s.steps);
        let guess=expand(prev,x,y);
        if a.xx+a.yy<1e-10f64 {
            values=values.push(guess.x).push(guess.y);
            weights=weights.push(0f64);
        } else {
            let r=optimize(l.second,a,s,o,guess);
            values=values.push(m.fround(r.v.x)).push(m.fround(r.v.y));
            weights=weights.push(confidence(l.first,a,r,x,y));
        }
        i=i+1;
    }
    return Flow{flow:Plane{w:l.first.w,h:l.first.h,data:values.freeze()},confidence:weights.freeze()};
}
pub fn solve(a:Plane,b:Plane,o:Options,backward:Bool)->Flow {
    let first=if backward { Level{first:b,second:a,scale:1f64} } else { Level{first:a,second:b,scale:1f64} };
    var pyramid:List<Level>=[first];
    var l:Level=first;
    for tick in ticks(o.levels-1) {
        if l.first.w>=24 && l.first.h>=24 {
            l=Level{first:down(l.first),second:down(l.second),scale:l.scale*2f64};
            pyramid=pyramid.concat([l]);
        }
    }
    let global=register(first,o,l.scale);
    var result:Flow=Flow{flow:Plane{w:0,h:0,data:[]},confidence:[]};
    var i:u32=length(pyramid);
    for tick in pyramid {
        i=i-1;
        result=refine(pyramid.at_or(i,first),o,global,result.flow);
    }
    return result;
}
