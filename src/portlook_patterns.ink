module StudioPatterns;
import "js_math.ink" as m;
import "js_number.ink" as js;

fn ids(n:u32)->List<u32> {return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(v)=>i);}
pub fn validRaster(values:List<f64>)->Bool {
    var ok:Bool=true;
    for v in values {ok=ok && v>=-1000000f64 && v<=1000000f64;}
    return ok;
}
record Raster {width:u32,height:u32,channels:u32,data:List<f64>,}
record Tile {x:u32,y:u32,w:u32,h:u32,left:u32,top:u32,}
record Site {x:u32,y:u32,}
fn error(a:Raster,b:Raster,i:u32,j:u32)->f64 {
    var d:f64=0f64;
    for k in 0..4 {
        if k<a.channels {
            let v=a.data.at_or(i*a.channels+k,0f64)-b.data.at_or(j*a.channels+k,0f64);
            d=d+v*v;
        }
    }
    return d;
}
fn cost(a:Raster,b:Raster,t:Tile,s:Site,x:u32,y:u32)->f64 {
    return error(a,b,(s.y+y)*a.width+s.x+x,(t.y+y)*b.width+t.x+x);
}
pub fn ssd(a:Raster,b:Raster,t:Tile,s:Site)->f64 {
    var score:f64=0f64;
    for y in ids(t.h) {
        for x in ids(if y<t.top {t.w} else {t.left}) {
            score=score+cost(a,b,t,s,x,y);
        }
    }
    return score;
}
fn prev(v:List<f64>,j:u32,n:u32)->u32 {
    let k=if j>0 && v.at_or(j-1,0f64)<v.at_or(j,0f64) {j-1} else {j};
    return if j+1<n && v.at_or(j+1,0f64)<v.at_or(k,0f64) {j+1} else {k};
}
fn trace(last:List<f64>,back:List<u32>,major:u32,minor:u32)->List<u32> {
    var at:u32=0;
    for j in ids(minor) {
        if last.at_or(j,0f64)<last.at_or(at,0f64) {at=j;}
    }
    var out:Buffer<u32>=buffer_fill(major,0);
    for k in ids(major) {
        let i=major-1-k;
        out=out.set(i,at);
        at=back.at_or(i*minor+at,0);
    }
    return out.freeze();
}
pub fn seam(a:Raster,b:Raster,t:Tile,s:Site,vertical:Bool)->List<u32> {
    let major=if vertical {t.h} else {t.w};
    let minor=if vertical {t.left} else {t.top};
    var previous:List<f64>=buffer_fill(minor,0f64).freeze();
    var back:Buffer<u32>=Buffer.empty();
    let columns=ids(minor);
    for i in ids(major) {
        var next:Buffer<f64>=Buffer.empty();
        for j in columns {
            let from=prev(previous,j,minor);
            let d=if vertical {cost(a,b,t,s,j,i)} else {cost(a,b,t,s,i,j)};
            next=next.push(previous.at_or(from,0f64)+d);
            back=back.push(from);
        }
        previous=next.freeze();
    }
    return trace(previous,back.freeze(),major,minor);
}
record Query {x:f64,y:f64,sx:f64,sy:f64,}
fn coord(x:f64,width:u32)->u32 {return js.uint32(m.max(0f64,m.min(x,f64_from_u32(width-1))));}
fn address(a:Raster,x:f64,y:f64)->u32 {return coord(y,a.height)*a.width+coord(x,a.width);}
fn valid(b:Raster,u:f64,v:f64)->Bool {return u>=0f64 && v>=0f64 && u<f64_from_u32(b.width) && v<f64_from_u32(b.height);}
fn addLoss(loss:f64,a:Raster,b:Raster,i:u32,j:u32,w:f64)->f64 {
    var sum:f64=loss;
    for c in 0..4 {
        if c<a.channels {
            let d=a.data.at_or(i*a.channels+c,0f64)-b.data.at_or(j*a.channels+c,0f64);
            sum=sum+w*(d*d);
        }
    }
    return sum;
}
pub fn match(a:Raster,b:Raster,q:Query,offsets:List<List<f64>>,weights:List<f64>)->f64 {
    var loss:f64=0f64;
    var total:f64=0f64;
    for offset in offsets {
        let dx=offset.at_or(0,0f64);
        let dy=offset.at_or(1,0f64);
        if valid(b,q.x+dx,q.y+dy) {
            let j=address(b,q.x+dx,q.y+dy);
            let w=weights.at_or(j,1f64);
            if w>0f64 {
                loss=addLoss(loss,a,b,address(a,q.sx+dx,q.sy+dy),j,w);
                total=total+w;
            }
        }
    }
    return if total>0f64 {loss/(total*f64_from_u32(a.channels))} else {0f64};
}
record Term {x:f64,y:f64,phase:f64,weight:f64,curved:List<List<f64>>,}
record Gradient {kx:f64,ky:f64,phase:f64,}
record Pixel {u:f64,v:f64,ax:f64,ay:f64,bx:f64,by:f64,detail:f64,filter:f64,}
fn gain(x:f64,y:f64,p:Pixel)->f64 {
    if p.detail==1f64 || (p.ax==0f64 && p.ay==0f64 && p.bx==0f64 && p.by==0f64) {return 1f64;}
    let a=x*p.ax+y*p.ay;
    let b=x*p.bx+y*p.by;
    return p.detail+(1f64-p.detail)*m.exp((0f64-p.filter)*(a*a+b*b));
}
fn harmonic(t:Term,g:List<Gradient>,p:Pixel)->f64 {
    var x:f64=t.x;
    var y:f64=t.y;
    var phase:f64=t.phase+x*p.u+y*p.v;
    for pair in t.curved {
        let d=g.at_or(js.uint32(pair.at_or(0,0f64)),Gradient{kx:0f64,ky:0f64,phase:0f64});
        let h=pair.at_or(1,0f64);
        phase=phase+h*d.phase;
        x=x+h*d.kx;
        y=y+h*d.ky;
    }
    let a=gain(x,y,p);
    return if a>0.000000000001f64 {t.weight*a*m.cos(6.283185307179586f64*js.remainder(phase,1f64))} else {0f64};
}
pub fn wave(terms:List<Term>,gradients:List<Gradient>,p:Pixel,ink:Bool)->f64 {
    var value:f64=0f64;
    for term in terms {value=value+harmonic(term,gradients,p);}
    return if ink {1f64-value} else {value};
}
pub fn positions(values:List<f64>)->Bool {
    var last:f64=-1f64;
    var ok:Bool=true;
    for x in values {ok=ok && x>=0f64 && x<=1f64 && x>last;last=x;}
    return ok;
}
