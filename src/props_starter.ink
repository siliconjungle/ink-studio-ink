module Studio.PropsStarter;
import "props_library.ink" as p;
import "rig.ink" as r;
import "js_math.ink" as m;

// kpy-props at ee23e527. Each maker returns its ordered sculpt calls,
// in world coordinates. Keep optional materials, random seeds and curve
// parameters so callers can sample or submit them at their own resolution.
record Facet {size:r.Point,faces:u32,seed:u32,top:String,tilt:f64,edge:f64,}
record Canopy {size:r.Point,lobes:u32,cluster:f64,bump:f64,seed:u32,}
record Tube {end:r.Point,base:f64,tip:f64,}
enum Profile {Stump(f64),Flat(f64),Pot(f64),}
record Lathe {h:f64,profile:Profile,maxRadius:Option<f64>,}
record Barrel {h:f64,radius:f64,hoop:String,}
record Crate {size:r.Point,edge:String,}
enum Shape {Facet(Facet),Canopy(Canopy),Tube(Tube),Ball(r.Point),Lathe(Lathe),Barrel(Barrel),Crate(Crate),}
record Part {at:r.Point,mat:String,res:f64,shape:Shape,}
record Built {key:String,q:p.Site,px:f64,parts:List<Part>,}

fn weighted(key:String,roles:List<String>,w:f64)->p.Prop {
    return p.Prop{..p.prop(key,roles),weight:w};
}
pub fn starter()->p.Library {
    let pebble=p.Prop{..weighted("pebble",["stone"],3f64),size:Some(p.span(0.7f64,1.3f64))};
    let mushroom=p.Prop{..weighted("mushroom",["stem","cap"],1.5f64),
        vary:[p.vary("h",4f64,6f64),p.vary("lean",-0.6f64,0.6f64)]};
    let tuft=p.Prop{..weighted("tuft",["leaf"],3f64),size:Some(p.span(0.8f64,1.3f64))};
    let twig=p.Prop{..p.prop("twig",["wood"]),vary:[p.vary("len",6f64,10f64)]};
    let litter=p.Prop{..weighted("litter",["litter"],1.5f64),vary:[p.vary("w",5f64,8f64)]};
    let log=p.Prop{..weighted("log",["bark"],0.6f64),vary:[p.vary("len",12f64,18f64),p.vary("r",2.2f64,3f64)]};
    let stump=p.Prop{..weighted("stump",["bark"],0.5f64),vary:[p.vary("h",4f64,7f64),p.vary("r",3f64,4.5f64)]};
    let crate=p.Prop{..weighted("crate",["wood"],0.4f64),vary:[p.vary("k",0.8f64,1.2f64)]};
    return p.library("starter",[pebble,weighted("stones",["stone"],2f64),mushroom,p.prop("mushrooms",["stem","cap"]),
        tuft,weighted("flowers",["leaf","bloom"],2f64),twig,litter,log,stump,
        weighted("bucket",["wood","iron"],0.4f64),crate,weighted("sack",["cloth"],0.4f64),weighted("pot",["clay"],0.4f64)]);
}
fn tau()->f64 {return 6.283185307179586f64;}
fn mat(f:p.Frame,role:String)->String {return p.resolve(f.style,role);}
fn seed(f:p.Frame,i:u32)->u32 {
    return u32_from_f64(floor(p.rnd(f,i)*999f64)).fold(fn(n)=>n,fn(u)=>0);
}
fn size(f:p.Frame,x:f64,y:f64,z:f64)->r.Point {return r.scale(r.point(x,y,z),f.unit);}
fn tube(f:p.Frame,a:r.Point,b:r.Point,x:f64,y:f64,role:String,res:f64)->Part {
    let t=Tube{end:b,base:x*f.unit,tip:y*f.unit};
    return Part{at:a,mat:mat(f,role),res:res*f.px,shape:Shape.Tube(t)};
}
fn ball(f:p.Frame,at:r.Point,radii:r.Point,role:String)->Part {
    return Part{at:at,mat:mat(f,role),res:0.6f64*f.px,shape:Shape.Ball(radii)};
}
fn turned(f:p.Frame,at:r.Point,profile:Profile,h:f64,maxRadius:Option<f64>,role:String,res:f64)->Part {
    let lathe=Lathe{h:h*f.unit,profile:profile,maxRadius:maxRadius};
    return Part{at:at,mat:mat(f,role),res:res*f.px,shape:Shape.Lathe(lathe)};
}
pub fn radius(profile:Profile,t:f64)->f64 {
    return match profile {
        Profile.Stump(base)=>base*(1.15f64-0.15f64*t),
        Profile.Flat(base)=>base,
        Profile.Pot(unit)=>unit*(2f64+1.3f64*m.sin(r.pi()*m.min(1f64,t*1.15f64))-(if t>0.85f64 {0.4f64} else {0f64})),
    };
}

pub fn pebble(f:p.Frame)->List<Part> {
    let rock=Facet{size:size(f,2.4f64,1.4f64,2f64),faces:6,seed:seed(f,0),top:"",tilt:0.15f64,edge:0f64};
    return [Part{at:p.at(f,0f64,0.6f64,0f64),mat:mat(f,"stone"),res:f.px*0.7f64,shape:Shape.Facet(rock)}];
}
fn stone(f:p.Frame,i:u32)->Part {
    // The central stone consumes an angle draw but no radius draw.
    let angle=p.rnd(f,if i==0 {1} else {3*i})*tau();
    let d=if i==0 {0f64} else {3f64+p.rnd(f,3*i+1)*2f64};
    let k=if i==0 {1.1f64} else {0.7f64};
    let at=p.at(f,m.cos(angle)*d,0.8f64*k,m.sin(angle)*d);
    let rock=Facet{size:size(f,3f64*k,2f64*k,2.6f64*k),faces:7,seed:seed(f,3*i+2),top:mat(f,"moss"),tilt:0.2f64,edge:1f64};
    return Part{at:at,mat:mat(f,"stone"),res:f.px*0.7f64,shape:Shape.Facet(rock)};
}
pub fn stones(f:p.Frame)->List<Part> {
    let pair=[stone(f,0),stone(f,1)];
    return if p.rnd(f,0)<0.5f64 {pair} else {pair.concat([stone(f,2)])};
}
fn cap(f:p.Frame,h:f64,x:f64,z:f64,lean:f64)->List<Part> {
    let at=p.at(f,x+lean,h,z);
    let extent=f.unit*h;
    return [tube(f,p.at(f,x,0f64,z),at,0.8f64,0.7f64,"stem",0.6f64),
        ball(f,at,r.point(extent*0.5f64,extent*0.26f64,extent*0.5f64),"cap")];
}
pub fn mushroom(f:p.Frame)->List<Part> {
    return cap(f,p.variation(f,"h"),0f64,0f64,p.variation(f,"lean"));
}
fn clusterCap(f:p.Frame,i:u32)->List<Part> {
    let a=p.rnd(f,if i==0 {1} else {4*i})*tau();
    let d=if i==0 {0f64} else {2.5f64+p.rnd(f,4*i+1)*1.5f64};
    let draw=p.rnd(f,4*i+2);
    let h=if i==0 {5f64+draw} else {3f64+draw*1.5f64};
    return cap(f,h,m.cos(a)*d,m.sin(a)*d,(p.rnd(f,4*i+3)-0.5f64)*0.8f64);
}
pub fn mushrooms(f:p.Frame)->List<Part> {
    let pair=clusterCap(f,0).concat(clusterCap(f,1));
    return if p.rnd(f,0)<0.5f64 {pair} else {pair.concat(clusterCap(f,2))};
}
fn canopy(f:p.Frame,at:r.Point,extent:r.Point,role:String,cluster:f64,i:u32)->Part {
    let leaves=Canopy{size:extent,lobes:2,cluster:cluster,bump:1f64,seed:seed(f,i)};
    return Part{at:at,mat:mat(f,role),res:0f64,shape:Shape.Canopy(leaves)};
}
pub fn tuft(f:p.Frame)->List<Part> {
    return [canopy(f,p.at(f,0f64,1.6f64,0f64),size(f,2.6f64,2.2f64,2.6f64),"leaf",3f64,0)];
}
pub fn flowers(f:p.Frame)->List<Part> {
    return [canopy(f,p.at(f,0f64,1.6f64,0f64),size(f,3f64,2.2f64,3f64),"leaf",3f64,0),
        canopy(f,p.at(f,0.6f64,3.6f64,0.4f64),size(f,1.8f64,1.1f64,1.8f64),"bloom",2f64,1)];
}
pub fn twig(f:p.Frame)->List<Part> {
    let n=p.variation(f,"len");
    let a=p.at(f,-n/2f64,0.6f64,0f64);
    let b=p.at(f,n/2f64,0.6f64,(p.rnd(f,0)-0.5f64)*2f64);
    return [tube(f,a,b,0.6f64,0.5f64,"wood",0.5f64),
        tube(f,p.at(f,n*0.1f64,0.6f64,0f64),p.at(f,n*0.3f64,0.6f64,2.5f64),0.5f64,0.45f64,"wood",0.5f64)];
}
pub fn litter(f:p.Frame)->List<Part> {
    let w=p.variation(f,"w");
    let radii=size(f,w*0.45f64,0.7f64,w*0.35f64);
    var out:Buffer<Part>=Buffer.empty();
    for i in 0..3 {
        let a=p.rnd(f,if i==0 {0} else {i*2-1})*tau();
        let d=if i==0 {0f64} else {p.rnd(f,i*2)*w*0.5f64};
        out=out.push(ball(f,p.at(f,m.cos(a)*d,0.2f64,m.sin(a)*d),radii,"litter"));
    }
    return out.freeze();
}
pub fn log(f:p.Frame)->List<Part> {
    let n=p.variation(f,"len");
    let d=p.variation(f,"r");
    let a=p.at(f,-n/2f64,d*0.85f64,0f64);
    let b=p.at(f,n/2f64,d*0.8f64,0f64);
    var parts:Buffer<Part>=buffer([tube(f,a,b,d,d*0.92f64,"bark",0.7f64)]);
    if mat(f,"wood")!="" {
        parts=parts.push(tube(f,b,p.at(f,n/2f64+0.4f64,d*0.8f64,0f64),d*0.85f64,d*0.85f64,"wood",0.6f64));
    }
    if mat(f,"moss")!="" {
        parts=parts.push(ball(f,p.at(f,-n*0.15f64,d*1.7f64,0f64),size(f,n*0.22f64,0.9f64,d*0.8f64),"moss"));
    }
    return parts.freeze();
}
pub fn stump(f:p.Frame)->List<Part> {
    let h=p.variation(f,"h");
    let d=p.variation(f,"r");
    let bark=turned(f,f.q.p,Profile.Stump(d*f.unit),h,None,"bark",0.7f64);
    var parts:Buffer<Part>=buffer([bark]);
    if mat(f,"wood")!="" {
        let wood=Profile.Flat(d*0.88f64*f.unit);
        parts=parts.push(turned(f,p.at(f,0f64,h-0.4f64,0f64),wood,0.6f64,None,"wood",0.6f64));
    }
    for i in 0..3 {
        let a=f64_from_u32(i)/3f64*tau()+p.rnd(f,i);
        let x=m.cos(a);
        let z=m.sin(a);
        let base=p.at(f,x*d*0.7f64,1.2f64,z*d*0.7f64);
        let foot=p.at(f,x*(d+2.5f64),0f64,z*(d+2.5f64));
        parts=parts.push(tube(f,base,foot,1.1f64,0.6f64,"bark",0.6f64));
    }
    return parts.freeze();
}
pub fn bucket(f:p.Frame)->List<Part> {
    let b=Barrel{h:5f64*f.unit,radius:2.6f64*f.unit,hoop:mat(f,"iron")};
    return [Part{at:f.q.p,mat:mat(f,"wood"),res:0f64,shape:Shape.Barrel(b)}];
}
pub fn crate(f:p.Frame)->List<Part> {
    let k=p.variation(f,"k");
    let wood=mat(f,"wood");
    let boards=mat(f,"planks");
    let c=Crate{size:size(f,4.5f64*k,4f64*k,4.5f64*k),edge:wood};
    return [Part{at:f.q.p,mat:if boards=="" {wood} else {boards},res:0f64,shape:Shape.Crate(c)}];
}
pub fn sack(f:p.Frame)->List<Part> {
    let base=ball(f,p.at(f,0f64,2.4f64,0f64),size(f,3f64,2.8f64,2.6f64),"cloth");
    let tie=tube(f,p.at(f,0f64,4.6f64,0f64),p.at(f,0.2f64,6f64,0f64),0.9f64,1.2f64,"cloth",0.5f64);
    return [base,tie];
}
pub fn pot(f:p.Frame)->List<Part> {
    return [turned(f,f.q.p,Profile.Pot(f.unit),5f64,Some(3.3f64*f.unit),"clay",0.6f64)];
}

fn parts(f:p.Frame)->List<Part> {
    if f.key=="pebble" {return pebble(f);}
    if f.key=="stones" {return stones(f);}
    if f.key=="mushroom" {return mushroom(f);}
    if f.key=="mushrooms" {return mushrooms(f);}
    if f.key=="tuft" {return tuft(f);}
    if f.key=="flowers" {return flowers(f);}
    if f.key=="twig" {return twig(f);}
    if f.key=="litter" {return litter(f);}
    if f.key=="log" {return log(f);}
    if f.key=="stump" {return stump(f);}
    if f.key=="bucket" {return bucket(f);}
    if f.key=="crate" {return crate(f);}
    if f.key=="sack" {return sack(f);}
    if f.key=="pot" {return pot(f);}
    return [];
}
pub fn make(f:p.Frame)->Built {
    return Built{key:f.key,q:f.q,px:f.px,parts:parts(f)};
}
pub fn place(key:String,q:p.Site,style:p.Look)->Result<Option<Built>,String> {
    return p.place<Built>(starter(),key,q,style,fn(f)=>make(f));
}
pub fn assign(lib:p.Library,sites:List<p.Site>,style:p.Look,o:p.Selection)->List<Built> {
    return p.assign<Built>(lib,sites,style,o,fn(f)=>make(f));
}
