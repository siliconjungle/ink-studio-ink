module Studio.SplatBuilder;

import "noise.ink" as noise;
import "rig.ink" as r;
import "marks.ink" as marks;

// builder.js native data path (renderMetadata:false). Flags are the
// renderer's packed word, with the motion kind in the bottom four bits.
record Paint {
    rgb:u32, index:f64, alpha:f64, flags:u32,
    phase:f64, speed:f64, extent:f64, extra:f64,
}
record Face { normal:r.Point, index:f64, }
record Settings {
    seed:u32, palette:List<u32>, random:noise.Stream, light:r.Point,
    born:Option<f64>, wet:Option<f64>,
}
record Builder {
    settings:Settings, count:u32, issue:Option<String>,
    data:Buffer<f32>, faces:Buffer<Option<Face>>, moving:Buffer<u32>, back:Buffer<u32>,
}
record World {
    count:u32, bg:r.Point, issue:Option<String>,
    seed:u32, palette:List<u32>, data:List<f32>, faces:List<Option<Face>>,
    moving:List<u32>, back:List<u32>,
}
record Batch { next:Builder, data:List<f32>, issue:Option<String>, }
record RandomDraw { next:Builder, value:f64, }
record Dab { position:r.Point, face:Face, alpha:f32, flags:f32, rgb:f32, }

pub fn makeBuilder(seed:u32,palette:List<u32>)->Builder {
    return Builder{settings:Settings{seed:seed,palette:palette,random:noise.mulberry32(seed ^ 1540483477),
        light:r.unit(r.point(-0.45f64,0.75f64,0.5f64)),born:None,wet:None},count:0,issue:None,
        data:Buffer.empty(),faces:Buffer.empty(),moving:Buffer.empty(),back:Buffer.empty()};
}
pub fn reseed(b:Builder,seed:u32)->Builder {
    return Builder{..b,settings:Settings{..b.settings,random:noise.mulberry32(seed ^ 1540483477)}};
}
pub fn rr(b:Builder,lo:f64,hi:f64)->RandomDraw {
    let d=noise.range(b.settings.random,lo,hi);
    let s=Settings{..b.settings,random:d.next};
    return RandomDraw{next:Builder{..b,settings:s},value:d.value};
}
pub fn setLight(b:Builder,axis:r.Point)->Builder {
    let s=Settings{..b.settings,light:r.unit(axis)};
    return Builder{..b,settings:s};
}
pub fn field(b:Settings)->noise.Noise { return noise.make_noise(b.seed ^ 2654435769); }
pub fn lit(b:Settings,n:r.Point)->f64 { return r.sat(0.5f64+0.5f64*r.dot(b.light,n)); }

pub fn pigment(bytes:r.Point,alpha:f64)->Paint {
    let rgb=trunc(bytes.x)+256f64*trunc(bytes.y)+65536f64*trunc(bytes.z);
    return Paint{rgb:u32_from_f64(rgb).fold(fn(x)=>x,fn(unit)=>0),index:-1f64,alpha:alpha,flags:0,
        phase:0f64,speed:0f64,extent:0f64,extra:0f64};
}
pub fn swatch(b:Settings,i:u32,alpha:f64)->Paint {
    let h=b.palette.at_or(i,0);
    let rgb=(wrapping_shr(h,16) & 255) | (h & 65280) | ((h & 255)*65536);
    return Paint{rgb:rgb,index:f64_from_u32(i),alpha:alpha,flags:0,
        phase:0f64,speed:0f64,extent:0f64,extra:0f64};
}

fn timed(b:Settings,p:Paint)->Paint {
    let k=p.flags & 15;
    if k==2 || k==3 || (k>=8 && k<=10) || k>=14 { return p; }
    let birth=b.born.fold(fn(x)=>x,fn(unit)=>0f64);
    if b.born!=None && is_finite(birth) { return Paint{..p,flags:p.flags+512,extra:birth}; }
    let wet=b.wet.fold(fn(x)=>x,fn(unit)=>0f64);
    if b.wet!=None && is_finite(wet) { return Paint{..p,flags:p.flags+1024,extra:wet}; }
    return p;
}

fn append(data:Buffer<f32>,v:r.Point,c:marks.Covariance,p:Paint)->Buffer<f32> {
    let row=[v.x,v.y,v.z,p.alpha,c.first.x,c.first.y,c.first.z,f64_from_u32(p.rgb),
        c.rest.x,c.rest.y,c.rest.z,f64_from_u32(p.flags),p.phase,p.speed,p.extent,p.extra];
    var out:Buffer<f32>=data;
    for x in row { out=out.push(f32_from_f64(x)); }
    return out;
}
pub fn push(b:Builder,v:r.Point,c:marks.Covariance,paint:Paint,n:Option<r.Point>)->Builder {
    let p=timed(b.settings,paint);
    let k=p.flags & 15;
    var moving:Buffer<u32>=b.moving;
    var back:Buffer<u32>=b.back;
    if k==2 || k==3 || k==5 || k==6 { moving=moving.push(b.count); }
    if (p.flags & 64)!=0 { back=back.push(b.count); }
    let face=n.map(fn(axis)=>Face{normal:axis,index:p.index});
    return Builder{..b,count:b.count+1,data:append(b.data,v,c,p),
        faces:b.faces.push(face),moving:moving,back:back};
}
pub fn iso(b:Builder,v:r.Point,radius:f64,p:Paint)->Builder {
    return push(b,v,marks.round_mark(radius),p,None);
}
pub fn dab(b:Builder,v:r.Point,n:r.Point,e:r.Point,a:f64,width:f64,depth:f64,p:Paint)->Builder {
    return push(b,v,marks.surface_mark(n,e,a,width,depth),p,Some(n));
}
pub fn disc(b:Builder,v:r.Point,n:r.Point,width:f64,depth:f64,p:Paint)->Builder {
    return match marks.axial_mark(n,depth,width) {
        Ok(c)=>push(b,v,c.covariance,p,Some(c.normal)),
        Err(issue)=>Builder{..b,issue:Some(issue)},
    };
}
pub fn stick(b:Builder,v:r.Point,axis:r.Point,along:f64,width:f64,p:Paint)->Builder {
    return match marks.axial_mark(axis,along,width) {
        Ok(c)=>push(b,v,c.covariance,p,None),
        Err(issue)=>Builder{..b,issue:Some(issue)},
    };
}

pub fn finish(b:Builder)->World {
    let h=b.settings.palette.at_or(0,0);
    let bg=r.point(f64_from_u32(wrapping_shr(h,16) & 255),f64_from_u32(wrapping_shr(h,8) & 255),f64_from_u32(h & 255));
    return World{count:b.count,bg:bg,issue:b.issue,seed:b.settings.seed,palette:b.settings.palette,data:b.data.freeze(),faces:b.faces.freeze(),
        moving:b.moving.freeze(),back:b.back.freeze()};
}
pub fn take(b:Builder)->Batch {
    let next=Builder{..b,count:0,issue:None,data:Buffer.empty(),faces:Buffer.empty(),moving:Buffer.empty(),back:Buffer.empty()};
    return Batch{next:next,issue:b.issue,data:b.data.freeze()};
}
pub fn dabAt(w:World,index:u32)->Option<Dab> {
    let i=index*16;
    let v=r.point(f64_from_f32(w.data.at_or(i,0.0)),f64_from_f32(w.data.at_or(i+1,0.0)),
        f64_from_f32(w.data.at_or(i+2,0.0)));
    return w.faces.at_or(index,None).map(fn(f)=>Dab{position:v,face:f,alpha:w.data.at_or(i+3,0.0),
        flags:w.data.at_or(i+11,0.0),rgb:w.data.at_or(i+7,0.0)});
}
