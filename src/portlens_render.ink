module StudioLensRender;
import "js_number.ink" as n;
import "js_math.ink" as m;
import "geometry_math.ink" as g;
import "rig.ink" as r;

record Envelope {center:r.Point,radius:r.Point,}
pub fn envelope(points:List<r.Point>,pad:f64)->Envelope {
    let inf=f64_from_bits(9218868437227405312);
    var lo:r.Point=r.point(inf,inf,inf);
    var hi:r.Point=r.point(-inf,-inf,-inf);
    for p in points {
        lo=r.point(m.min(lo.x,p.x),m.min(lo.y,p.y),m.min(lo.z,p.z));
        hi=r.point(m.max(hi.x,p.x),m.max(hi.y,p.y),m.max(hi.z,p.z));
    }
    return Envelope{center:r.scale(r.add(lo,hi),0.5f64),radius:r.add(r.scale(r.sub(hi,lo),0.5f64),r.point(pad,pad,pad))};
}
fn visible(p:r.Point,rad:r.Point,axis:r.Point,w:f64)->Bool {
    let extent=g.abs(axis.x)*rad.x+g.abs(axis.y)*rad.y+g.abs(axis.z)*rad.z;
    return !(g.abs(r.dot(axis,p))>w+extent+0.002f64);
}
pub fn inLight(box:Envelope,center:r.Point,w:f64,basis:r.Matrix)->Bool {
    let d=r.sub(box.center,center);
    return visible(d,box.radius,basis.x,w) && visible(d,box.radius,basis.y,w) && visible(d,box.radius,basis.z,w);
}
pub fn visibility(mode:f64,numeric:Bool,hasBasis:Bool)->u32 {
    if mode<0f64 {return 0;}
    if numeric && mode==1f64 || !hasBasis {return 1;}
    return 2;
}
record Merge {replace:Bool,count:f64,}
pub fn merge(active:Bool,start:f64,previous:f64,first:f64,count:f64)->Merge {
    let replace=active && start+previous==first;
    return Merge{replace:replace,count:if replace {previous+count} else {count}};
}
fn unit(a:r.Point)->r.Point {return g.divide(a,m.hypot_all([a.x,a.y,a.z]));}
pub fn axes(direction:r.Point,single:Bool)->r.Matrix {
    let d=unit(direction);
    let light=if single {r.point(m.fround(d.x),m.fround(d.y),m.fround(d.z))} else {d};
    let seed=if g.abs(light.y)<0.99f64 {r.point(0f64,1f64,0f64)} else {r.point(0f64,0f64,-1f64)};
    let right=unit(r.cross(seed,light));
    return r.axes(right,r.cross(light,right),light);
}
fn within(delta:r.Point,limit:f64)->Bool {return !(3f64*r.dot(delta,delta)>limit*limit);}
pub fn stable(a:r.Matrix,b:r.Matrix,size:f64,tolerance:f64)->Bool {
    let k=2f64*tolerance/size;
    return within(r.sub(b.x,a.x),k) && within(r.sub(b.y,a.y),k) && within(r.sub(b.z,a.z),k);
}

record Pixel {red:f64,green:f64,blue:f64,alpha:f64,}
fn addPixel(c:Pixel,v:Pixel)->Pixel {
    return Pixel{red:c.red+v.red,green:c.green+v.green,blue:c.blue+v.blue,alpha:c.alpha+v.alpha};
}
// Share the original one-round filter between byte-addressed reference
// rows and the native atlas, which stores a complete RGBA texel per word.
pub fn mipPixel(origin:u32,stride:u32,step:u32,scale:u32,read:fn(u32)->Pixel)->Pixel {
    let area=scale*scale;
    let count=f64_from_u32(area);
    let zero=Pixel{red:0f64,green:0f64,blue:0f64,alpha:0f64};
    let c=repeat_until(area,zero,fn(v)=>false,fn(i)=>fn(v)=>
        addPixel(v,read(origin+quot_or(i,scale,0)*stride+rem_or(i,scale,0)*step)));
    return Pixel{red:n.round(c.red/count),green:n.round(c.green/count),
        blue:n.round(c.blue/count),alpha:n.round(c.alpha/count)};
}
fn rgba(values:List<f64>,index:u32)->Pixel {
    return Pixel{red:values.at_or(index,0f64),green:values.at_or(index+1,0f64),
        blue:values.at_or(index+2,0f64),alpha:values.at_or(index+3,0f64)};
}
pub fn mip(values:List<f64>,stride:u32,scale:u32,offsets:List<u32>)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for origin in offsets {
        let c=mipPixel(origin,stride,4,scale,fn(i)=>rgba(values,i));
        out=out.push(c.red).push(c.green).push(c.blue).push(c.alpha);
    }
    return out.freeze();
}
pub fn spacing(a:r.Point,b:r.Point,size:r.Point)->r.Point {
    let d=r.sub(b,a);
    return r.point(d.x/size.x,d.y/size.y,d.z/size.z);
}
pub fn centers(origin:r.Point,step:r.Point,y:f64,z:f64,width:f64)->List<r.Point> {
    var out:Buffer<r.Point>=Buffer.empty();
    for i in 0..64 {
        if f64_from_u32(i)<width {
            out=out.push(r.point(origin.x+(f64_from_u32(i)+0.5f64)*step.x,origin.y+(y+0.5f64)*step.y,origin.z+(z+0.5f64)*step.z));
        }
    }
    return out.freeze();
}
pub fn quantize(x:f64)->f64 {return n.round(m.max(0f64,m.min(1f64,x))*255f64);}
record Query {kind:String,field:String,count:f64,space:String,invert:Bool,range:Bool,interpolation:String,}
pub fn channel(names:List<String>,field:String,q:Query)->f64 {
    if q.kind!="query" || q.field!="spatial-grade" || q.count!=1f64 || q.space!="world" || q.invert || q.range || q.interpolation!="linear" {
        return -1f64;
    }
    var i:f64=0f64;
    var result:f64=-1f64;
    for name in names {
        if result<0f64 && field==name {result=i;}
        i=i+1f64;
    }
    return result;
}
record Corner {index:f64,weight:f64,}
fn coordinate(v:f64,size:f64)->List<Corner> {
    let u=m.max(0f64,m.min(size-1f64,v*size-0.5f64));
    let lo=floor(u);
    let f=u-lo;
    return [Corner{index:lo,weight:1f64-f},Corner{index:m.min(size-1f64,lo+1f64),weight:f}];
}
pub fn corners(uv:r.Point,size:r.Point)->List<Corner> {
    if uv.x<0f64 || uv.x>1f64 || uv.y<0f64 || uv.y>1f64 || uv.z<0f64 || uv.z>1f64 {return [];}
    var out:Buffer<Corner>=Buffer.empty();
    for a in coordinate(uv.x,size.x) {
        for b in coordinate(uv.y,size.y) {
            for c in coordinate(uv.z,size.z) {
                let offset=4f64*(a.index+size.x*(b.index+size.y*c.index));
                out=out.push(Corner{index:offset,weight:a.weight*b.weight*c.weight/255f64});
            }
        }
    }
    return out.freeze();
}
pub fn value(taps:List<Corner>,samples:List<f64>)->f64 {
    var v:f64=0f64;
    var i:u32=0;
    for tap in taps {
        v=v+samples.at_or(i,0f64)*tap.weight;
        i=i+1;
    }
    return v;
}
pub fn normalized(x:f64,a:f64,inv:f64)->f64 {return (x-a)*inv;}
pub fn reciprocal(a:f64,b:f64)->f64 {return 1f64/(b-a);}

// Sweep each row in travel order. The preceding row has the same orientation.
pub fn sweep(row:List<f64>,previous:List<f64>,w:f64,initialize:Bool)->List<f64> {
    let inf=f64_from_bits(9218868437227405312);
    let diagonal=1.4142135623730951f64*w;
    var out:Buffer<f64>=Buffer.empty();
    var left:f64=inf;
    var i:u32=0;
    for x in row {
        let base=if initialize {if x>0f64 {0f64} else {inf}} else {x};
        let prior=m.min(base,m.min(left+w,previous.at_or(i,inf)+w));
        let a=if i==0 {inf} else {previous.at_or(i-1,inf)+diagonal};
        let b=previous.at_or(i+1,inf)+diagonal;
        left=m.fround(m.min(prior,m.min(a,b)));
        out=out.push(left);
        i=i+1;
    }
    return out.freeze();
}

fn reverse(row:List<f64>)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    var i:u32=length(row);
    for value in row {
        i=i-1;
        out=out.push(row.at_or(i,0f64));
    }
    return out.freeze();
}
pub fn distances(rows:List<List<f64>>,w:f64)->List<f64> {
    var prior:List<f64>=[];
    var forward:Buffer<List<f64>>=Buffer.empty();
    for row in rows {
        prior=sweep(row,prior,w,true);
        forward=forward.push(prior);
    }
    let raster=forward.freeze();
    prior=[];
    var i:u32=length(raster);
    var back:Buffer<f64>=Buffer.empty();
    for row in rows {
        i=i-1;
        prior=sweep(reverse(raster.at_or(i,[])),prior,w,false);
        for value in prior {back=back.push(value);}
    }
    return reverse(back.freeze());
}
