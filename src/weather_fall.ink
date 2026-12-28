module Studio.WeatherFall;
import "splat_builder.ink" as b;
import "rig.ink" as r;
import "portsky_core.ink" as k;

// KIT.weather.fall, kit/kz-weather.js. The private random stream is
// independent of the builder. Each rejected candidate consumes two draws.
record Options {
    kind:String,seed:f64,n:u32,top:f64,rad:f64,box:Option<List<f64>>,cols:List<u32>,
    size:f64,speed:f64,len:f64,sway:Option<f64>,windX:f64,windZ:f64,worldSpace:Bool,profile:Bool,
}
pub fn defaults()->Options {
    return Options{kind:"snow",seed:61f64,n:300,top:7f64,rad:0f64,box:None,cols:[3],
        size:0f64,speed:0f64,len:0.09f64,sway:None,windX:0f64,windZ:0f64,worldSpace:false,profile:false};
}
// Carry the builder's precipitation descriptor alongside the affected
// rows. Nonspatial snow uses fallingSnowRanges, which omits profile.
record Range {first:u32,end:u32,spatial:Bool,profile:Bool,}
record Batch {next:b.Builder,laid:u32,descriptor:Option<Range>,}
record Stream {next:b.Builder,seed:f64,}
record Style {box:List<f64>,size:f64,speed:f64,sway:f64,spatial:Bool,}
fn style(o:Options)->Style {
    let rain=o.kind=="rain";
    let leaf=o.kind=="leaf";
    let rad=choose(o.rad==0f64,6f64,o.rad);
    let box=o.box.fold(fn(a)=>a,fn(unit)=>[-rad,rad,-rad,rad]);
    let size=choose(o.size!=0f64,o.size,choose(rain,0.012f64,choose(leaf,0.07f64,0.025f64)));
    let speed=choose(o.speed!=0f64,o.speed,choose(rain,9f64,choose(leaf,0.9f64,0.6f64)));
    let sway=o.sway.fold(fn(x)=>x,fn(unit)=>choose(leaf,0.35f64,choose(o.kind=="snow",0.12f64,0f64)));
    return Style{box:box,size:size,speed:speed,sway:sway,spatial:o.worldSpace&&(rain||o.kind=="snow")};
}
fn put(builder:b.Builder,o:Options,s:Style,at:r.Point,height:f64,d:k.Drop)->b.Builder {
    let i=u32_from_f64(d.color).fold(fn(x)=>x,fn(unit)=>0);
    let rain=o.kind=="rain";
    let leaf=o.kind=="leaf";
    let alpha=choose(rain,1.1f64,choose(leaf,3f64,2.2f64));
    let flags:u32=choose(rain,choose(o.profile&&!s.spatial,8210,18),31);
    let p=b.Paint{..b.swatch(builder.settings,o.cols.at_or(i,0),alpha),
        flags:flags,phase:d.phase,speed:d.velocity,extent:height,extra:d.extent};
    let axis=r.point(d.axis.at_or(0,0f64),d.axis.at_or(1,0f64),d.axis.at_or(2,0f64));
    if rain {return b.stick(builder,at,axis,choose(o.len==0f64,0.09f64,o.len),s.size,p);}
    return b.disc(builder,at,axis,s.size,choose(leaf,s.size*0.2f64,s.size),p);
}
fn attempt(prev:Stream,o:Options,s:Style,ground:fn(f64,f64)->f64)->Stream {
    let c=k.candidate(prev.seed,s.box,o.rad!=0f64,o.rad);
    if c.outside {return Stream{..prev,seed:c.state};}
    let height=o.top-ground(c.x,c.z);
    if height<=0.1f64 {return Stream{..prev,seed:c.state};}
    let d=k.drop(c.state,f64_from_u32(length(o.cols)),o.kind,s.speed,s.sway,o.windX,o.windZ,s.spatial||o.profile);
    let next=put(prev.next,o,s,r.point(c.x,o.top,c.z),height,d);
    return Stream{next:next,seed:d.state};
}
fn invalid(builder:b.Builder,reason:String)->Batch {
    return Batch{next:b.Builder{..builder,issue:Some(reason)},laid:0,descriptor:None};
}
pub fn fall(builder:b.Builder,o:Options,ground:fn(f64,f64)->f64)->Batch {
    let s=style(o);
    if s.spatial&&(!is_finite(s.speed)||s.speed<=0f64||!is_finite(o.top)) {
        return invalid(builder,"World precipitation needs finite height and positive fall speed");
    }
    if length(s.box)!=4||length(o.cols)==0 {return invalid(builder,"Expected a precipitation box and palette");}
    let first=builder.count;
    let start=Stream{next:builder,seed:k.seed(choose(o.seed==0f64,61f64,o.seed))};
    let out=repeat_until(choose(o.n==0,300,o.n),start,fn(a)=>false,fn(i)=>fn(a)=>attempt(a,o,s,ground));
    let end=out.next.count;
    let emitRange=(s.spatial||o.kind=="snow")&&end>first;
    let range=Range{first:first,end:end,spatial:s.spatial,profile:o.profile&&s.spatial};
    return Batch{next:out.next,laid:end-first,descriptor:if emitRange {Some(range)} else {None}};
}
