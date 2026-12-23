module StudioPortfieldPlume;
import "portfield_generator_math.ink" as base;
import "portfield_objects.ink" as o;
import "geometry_profile.ink" as g;
import "rig.ink" as r;
import "js_math.ink" as m;
import "js_number.ink" as n;

record Dot {rect:List<f64>,rgba:List<u32>,}
pub fn splats(rows:List<f64>,count:u32,c:o.View)->List<Dot> {
    var result:Buffer<Dot>=Buffer.empty();
    for j in g.indices(count) {
        let i=j*16;
        let a=rows.at_or(i+3,0f64);
        if a!=0f64 {
            let x=c.x+rows.at_or(i,0f64)*c.scale;
            let y=c.y-rows.at_or(i+1,0f64)*c.scale;
            let rx=sqrt(rows.at_or(i+4,0f64))*c.scale;
            let ry=sqrt(rows.at_or(i+8,0f64))*c.scale;
            let rgb=n.uint32(rows.at_or(i+7,0f64));
            let alpha=n.uint32(n.round(base.unit(a)*255f64));
            result=result.push(Dot{rect:[x-rx,y-ry,2f64*rx,2f64*ry],rgba:[rgb&255,wrapping_shr(rgb,8)&255,wrapping_shr(rgb,16)&255,alpha]});
        }
    }
    return result.freeze();
}

record Scan {xs:List<f64>,ys:List<f64>,zs:List<f64>,start:u32,stride:u32,dz:f64,error:Bool,}
pub fn scan(w:f64,h:f64,slices:u32,lo:r.Point,hi:r.Point,c:o.View)->Scan {
    let x0=m.max(0f64,floor(c.x+lo.x*c.scale));
    let x1=m.min(w,ceil((c.x+hi.x*c.scale)));
    let y0=m.max(0f64,floor(c.y-hi.y*c.scale));
    let y1=m.min(h,ceil((c.y-lo.y*c.scale)));
    let count=m.max(0f64,x1-x0)*m.max(0f64,y1-y0)*f64_from_u32(slices);
    if count==0f64 || count>1e6f64 {return Scan{xs:[],ys:[],zs:[],start:0,stride:0,dz:0f64,error:count>1e6f64};}
    let dz=(hi.z-lo.z)/f64_from_u32(slices);
    let xs=g.indices(n.uint32(x1-x0)).map(fn(i)=>(x0+f64_from_u32(i)+0.5f64-c.x)/c.scale);
    let ys=g.indices(n.uint32(y1-y0)).map(fn(i)=>(c.y-(y0+f64_from_u32(i))-0.5f64)/c.scale);
    let zs=g.indices(slices).map(fn(i)=>lo.z+(f64_from_u32(i)+0.5f64)*dz);
    return Scan{xs:xs,ys:ys,zs:zs,start:n.uint32((y0*w+x0)*4f64),stride:n.uint32(w*4f64),dz:dz,error:false};
}
pub fn integrate(rows:List<List<f64>>,dz:f64,density:f64,rgb:u32)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    for samples in rows {
        let optical=foldl(samples,0f64,fn(v)=>fn(acc)=>acc+v);
        let a=n.uint32(n.round(-m.expm1(-optical*dz*density)*255f64));
        if a!=0 {
            out=out.push(wrapping_shr(rgb,16)).push(wrapping_shr(rgb,8)&255).push(rgb&255).push(a);
        } else {out=out.push(0).push(0).push(0).push(0);}
    }
    return out.freeze();
}
