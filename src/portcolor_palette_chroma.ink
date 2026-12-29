module Studio.PaletteChroma;
import "portcolor_palette_controls.ink" as d;
import "portcolor_palette_colors.ink" as c;
import "portcolor_core.ink" as core;

record Paint {
    start:List<f64>,end:List<f64>,shadow:List<f64>,a:List<f64>,b:List<f64>,middle:List<f64>,dark:List<f64>,
    directed:Bool,arc:List<f64>,shade:List<f64>,steps:List<u32>,
}
fn component(v:List<f64>,i:u32)->f64 {return v.at_or(i,0f64);}
fn construct(values:List<d.Control>,kind:String,route:String,shade:List<f64>,steps:List<u32>)->Paint {
    let start=d.stop(values,"color",[]);
    let shadow=d.stop(values,"shadow",c.rgb(0));
    let a=c.lab(start);
    let l=component(a,0);
    let opposite=d.stop(values,"opposite",[]);
    let end=if kind=="complementary" && length(opposite)==0 {
        core.opposite(l,component(a,1),component(a,2))
    } else {opposite};
    let b=if length(end)>0 {c.lab(end)} else {[d.number(values,"neutralLightness",l),0f64,0f64]};
    let middle=d.number(values,"neutralLightness",(l+component(b,0))*0.5f64);
    let arc=core.route(component(a,1),component(a,2),component(b,1),component(b,2),route=="decreasing");
    return Paint{start:start,end:end,shadow:shadow,a:a,b:b,middle:[middle,0f64,0f64],dark:c.lab(shadow),
        directed:route!="neutral",arc:arc,shade:shade,steps:steps};
}
pub fn prepare(config:d.Definition)->Result<Paint,String> {
    let values=config.controls;
    let route=config.route.fold(fn(v)=>v,fn(n)=>"neutral");
    let shade=d.endpoints(values,"shade",0.68f64,0f64);
    if !d.has(values,"color") {return Err("A chroma field needs a color");}
    if (route!="neutral" && route!="increasing" && route!="decreasing") ||
        !core.unit(component(shade,0)) || !core.unit(component(shade,1)) ||
        (d.has(values,"neutralLightness") && (route!="neutral" || !core.unit(d.number(values,"neutralLightness",0f64)))) {
        return Err("Use a neutral or directed hue route, with shade and neutral lightness in [0, 1]");
    }
    let steps=config.steps.fold(fn(v)=>v,fn(n)=>[]);
    if config.steps!=None && (length(steps)!=2 || !foldl(steps,true,fn(v)=>fn(ok)=>ok && v>=2 && v<=48)) {
        return Err("Chroma field steps need two integers from 2 to 48");
    }
    return Ok(construct(values,config.kind,route,shade,steps));
}
fn band(t:f64,steps:u32)->f64 {
    return if steps==0 {core.sat(t)} else {core.band(core.sat(t),f64_from_u32(steps))};
}
fn value(p:Paint,x:f64)->List<f64> {
    if p.directed {
        return core.chroma(component(p.a,0),component(p.b,0),component(p.arc,0),component(p.arc,1),
            component(p.arc,2),component(p.arc,3),x);
    }
    if length(p.end)==0 {return d.mixLab(p.a,p.b,x);}
    return if x<=0.5f64 {d.mixLab(p.a,p.middle,x*2f64)} else {d.mixLab(p.middle,p.b,x*2f64-1f64)};
}
pub fn paint(p:Paint,u:f64,v:f64)->List<f64> {
    let x=band(u,p.steps.at_or(0,0));
    let y=band(v,p.steps.at_or(1,0));
    let amount=core.blend(component(p.shade,0),component(p.shade,1),y);
    if amount==1f64 {return p.shadow;}
    if amount==0f64 && x==0f64 {return p.start;}
    if amount==0f64 && x==1f64 && length(p.end)>0 {return p.end;}
    return c.gamut(d.mixLab(value(p,x),p.dark,amount));
}
