module StudioFormStone;
import "rig.ink" as r;
import "geometry_math.ink" as g;
import "geometry_profile.ink" as poly;
import "js_math.ink" as m;
import "portcurve_shared.ink" as fields;

// The form scripts use Park-Miller, independent of the scene RNG.
fn dice(seed:f64)->f64 {
    let x=floor(m.abs(seed)*7919f64);
    return x-floor(x/2147483646f64)*2147483646f64+1f64;
}
fn next(state:f64)->f64 {
    let x=state*16807f64;
    return x-floor(x/2147483647f64)*2147483647f64;
}
fn draw(state:f64)->f64 {return (state-1f64)/2147483646f64;}
fn tau()->f64 {return 6.283185307179586f64;}
fn up()->r.Point {return r.point(0f64,1f64,0f64);}
fn radial(t:f64)->r.Point {return r.point(m.cos(t),0f64,m.sin(t));}
fn frame(dir:r.Point,t:f64)->r.Matrix {
    let v=g.norm(dir,r.zero());
    let axis=if m.abs(v.y)<0.9f64 {up()} else {r.point(1f64,0f64,0f64)};
    let u=g.norm(r.cross(axis,v),r.zero());
    let x=g.mad(r.scale(u,m.cos(t)),r.cross(u,v),m.sin(t));
    return r.Matrix{x:x,y:v,z:r.cross(x,v)};
}
fn plane(n:r.Point,d:f64)->poly.Plane {return poly.Plane{n:n,d:d};}
fn world(axes:r.Matrix,planes:List<poly.Plane>)->List<poly.Plane> {
    let t=r.transpose(axes);
    return planes.map(fn(p)=>plane(r.apply(t,p.n),p.d));
}
record Crystal {seed:f64,radius:f64,sides:u32,height:f64,tip:f64,bury:f64,taper:f64,chips:u32,glow:f64,grow:f64,delay:f64,}
pub fn quartz()->Crystal {
    return Crystal{seed:1f64,radius:0.12f64,sides:6,height:1f64,tip: -1f64,bury: -1f64,
        taper:0.08f64,chips:0,glow:0f64,grow:0f64,delay:0f64};
}
record Gem {axes:r.Matrix,local:List<poly.Plane>,at:r.Point,axis:r.Point,planes:List<poly.Plane>,options:Crystal,body:f64,}
fn facetPair(v:r.Point,ap:f64,shoulder:f64,body:f64,o:Crystal)->List<poly.Plane> {
    let side=g.unit(g.mad(v,up(),(ap-shoulder)/(body+o.bury)));
    let tip=g.unit(g.mad(r.scale(v,o.tip),up(),shoulder));
    return [plane(side,r.dot(side,g.mad(r.scale(v,ap),up(),0f64-o.bury))),plane(tip,tip.y*(body+o.tip))];
}
fn chip(state:f64,body:f64,shoulder:f64,o:Crystal)->poly.Plane {
    let v=radial(draw(state)*tau());
    let fraction=0.2f64+0.6f64*draw(next(state));
    let slope=next(next(state));
    let n=g.unit(g.mad(v,up(),0.4f64+1.4f64*draw(slope)));
    let p=g.mad(r.scale(v,shoulder*(1f64-fraction)),up(),body+o.tip*fraction);
    return plane(n,r.dot(n,p)-o.radius*(0.15f64+0.3f64*draw(next(slope))));
}
pub fn crystal(at:r.Point,dir:r.Point,options:Crystal)->Gem {
    let o=Crystal{..options,tip:choose(options.tip<0f64,options.radius*1.6f64,options.tip),
        bury:choose(options.bury<0f64,options.radius,options.bury)};
    let body=r.max(0.01f64,o.height-o.tip);
    let n=f64_from_u32(o.sides);
    let ap=o.radius*m.cos(tau()/(2f64*n));
    let shoulder=ap*(1f64-o.taper);
    var state:f64=next(dice(o.seed));
    let spin=draw(state)*tau();
    var rows:List<poly.Plane>=[plane(r.scale(up(),-1f64),o.bury)];
    for i in fields.indices(o.sides) {
        let v=radial(spin+f64_from_u32(i)/n*tau());
        rows=rows.concat(facetPair(v,ap,shoulder,body,o));
    }
    for i in fields.indices(o.chips) {
        rows=rows.concat([chip(next(state),body,shoulder,o)]);
        state=next(next(next(next(state))));
    }
    let basis=frame(dir,draw(next(state))*tau());
    return Gem{axes:basis,local:rows,at:at,axis:basis.y,planes:world(basis,rows),options:o,body:body};
}
pub fn distance(gem:Gem,p:r.Point)->f64 {return poly.convex(gem.planes,p,gem.at,0f64);}
pub fn samples(gem:Gem,res:f64)->List<r.Point> {return surface(cut(gem.local),gem.at,gem.axes,res);}
pub fn born(gem:Gem,p:r.Point)->f64 {
    let o=gem.options;
    let h=r.max(0f64,r.dot(r.sub(p,gem.at),gem.axis)+o.bury);
    return o.delay+h/(o.height+o.bury)*o.grow;
}
record Core {a:r.Point,b:r.Point,radius:f64,strength:f64,}
pub fn core(gem:Gem)->Core {
    let o=gem.options;
    return Core{a:g.mad(gem.at,gem.axis,o.height*0.1f64),b:g.mad(gem.at,gem.axis,gem.body+o.tip*0.4f64),
        radius:o.radius*1.1f64,strength:o.glow};
}
record Cluster {seed:f64,count:u32,low:f64,high:f64,spread:f64,foot:f64,radius:f64,sides:u32,chips:Option<u32>,glow:f64,grow:f64,delay:f64,}
pub fn bunch()->Cluster {
    return Cluster{seed:3f64,count:9,low:0.5f64,high:1.6f64,spread:0.75f64,foot:0.35f64,radius:0.14f64,
        sides:6,chips:None,glow:0f64,grow:0f64,delay:0f64};
}
fn member(o:Cluster,i:u32,k:f64,h:f64,state:f64)->Crystal {
    let chips=o.chips.fold(fn(n)=>n,fn(unit)=>choose(draw(next(state))<0.5f64,1,0));
    return Crystal{..quartz(),radius:h*o.radius*(0.8f64+0.4f64*draw(state)),height:h,sides:o.sides,
        chips:chips,seed:o.seed*31f64+f64_from_u32(i)*7f64,glow:o.glow,grow:o.grow*(h/o.high),
        delay:choose(o.grow!=0f64,o.delay+o.grow*0.35f64*k,0f64)};
}
pub fn cluster(at:r.Point,dir:r.Point,o:Cluster)->List<Gem> {
    let axes=frame(dir,0f64);
    var state:f64=dice(o.seed);
    var out:Buffer<Gem>=Buffer.empty();
    for i in fields.indices(o.count) {
        let k=sqrt(f64_from_u32(i)/f64_from_u32(o.count));
        let side=r.apply(r.transpose(axes),radial(draw(next(state))*tau()));
        state=next(next(state));
        let tilt=o.spread*choose(i==0,0.08f64,0.25f64+0.75f64*k)*(0.7f64+0.5f64*draw(state));
        let d=g.mad(r.scale(axes.y,m.cos(tilt)),side,m.sin(tilt));
        if i!=0 {state=next(state);}
        let h=o.high-(o.high-o.low)*choose(i==0,0f64,0.3f64+0.7f64*k*draw(state));
        let base=g.mad(at,side,o.foot*h*k*(0.5f64+0.5f64*draw(next(state))));
        state=next(next(state));
        out=out.push(crystal(base,d,member(o,i,k,h,state)));
        if o.chips.fold(fn(n)=>false,fn(unit)=>true) {state=next(state);}
    }
    return out.freeze();
}

record Geode {center:r.Point,radius:f64,shell:f64,cut:r.Point,count:u32,seed:f64,grow:f64,delay:f64,bands:List<u32>,}
pub fn nodule(at:r.Point,radius:f64)->Geode {
    return Geode{center:at,radius:radius,shell:0.32f64,cut:r.point(0f64,0f64,1f64),count:160,seed:5f64,
        grow:0f64,delay:0f64,bands:[4,5,6,5,4]};
}
fn noise(o:Geode,p:r.Point)->f64 {return fields.texture(1.3f64/o.radius,3,p.x,p.y,p.z)-0.5f64;}
fn fracture(o:Geode,p:r.Point)->f64 {
    return r.dot(r.sub(p,o.center),g.norm(o.cut,r.zero()))-o.radius*0.06f64*noise(o,p);
}
pub fn shellDistance(o:Geode,p:r.Point)->f64 {
    let d=g.dist(p,o.center);
    let outer=d-o.radius*(1f64+0.08f64*noise(o,p));
    let inner=d-o.radius*(1f64-o.shell)*(1f64+0.1f64*noise(o,g.mad(p,r.sub(p,o.center),1f64)));
    return r.max(0.85f64*fracture(o,p),r.max(outer,0f64-inner));
}
pub fn band(o:Geode,p:r.Point)->Option<u32> {
    let d=g.dist(p,o.center)/o.radius;
    if d>0.93f64 || length(o.bands)==0 {return None;}
    let n=f64_from_u32(length(o.bands));
    let value=(0.93f64-d)/(0.93f64-(1f64-o.shell))*n*1.6f64;
    let index=m.abs(floor(value+2f64*fields.texture(4f64/o.radius,3,p.x,p.y,p.z)));
    return Some(o.bands.at_or(g.unsigned(index-floor(index/n)*n),0));
}
record Lining {at:r.Point,axes:r.Matrix,size:f64,delay:f64,variant:u32,}
record Stone {shell:Geode,templates:List<Gem>,lining:List<Lining>,}
fn liningGem(o:Geode,k:u32)->Gem {
    return crystal(r.zero(),up(),Crystal{..quartz(),radius:0.22f64,seed:o.seed*13f64+f64_from_u32(k),chips:k});
}
fn spiral(i:u32,n:u32)->r.Point {
    let y=1f64-2f64*(f64_from_u32(i)+0.5f64)/f64_from_u32(n);
    return g.mad(r.scale(radial(f64_from_u32(i)*2.399963f64),sqrt(1f64-y*y)),up(),y);
}
pub fn geode(o:Geode)->Stone {
    let radius=o.radius*(1f64-o.shell)*1.02f64;
    var rows:Buffer<Lining>=Buffer.empty();
    var state:f64=dice(o.seed);
    for i in fields.indices(o.count) {
        let d=spiral(i,o.count);
        let p=g.mad(o.center,d,radius);
        if fracture(o,p)<= -0.02f64*o.radius {
            let size=o.radius*(0.16f64+0.22f64*draw(next(state)));
            state=next(next(state));
            let jitter=r.point(draw(state)-0.5f64,draw(next(state))-0.5f64,draw(next(next(state)))-0.5f64);
            state=next(next(next(state)));
            let axes=frame(r.sub(r.scale(jitter,0.5f64),d),draw(state)*6.28f64);
            if o.grow!=0f64 {state=next(state);}
            let delay=choose(o.grow!=0f64,o.delay+o.grow*(0.2f64+0.8f64*draw(state)),0f64);
            rows=rows.push(Lining{at:p,axes:axes,size:size,delay:delay,variant:i-3*g.unsigned(floor(f64_from_u32(i)/3f64))});
        }
    }
    return Stone{shell:o,templates:fields.indices(3).map(fn(i)=>liningGem(o,i)),lining:rows.freeze()};
}

// kv-form samples each cut face in its own tangent coordinates before
// rotating the entire solid. Offsetting the lattice from the unclipped
// plane centre leaves visible holes at small tips and the worn step lip.
record Facet {u:r.Point,v:r.Point,origin:r.Point,corners:List<r.Point>,}
fn clip(points:List<r.Point>,p:poly.Plane)->List<r.Point> {
    var result:Buffer<r.Point>=Buffer.empty();
    var i:u32=0;
    for a in points {
        i=i+1;
        let b=points.at_or(i,points.at_or(0,r.zero()));
        let x=r.dot(p.n,a)-p.d;
        let y=r.dot(p.n,b)-p.d;
        if x<=0f64 {result=result.push(a);}
        if (x<=0f64)!=(y<=0f64) {result=result.push(g.lerp(a,b,x/(x-y)));}
    }
    return result.freeze();
}
fn facet(planes:List<poly.Plane>,i:u32,size:f64)->Facet {
    let face=planes.at_or(i,plane(up(),0f64));
    let origin=r.scale(face.n,face.d);
    let u=frame(face.n,0f64).x;
    let v=r.cross(face.n,u);
    let a=g.mad(origin,u,0f64-size);
    let b=g.mad(origin,u,size);
    var pts:List<r.Point>=[g.mad(a,v,0f64-size),g.mad(b,v,0f64-size),g.mad(b,v,size),g.mad(a,v,size)];
    var j:u32=0;
    for p in planes {
        if i!=j && length(pts)>0 {pts=clip(pts,p);}
        j=j+1;
    }
    return Facet{u:u,v:v,origin:origin,corners:pts};
}
record Cut {planes:List<poly.Plane>,faces:List<Facet>,bound:f64,}
pub fn cut(planes:List<poly.Plane>)->Cut {
    let rows=planes.map(fn(p)=>plane(g.unit(p.n),p.d));
    let size=foldl(rows,0f64,fn(p)=>fn(best)=>r.max(best,m.abs(p.d)))*4f64+1f64;
    let faces=fields.indices(length(rows)).map(fn(i)=>facet(rows,i,size)).filter(fn(q)=>length(q.corners)>=3);
    var bound:f64=0f64;
    for face in faces {
        for p in face.corners {bound=r.max(bound,g.len(p));}
    }
    return Cut{planes:rows,faces:faces,bound:bound+0.02f64};
}
record Span {lo:f64,hi:f64,}
fn extent(points:List<r.Point>,axis:r.Point)->Span {
    var lo:f64=1e9f64;
    var hi:f64= -1e9f64;
    for p in points {
        let d=r.dot(p,axis);
        lo=r.min(lo,d);
        hi=r.max(hi,d);
    }
    return Span{lo:lo,hi:hi};
}
fn facePoints(face:Facet,planes:List<poly.Plane>,res:f64)->List<r.Point> {
    let a=extent(face.corners,face.u);
    let b=extent(face.corners,face.v);
    var out:Buffer<r.Point>=Buffer.empty();
    var y:f64=b.lo;
    var stagger:f64=0f64;
    while y<=b.hi+res*0.5f64 limit 65536 {
        let row=g.mad(face.origin,face.v,y);
        var x:f64=a.lo+stagger;
        while x<=a.hi+res*0.5f64 limit 65536 {
            let p=g.mad(row,face.u,x);
            if poly.convex(planes,p,r.zero(),0f64)<=res*0.35f64 {out=out.push(p);}
            x=x+res;
        }
        stagger=res*0.5f64-stagger;
        y=y+res*0.87f64;
    }
    return out.freeze();
}
pub fn surface(shape:Cut,at:r.Point,axes:r.Matrix,res:f64)->List<r.Point> {
    if res<=0f64 {return [];}
    let basis=r.transpose(axes);
    var out:Buffer<r.Point>=Buffer.empty();
    for face in shape.faces {
        for p in facePoints(face,shape.planes,res) {out=out.push(r.add(at,r.apply(basis,p)));}
    }
    return out.freeze();
}
record ShellPoints {outer:List<r.Point>,inner:List<r.Point>,face:List<r.Point>,}
fn sphereSamples(c:r.Point,radius:f64,res:f64)->List<r.Point> {
    let n=g.unsigned(ceil(2f64*tau()*radius*radius/(res*res*0.8f64)));
    return fields.indices(n).map(fn(i)=>g.mad(c,spiral(i,n),radius));
}
pub fn shellSamples(o:Geode,res:f64)->ShellPoints {
    if res<=0f64 {return ShellPoints{outer:[],inner:[],face:[]};}
    let axes=frame(o.cut,0f64);
    let size=o.radius*1.1f64;
    var pts:Buffer<r.Point>=Buffer.empty();
    var a:f64=0f64-size;
    while a<=size limit 65536 {
        var b:f64=0f64-size;
        while b<=size limit 65536 {
            if a*a+b*b<=o.radius*o.radius*1.2f64 {pts=pts.push(g.mad(g.mad(o.center,axes.x,a),axes.z,b));}
            b=b+res*0.87f64;
        }
        a=a+res;
    }
    return ShellPoints{outer:sphereSamples(o.center,o.radius,res),inner:sphereSamples(o.center,o.radius*(1f64-o.shell),res),
        face:pts.freeze()};
}
// Sample each of the three templates once, then stamp only accepted sites.
pub fn liningSamples(stone:Stone)->List<r.Point> {
    let templates=stone.templates.map(fn(gem)=>samples(gem,0.09f64));
    var out:Buffer<r.Point>=Buffer.empty();
    for q in stone.lining {
        let basis=r.transpose(q.axes);
        for p in templates.at_or(q.variant,[]) {
            out=out.push(g.mad(q.at,r.apply(basis,p),q.size));
        }
    }
    return out.freeze();
}
