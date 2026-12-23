module StudioSkyCloud;
import "portsky_cloud_raised.ink" as c;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "rig.ink" as r;

fn sat(x:f64)->f64 {return m.max(0f64,m.min(1f64,x));}
pub fn mix(a:f64,b:f64,t:f64)->f64 {return a+(b-a)*t;}
pub fn midpoint(a:f64,b:f64)->f64 {return a*0.5f64+b*0.5f64;}
fn billows(x:f64,z:f64,seed:f64)->f64 {
    var shape:f64=0f64;
    for k in 0..9 {
            let ix=floor(x)+(n.remainder(f64_from_u32(k),3f64)-1f64);
            let iz=floor(z)+(floor(f64_from_u32(k)/3f64)-1f64);
            let a=ix+0.14f64+0.72f64*c.hash(ix,iz,seed+31f64);
            let b=iz+0.14f64+0.72f64*c.hash(ix,iz,seed+57f64);
            let radius=0.29f64+0.44f64*c.hash(ix,iz,seed+93f64);
            shape=m.max(shape,1f64-m.hypot_all([x-a,z-b])/radius);
    }
    return 0.73f64*shape+0.27f64*c.layered(x*1.65f64,z*1.65f64,seed+12f64);
}
fn pattern(kind:String,x:f64,z:f64,seed:f64)->f64 {
    if kind=="cirrus" {
        let curl=0.93f64*(c.noise(x*0.8f64,z*0.42f64,seed+5f64)-0.5f64);
        return 0.81f64*c.layered(0.8f64*x,2.8f64*z+curl,seed)+0.19f64*c.noise(x*2.4f64,(z+curl)*7.6f64,seed+8f64);
    }
    if kind=="coastal-stratus" {
        let swell=0.35f64*(c.noise(x*0.56f64,z*0.45f64,seed+2f64)-0.5f64);
        return 0.79f64*c.layered(x,z*0.76f64,seed)+0.21f64*c.noise(0.82f64*x,2.65f64*z+swell,seed+8f64);
    }
    if kind=="cumulus" {
        let bend=0.24f64*(c.noise(x*1.8f64,z*1.8f64,seed+17f64)-0.5f64);
        return billows(x+bend,z-bend,seed);
    }
    let axis=z+0.8f64*(c.noise(x*0.92f64,1.17f64,seed+7f64)-0.5f64)+0.21f64*(c.noise(x*3.1f64,1.7f64,seed+41f64)-0.5f64);
    let shelf=c.smooth(-1.65f64,-0.54f64,axis)*(1f64-c.smooth(0.14f64,1.46f64,axis));
    return shelf*(0.27f64+0.55f64*c.layered(x*1.1f64,z*1.84f64,seed)+0.39f64*billows(x*1.74f64,z*1.7f64,seed+11f64));
}
record Recipe {kind:String,seed:f64,cx:f64,cz:f64,scale:f64,stretch:f64,heading:f64,coverage:f64,breakup:f64,}
record Grid {minX:f64,minZ:f64,maxX:f64,maxZ:f64,width:f64,rows:f64,sx:f64,sz:f64,tiled:Bool,}
pub fn grid(minX:f64,minZ:f64,maxX:f64,maxZ:f64,width:f64,rows:f64,tiled:Bool)->Grid {
    return Grid{minX:minX,minZ:minZ,maxX:maxX,maxZ:maxZ,width:width,rows:rows,tiled:tiled,
        sx:(maxX-minX)/width,sz:(maxZ-minZ)/rows};
}
fn edge(x:f64,lo:f64,hi:f64)->f64 {return m.min((x-lo)/(hi-lo),(hi-x)/(hi-lo));}
fn bake(g:Grid,p:Recipe,x:f64,z:f64)->f64 {
    if p.coverage==0f64 {return 0f64;}
    let cs=m.cos(p.heading);
    let sn=m.sin(p.heading);
    let dx=x-p.cx;
    let dz=z-p.cz;
    let u=(dx*cs+dz*sn)/(p.scale*p.stretch);
    let v=(-dx*sn+dz*cs)/p.scale;
    let breaking=p.breakup*(c.layered(u*7.5f64+17f64,v*8.2f64-20f64,p.seed+19f64)-0.53f64);
    let threshold=mix(0.92f64,0.12f64,p.coverage);
    let mask=c.smooth(threshold-0.09f64,threshold+0.21f64,pattern(p.kind,u,v,p.seed)+breaking*0.56f64);
    if g.tiled {return mask;}
    return mask*c.smooth(0f64,0.085f64,m.min(edge(x,g.minX,g.maxX),edge(z,g.minZ,g.maxZ)));
}
pub fn center(start:f64,i:f64,step:f64)->f64 {return start+(i+0.5f64)*step;}
fn cell(data:List<f64>,g:Grid,x:f64,z:f64)->f64 {
    if g.tiled {return data.at_or(n.uint32(c.wrap(z,g.rows)*g.width+c.wrap(x,g.width)),0f64);}
    if x<0f64||x>=g.width||z<0f64||z>=g.rows {return 0f64;}
    return data.at_or(n.uint32(z*g.width+x),0f64);
}
fn indices(count:f64)->List<u32> {return buffer_fill(n.uint32(count),0).freeze().map_indexed(fn(i)=>fn(v)=>i);}
pub fn bakeGrid(g:Grid,p:Recipe)->List<f64> {
    let w=g.width;
    return indices(g.width*g.rows).map(fn(i)=>m.fround(bake(g,p,
        center(g.minX,n.remainder(f64_from_u32(i),w),g.sx),center(g.minZ,floor(f64_from_u32(i)/w),g.sz))));
}
fn convolve(data:List<f64>,g:Grid,weights:List<f64>,extent:f64,total:f64,across:Bool,k:u32)->f64 {
    let width=g.width;
    let x=n.remainder(f64_from_u32(k),width);
    let z=floor(f64_from_u32(k)/width);
    var sum:f64=0f64;
    var d:f64=-extent;
    for w in weights {
        let s=if across {cell(data,g,x+d,z)} else {cell(data,g,x,z+d)};
        sum=sum+w*s;
        d=d+1f64;
    }
    return m.fround(sum/total);
}
pub fn blur(data:List<f64>,g:Grid,sigma:f64,across:Bool)->List<f64> {
    if sigma<0.2f64 {return data;}
    let dimension=if across {g.width} else {g.rows};
    let extent=m.min(dimension,ceil(3f64*sigma));
    var weights:Buffer<f64>=Buffer.empty();
    var total:f64=0f64;
    for k in indices(2f64*extent+1f64) {
        let q=(f64_from_u32(k)-extent)/sigma;
        let w=m.exp(-0.5f64*(q*q));
        weights=weights.push(w);
        total=total+w;
    }
    let kernel=weights.freeze();
    let divisor=total;
    return indices(g.width*g.rows).map(fn(k)=>convolve(data,g,kernel,extent,divisor,across,k));
}

// Four addresses keep the mutable Float32Array owned by the card renderer.
// Negative addresses select transparent padding outside a finite grid.
record Quad {a:f64,b:f64,c:f64,d:f64,u:f64,v:f64,}
fn address(g:Grid,x:f64,z:f64)->f64 {
    if g.tiled {return c.wrap(z,g.rows)*g.width+c.wrap(x,g.width);}
    if x<0f64||x>=g.width||z<0f64||z>=g.rows {return -1f64;}
    return z*g.width+x;
}
pub fn quad(g:Grid,x:f64,z:f64,dx:f64,dz:f64)->Quad {
    let u=(x-dx-g.minX)/g.sx-0.5f64;
    let v=(z-dz-g.minZ)/g.sz-0.5f64;
    if !is_finite(u)||!is_finite(v) {return Quad{a:-1f64,b:-1f64,c:-1f64,d:-1f64,u:0f64,v:0f64};}
    let i=floor(u);
    let j=floor(v);
    return Quad{a:address(g,i,j),b:address(g,i+1f64,j),c:address(g,i,j+1f64),d:address(g,i+1f64,j+1f64),u:u-i,v:v-j};
}
pub fn filter(a:f64,b:f64,c0:f64,d:f64,u:f64,v:f64)->f64 {return mix(mix(a,b,u),mix(c0,d,u),v);}
pub fn offset(x:f64,t:f64,v:f64)->f64 {return x+t*v;}
pub fn difference(a:f64,b:f64)->f64 {return a-b;}
pub fn product(a:f64,b:f64)->f64 {return a*b;}
pub fn ratio(a:f64,b:f64)->f64 {return a/b;}
pub fn stepSize(a:f64,b:f64,count:f64)->f64 {return (b-a)/count;}
pub fn opacity(mass:f64)->f64 {return -m.expm1(-mass);}
pub fn transmission(block:f64,gain:f64)->f64 {return 1f64-block*gain;}
pub fn pointAt(o:r.Point,d:r.Point,t:f64)->r.Point {return r.add(o,r.scale(d,t));}
pub fn unit(s:r.Point)->r.Point {
    let len=m.hypot_all([s.x,s.y,s.z]);
    if len==0f64 {return s;}
    return r.point(s.x/len,s.y/len,s.z/len);
}
pub fn day(ly:f64)->f64 {return c.smooth(-0.13f64,0.28f64,ly);}
pub fn probe(g:Grid)->f64 {return 1.7f64*m.max(g.sx,g.sz);}
pub fn rim(light:r.Point,ray:r.Point)->f64 {return m.pow(m.max(0f64,r.dot(light,ray)),12f64);}
pub fn lit(ambient:f64,strength:f64,glow:f64,daylight:f64,density:f64,upstream:f64,y:f64,edge:f64,visibility:f64)->f64 {
    let relief=sat(0.52f64+1.45f64*(density-upstream));
    return sat(ambient+daylight*(strength*(0.24f64+0.76f64*relief)*(0.48f64+0.52f64*y)+glow*edge)*visibility);
}
pub fn scatter(value:f64,optical:f64)->f64 {return value*(0.49f64+0.51f64*m.exp(-optical*0.58f64));}
pub fn color(base:f64,tint:f64,light:f64,flash:f64)->f64 {return m.min(1f64,mix(base,tint,light)+flash);}
pub fn compose(value:f64,amount:f64,gain:f64,light:f64)->f64 {return value*(1f64-amount)+gain*light;}
pub fn normalized(y:f64,low:f64,thickness:f64)->f64 {return sat((y-low)/thickness);}
pub fn density(cover:f64,y:f64,low:f64,thickness:f64)->f64 {
    let top=c.topOf(cover);
    let h=(y-low)/thickness;
    return cover*4.8f64/thickness*(c.smooth(0f64,0.12f64,h)-c.smooth(top-0.12f64,top,h));
}
pub fn body(cover:f64,h:f64,dy:f64,step:f64,thickness:f64)->f64 {
    let half=m.abs(dy)*step/(2f64*thickness);
    let top=c.topOf(cover);
    let cap=top-0.12f64;
    if half>1e-6f64 {
        return (c.integral(0f64,0.12f64,h+half)-c.integral(0f64,0.12f64,h-half)
            -c.integral(cap,top,h+half)+c.integral(cap,top,h-half))/(2f64*half);
    }
    return c.smooth(0f64,0.12f64,h)-c.smooth(cap,top,h);
}
pub fn weight(through:f64,cover:f64,body:f64,occupied:f64,thickness:f64)->f64 {
    return through*-m.expm1(-4.8f64*cover*body*occupied/thickness);
}
record Span {first:f64,last:f64,valid:Bool,}
fn clip(span:Span,x:f64,d:f64,lo:f64,hi:f64)->Span {
    if !span.valid {return span;}
    if m.abs(d)<1e-10f64 {return Span{first:span.first,last:span.last,valid:x>=lo&&x<=hi};}
    let a=(lo-x)/d;
    let b=(hi-x)/d;
    let first=m.max(span.first,m.min(a,b));
    let last=m.min(span.last,m.max(a,b));
    return Span{first:first,last:last,valid:last>first};
}
pub fn interval(o:r.Point,d:r.Point,lo:r.Point,hi:r.Point,start:f64,stop:f64,tiled:Bool)->Span {
    let s=clip(Span{first:start,last:stop,valid:stop>start},o.y,d.y,lo.y,hi.y);
    if tiled {return s;}
    return clip(clip(s,o.x,d.x,lo.x,hi.x),o.z,d.z,lo.z,hi.z);
}
pub fn horizon(g:Grid,t:f64)->f64 {return 4f64*m.hypot_all([g.maxX-g.minX,g.maxZ-g.minZ])+t;}
pub fn basis(yaw:f64,pitch:f64)->c.Shape_basis_0 {return c.basis(yaw,pitch);}
pub fn angles(v:r.Point)->List<f64> {return c.angles(v.x,v.y,v.z);}

record Weights {card:f64,impostor:f64,volume:f64,}
pub fn weights(mode:String,d:f64,near:f64,end:f64,far:f64,full:f64)->Weights {
    let volume=if mode=="auto" {1f64-c.smooth(near,end,d)} else {if mode=="volume" {1f64} else {0f64}};
    let card=if mode=="auto" {c.smooth(far,full,d)} else {if mode=="card" {1f64} else {0f64}};
    return Weights{card:card,impostor:1f64-volume-card,volume:volume};
}
pub fn dist(v:r.Point)->f64 {return m.hypot_all([v.x,v.y,v.z]);}
pub fn delta(a:r.Point,b:r.Point)->r.Point {return r.sub(a,b);}
pub fn sampleCount(steps:f64,first:f64,last:f64,step:f64)->f64 {return m.min(steps,m.max(3f64,ceil((last-first)/step)));}
pub fn shadowed(value:f64,optical:f64,mass:f64,shadow:f64)->f64 {return value+m.exp(-optical)*opacity(mass)*shadow;}
pub fn visibility(shadowed:f64,optical:f64)->f64 {return sat(1f64-shadowed/opacity(optical));}
fn limit(reach:f64,x:f64,d:f64,lo:f64,hi:f64)->f64 {
    if m.abs(d)<1e-10f64 {return reach;}
    let boundary=if d<0f64 {lo} else {hi};
    return m.min(reach,(boundary-x)*(1f64/d));
}
pub fn reach(p:r.Point,d:r.Point,lo:r.Point,hi:r.Point,distance:f64)->f64 {
    return limit(limit(limit(distance,p.x,d.x,lo.x,hi.x),p.y,d.y,lo.y,hi.y),p.z,d.z,lo.z,hi.z);
}
fn pi()->f64 {return 3.141592653589793f64;}
record Tile {heading:f64,height:f64,yaw:f64,pitch:f64,weight:f64,}
fn factor(t:f64,i:f64)->f64 {return if i==0f64 {1f64-t} else {t};}
pub fn tiles(yaw:f64,pitch:f64,directions:f64)->List<Tile> {
    let a=c.wrap(yaw/(pi()*2f64)*directions,directions);
    let b=m.max(0f64,m.min(4f64,(pitch+pi()*0.5f64)/(pi()*0.25f64)));
    let az=floor(a);
    let elevation=m.min(3f64,floor(b));
    var result:Buffer<Tile>=Buffer.empty();
    for k in 0..4 {
        let i=n.remainder(f64_from_u32(k),2f64);
        let j=floor(f64_from_u32(k)/2f64);
        let heading=n.remainder(az+i,directions);
        let height=elevation+j;
        let weight=factor(a-az,i)*factor(b-elevation,j);
        if weight>0f64 {
            result=result.push(Tile{heading:heading,height:height,yaw:heading*(pi()*2f64)/directions,pitch:height*pi()*0.25f64-pi()*0.5f64,weight:weight});
        }
    }
    return result.freeze();
}
pub fn tileOrigin(center:r.Point,normal:r.Point,right:r.Point,up:r.Point,i:f64,j:f64,res:f64,radius:f64)->r.Point {
    let u=((i+0.5f64)/res*2f64-1f64)*radius;
    let v=((j+0.5f64)/res*2f64-1f64)*radius;
    return r.add(r.add(pointAt(center,normal,radius),r.scale(right,u)),r.scale(up,v));
}
record UV {valid:Bool,d:f64,plane:f64,u:f64,v:f64,}
fn coordinate(t:f64,d:r.Point,o:r.Point,axis:r.Point,radius:f64,res:f64)->f64 {
    return (0.5f64+0.5f64*(t*r.dot(d,axis)-r.dot(o,axis))/radius)*res-0.5f64;
}
pub fn uv(dir:r.Point,origin:r.Point,normal:r.Point,right:r.Point,up:r.Point,radius:f64,res:f64)->UV {
    let d=-r.dot(dir,normal);
    if d<=1e-8f64 {return UV{valid:false,d:d,plane:0f64,u:0f64,v:0f64};}
    let t=-r.dot(origin,normal)/d;
    let u=coordinate(t,dir,origin,right,radius,res);
    let v=coordinate(t,dir,origin,up,radius,res);
    return UV{valid:u>=-1f64&&v>=-1f64&&u<=res&&v<=res,d:d,plane:t,u:u,v:v};
}
record Tap {index:f64,scale:f64,}
pub fn taps(u:f64,v:f64,res:f64)->List<Tap> {
    let x=floor(u);
    let y=floor(v);
    var result:Buffer<Tap>=Buffer.empty();
    for k in 0..4 {
        let i=n.remainder(f64_from_u32(k),2f64);
        let j=floor(f64_from_u32(k)/2f64);
        if x+i>=0f64&&x+i<res&&y+j>=0f64&&y+j<res {
            result=result.push(Tap{index:((y+j)*res+(x+i))*3f64,scale:factor(u-x,i)*factor(v-y,j)});
        }
    }
    return result.freeze();
}
record Projection {lo:f64,hi:f64,denominator:f64,}
pub fn project(sampled:r.Point,plane:f64,d:f64,start:f64,stop:f64)->Projection {
    let near=plane+sampled.y/(sampled.x*d);
    let far=plane+sampled.z/(sampled.x*d);
    return Projection{lo:m.max(start,near),hi:m.min(stop,far),denominator:(far-near)*d};
}
pub fn clamp(value:f64)->f64 {return sat(value);}
pub fn average(a:f64,b:f64)->f64 {return (a+b)*0.5f64;}

record Sample {point:r.Point,near:f64,far:f64,time:f64,}
fn sample(o:r.Point,d:r.Point,first:f64,step:f64,i:f64,detail:Bool)->Sample {
    let edge=offset(first,i,step);
    let t=if detail {center(edge,0f64,step)} else {center(first,i,step)};
    return Sample{point:pointAt(o,d,t),near:edge,far:edge+step,time:t};
}
pub fn samples(o:r.Point,d:r.Point,first:f64,step:f64,count:f64,detail:Bool)->List<Sample> {
    return indices(count).map(fn(i)=>sample(o,d,first,step,f64_from_u32(i),detail));
}
record Integral {mass:f64,from:f64,to:f64,shadow:f64,}
pub fn integrateSample(s:Integral,t:f64,step:f64,mass:f64,shade:f64)->Integral {
    return Integral{mass:s.mass+mass,from:m.min(s.from,t-0.5f64*step),to:t+0.5f64*step,
        shadow:shadowed(s.shadow,s.mass,mass,shade)};
}
record Radiance {through:f64,light:r.Point,}
pub fn illuminate(s:Radiance,cover:f64,body:f64,occupied:f64,thickness:f64,tint:r.Point)->Radiance {
    let w=weight(s.through,cover,body,occupied,thickness);
    return Radiance{through:s.through-w,light:r.add(s.light,r.scale(tint,w))};
}
record Composite {amount:f64,color:r.Point,}
pub fn composite(s:Radiance,opacity:f64,edge:Bool,remap:f64,value:r.Point)->Composite {
    let a=1f64-s.through;
    let amount=opacity*(if edge {remap} else {a});
    let gain=if edge&&a>0f64 {amount/a} else {opacity};
    return Composite{amount:amount,color:r.point(compose(value.x,amount,gain,s.light.x),
        compose(value.y,amount,gain,s.light.y),compose(value.z,amount,gain,s.light.z))};
}
