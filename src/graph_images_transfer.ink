module Studio.GraphImageTransfer;
import "graph_images.ink" as g;
import "graph_images_color.ink" as color;
import "graph_images_ports.ink" as ports;
import "graph_images_adjust.ink" as adjust;
import "graph_images_swatches.ink" as swatch;
import "portimages_core.ink" as k;
import "portcolor_core.ink" as math;
import "pixel_labels.ink" as labels;
import "rig.ink" as r;

// Shared serializable stop model. Color pins are associated in the chosen
// interpolation space only after all authored coordinates are validated.
enum Value {Number(f64),Color(swatch.Swatch),RGBA(color.Pixel),}
record Stop {
    id:Option<String>,at:f64,value:Value,interpolation:Option<String>,
    incoming:Option<g.Pair>,outgoing:Option<g.Pair>,
}
record Definition {stops:List<Stop>,interpolation:String,address:String,}
record Ramp {curve:Definition,colorSpace:String,interpolationSpace:String,}
record Preset {kind:String,label:String,value:Definition,}
pub fn stop(at:f64,value:Value)->Stop {
    return Stop{id:None,at:at,value:value,interpolation:None,incoming:None,outgoing:None};
}
pub fn scalar(at:f64,value:f64)->Stop {return stop(at,Value.Number(value));}
pub fn hex(at:f64,value:String)->Stop {return stop(at,Value.Color(swatch.Swatch.Hex(value)));}
pub fn rgba(at:f64,red:f64,green:f64,blue:f64,a:f64)->Stop {
    return stop(at,Value.RGBA(color.pixel(r.point(red,green,blue),a)));
}
pub fn definition(stops:List<Stop>)->Definition {return Definition{stops:stops,interpolation:"linear",address:"clamp"};}
pub fn gradientRamp(d:Definition)->Ramp {return Ramp{curve:d,colorSpace:"srgb",interpolationSpace:"native"};}
fn named(id:String,s:Stop)->Stop {return Stop{..s,id:Some(id)};}
fn stock(kind:String,label:String,mode:String,stops:List<Stop>)->Preset {
    return Preset{kind:kind,label:label,value:Definition{..definition(stops),interpolation:mode}};
}
pub fn preset(name:String)->Result<Preset,String> {
    if name=="linear" {
        return Ok(stock("curve","Linear","linear",[named("black",scalar(0f64,0f64)),named("white",scalar(1f64,1f64))]));
    }
    if name=="soft-contrast" {
        let low=Stop{..scalar(0f64,0.04f64),outgoing:Some(g.pair(0.16f64,0.04f64))};
        let mid=Stop{..scalar(0.48f64,0.43f64),incoming:Some(g.pair(0.34f64,0.27f64)),outgoing:Some(g.pair(0.64f64,0.62f64))};
        let high=Stop{..scalar(1f64,0.97f64),incoming:Some(g.pair(0.83f64,0.95f64))};
        return Ok(stock("curve","Soft contrast","bezier",[named("black",low),named("middle",mid),named("white",high)]));
    }
    if name=="lifted-ink" {
        return Ok(stock("curve","Lifted ink","smooth",[named("black",scalar(0f64,0.14f64)),
            named("middle",scalar(0.38f64,0.51f64)),named("white",scalar(1f64,0.91f64))]));
    }
    if name=="copper-tide" {
        return Ok(stock("ramp","Copper Tide","linear",[named("shadow",hex(0f64,"#1b2037")),named("water",hex(0.32f64,"#3b8187")),
            named("copper",hex(0.67f64,"#dd8d53")),named("light",hex(1f64,"#fff0bc"))]));
    }
    if name=="silver-mist" {
        return Ok(stock("ramp","Silver Mist","smooth",[named("shadow",hex(0f64,"#202330")),
            named("fog",hex(0.58f64,"#809baa")),named("light",hex(1f64,"#eff5e8"))]));
    }
    if name=="night-signal" {
        return Ok(stock("ramp","Night Signal","step",[named("shadow",hex(0f64,"#201a34")),named("signal",hex(0.4f64,"#964966")),
            named("ember",hex(0.72f64,"#fb9c62")),named("light",hex(1f64,"#ffe4aa"))]));
    }
    return Err(string_concat("Unknown material transfer preset ",name));
}
pub fn runTransferPreset(name:String)->Result<Preset,String> {return preset(name);}

fn interpolation(mode:String)->Bool {return mode=="linear" || mode=="smooth" || mode=="step" || mode=="bezier";}
fn letter(c:u32)->Bool {return (c>=65 && c<=90) || (c>=97 && c<=122);}
fn validId(id:String)->Bool {
    let n=string_byte_len(id);
    if n<1 || n>100 || !letter(labels.byte(id,0)) {return false;}
    var ok:Bool=true;
    for i in k.seq(n) {
        let c=labels.byte(id,i);
        if !letter(c) && (c<48 || c>57) && c!=95 && c!=46 && c!=45 {ok=false;}
    }
    return ok;
}
fn badHandle(value:Option<g.Pair>,scalar:Bool)->Bool {
    return value.fold(fn(p)=>!g.finitePair(p) || (!scalar && !g.unit(p.y)),fn(u)=>false);
}
fn invalidCoordinate()->String {return "Curve stop coordinates must be finite and strictly increasing";}
fn validate(d:Definition,isScalar:Bool)->Result<Bool,String> {
    let count=length(d.stops);
    if count<2 || count>256 || !interpolation(d.interpolation) || (d.address!="clamp" && d.address!="repeat") {
        return Err("Use 2–256 stops, step, linear, smooth or bezier interpolation, and clamp or repeat addressing");
    }
    var names:List<String>=[];
    var issue:String="";
    for s in d.stops {
        if !is_finite(s.at) && issue=="" {issue=invalidCoordinate();}
        if s.id!=None {
            let name=g.get(s.id,"");
            if issue=="" && (!validId(name) || foldl(names,false,fn(v)=>fn(seen)=>seen || v==name)) {
                issue="Curve stop IDs must be unique and valid";
            }
            names=names.concat([name]);
        }
        let mode=g.get(s.interpolation,d.interpolation);
        if !interpolation(mode) && issue=="" {issue=string_concat("Unknown curve segment interpolation ",mode);}
        if issue=="" && (badHandle(s.incoming,isScalar) || badHandle(s.outgoing,isScalar)) {
            issue="Curve handles need a finite input coordinate and a valid output coordinate";
        }
    }
    if issue!="" {return Err(issue);}
    return Ok(true);
}

record Knot {at:f64,value:f64,pin:color.Pixel,}
record Segment {mode:String,x1:f64,x2:f64,y1:f64,y2:f64,}
record Sampler {
    colorSpace:String,leave:color.Curve,repeat:Bool,stops:List<Knot>,positions:List<f64>,segments:List<Segment>,
}
fn empty()->Knot {return Knot{at:0f64,value:0f64,pin:color.pixel(r.zero(),0f64)};}
fn numeric(v:Value)->Result<f64,String> {
    return match v {
        Value.Number(n)=>if is_finite(n) {Ok(n)} else {Err("Curve outputs must be finite")},
        Value.Color(c)=>Err("Curve outputs must be finite"),
        Value.RGBA(p)=>Err("Curve outputs must be finite"),
    };
}
fn pinColor(s:swatch.Swatch,name:String)->Result<color.Pixel,String> {
    let rgb=swatch.resolve(s,name,!g.linear(name))?;
    return Ok(color.pixel(rgb,1f64));
}
fn readPin(v:Value,name:String)->Result<color.Pixel,String> {
    return match v {
        Value.Number(n)=>Err("Ramp colors need #rrggbb, packed RGB or a normalized RGB triple"),
        Value.RGBA(p)=>Ok(p),
        Value.Color(s)=>pinColor(s,name),
    };
}
fn knot(s:Stop,name:String,curve:color.Curve)->Result<Knot,String> {
    if name=="none" {
        let x=numeric(s.value)?;
        return Ok(Knot{..empty(),at:s.at,value:x});
    }
    let p=readPin(s.value,name)?;
    if !g.linear(name) && (!g.unit(p.rgb.x) || !g.unit(p.rgb.y) || !g.unit(p.rgb.z)) {
        return Err("Display-encoded ramp pin RGB must be in [0, 1]");
    }
    let rgb=color.apply(curve,p.rgb);
    if !g.unit(p.a) || !color.finite(rgb) {return Err("Ramp pins need finite RGB and unit alpha");}
    return Ok(Knot{at:s.at,value:0f64,pin:color.pixel(r.scale(rgb,p.a),p.a)});
}
fn knots(d:Definition,name:String,curve:color.Curve)->Result<List<Knot>,String> {
    let checked=validate(d,name=="none")?;
    var pins:Buffer<Knot>=Buffer.empty();
    var issue:String="";
    for s in d.stops {
        let q=knot(s,name,curve);
        if issue=="" {issue=q.fold(fn(v)=>"",fn(e)=>e);}
        pins=pins.push(q.fold(fn(v)=>v,fn(e)=>empty()));
    }
    if issue!="" {return Err(issue);}
    return Ok(pins.freeze());
}
fn segment(a:Stop,b:Stop,lo:f64,hi:f64,mode:String)->Segment {
    let width=b.at-a.at;
    let first=a.outgoing;
    let last=b.incoming;
    let x1=first.fold(fn(p)=>(p.x-a.at)/width,fn(u)=>1f64/3f64);
    let x2=last.fold(fn(p)=>(p.x-a.at)/width,fn(u)=>2f64/3f64);
    let y1=first.fold(fn(p)=>p.y,fn(u)=>k.mix(lo,hi,1f64/3f64));
    let y2=last.fold(fn(p)=>p.y,fn(u)=>k.mix(lo,hi,2f64/3f64));
    return Segment{mode:g.get(a.interpolation,mode),x1:x1,x2:x2,y1:y1,y2:y2};
}
fn linear()->Segment {return Segment{mode:"linear",x1:0f64,x2:1f64,y1:0f64,y2:1f64};}
fn segments(d:Definition,points:List<Knot>,isScalar:Bool)->Result<List<Segment>,String> {
    let count=length(points);
    let span=points.at_or(count-1,empty()).at-points.at_or(0,empty()).at;
    if d.address=="repeat" && !is_finite(span) {return Err("Curve stop span must be finite");}
    let stops=buffer(d.stops);
    let knots=buffer(points);
    let fallback=scalar(0f64,0f64);
    var out:Buffer<Segment>=Buffer.empty();
    var issue:String="";
    for i in k.seq(count-1) {
        let a=stops.at_or(i,fallback);
        let b=stops.at_or(i+1,fallback);
        let width=b.at-a.at;
        if issue=="" && (width<=0f64 || !is_finite(width)) {issue=invalidCoordinate();}
        let lo=if isScalar {knots.at_or(i,empty()).value} else {0f64};
        let hi=if isScalar {knots.at_or(i+1,empty()).value} else {1f64};
        let s=segment(a,b,lo,hi,d.interpolation);
        if s.mode=="bezier" && issue=="" && (!g.unit(s.x1) || !g.unit(s.x2) || s.x1>s.x2) {
            issue="Bezier handles must be ordered inside their segment";
        }
        out=out.push(s);
    }
    if issue!="" {return Err(issue);}
    return Ok(out.freeze());
}
fn sampler(d:Definition,name:String,working:String)->Result<Sampler,String> {
    let points=knots(d,name,color.prepare(name,working))?;
    let spans=segments(d,points,name=="none")?;
    return Ok(Sampler{colorSpace:name,leave:color.prepare(working,name),repeat:d.address=="repeat",
        stops:points,positions:points.map(fn(p)=>p.at),segments:spans});
}
pub fn ramp(def:Ramp)->Result<Sampler,String> {
    let mode=def.interpolationSpace;
    if !g.color(def.colorSpace) || (mode!="native" && mode!="linear") {
        return Err("Material gradient needs a supported color space and native or linear interpolation");
    }
    let working=if mode=="linear" {adjust.linearSpace(def.colorSpace)} else {def.colorSpace};
    return sampler(def.curve,def.colorSpace,working);
}

record Interval {a:Knot,b:Knot,segment:Segment,t:f64,}
fn interval(s:Sampler,x:f64)->Interval {
    let n=length(s.stops);
    let first=s.positions.at_or(0,0f64);
    let last=s.positions.at_or(n-1,1f64);
    let repeat=s.repeat && (x<first || x>=last);
    let v=if repeat {math.cycle(x,first,last,last-first)} else {x};
    let hi=math.segment(s.positions,v,n);
    let b=s.stops.at_or(hi,empty());
    if hi==0 || v>=b.at {return Interval{a:b,b:b,segment:linear(),t:0f64};}
    let a=s.stops.at_or(hi-1,empty());
    return Interval{a:a,b:b,segment:s.segments.at_or(hi-1,linear()),t:(v-a.at)/(b.at-a.at)};
}
fn interpolate(q:Interval,lo:f64,hi:f64)->f64 {
    let s=q.segment;
    if s.mode=="bezier" {return math.bezier(q.t,s.x1,s.x2,lo,s.y1,s.y2,hi);}
    return k.mix(lo,hi,math.weight(s.mode,q.t));
}
fn evaluate(s:Sampler,x:f64)->f64 {
    let q=interval(s,x);
    return interpolate(q,q.a.value,q.b.value);
}
fn mixPins(a:color.Pixel,b:color.Pixel,t:f64)->color.Pixel {
    let alpha=k.unit(k.mix(a.a,b.a,t));
    let rgb=r.point(math.rgba(a.rgb.x,b.rgb.x,t,alpha),math.rgba(a.rgb.y,b.rgb.y,t,alpha),math.rgba(a.rgb.z,b.rgb.z,t,alpha));
    return color.pixel(rgb,alpha);
}
pub fn sample(s:Sampler,x:f64)->Result<color.Pixel,String> {
    if !is_finite(x) {return Err("Curve input must be finite");}
    let q=interval(s,x);
    let pin=mixPins(q.a.pin,q.b.pin,interpolate(q,0f64,1f64));
    let rgb=color.apply(s.leave,pin.rgb);
    if !color.finite(rgb) {return Err("Color conversion needs finite RGB components");}
    let value=if g.linear(s.colorSpace) {rgb} else {color.bounded(rgb,1f64,"clamp")};
    return Ok(color.pixel(value,pin.a));
}
fn change(pixel:color.Pixel,s:Sampler,key:String)->k.Correction {
    if pixel.a==0f64 {return adjust.unchanged();}
    let rgb=pixel.rgb;
    let x=if key=="all" || key=="r" || key=="value" {evaluate(s,rgb.x)} else {rgb.x};
    let y=if key=="all" || key=="g" {evaluate(s,rgb.y)} else {rgb.y};
    let z=if key=="all" || key=="b" {evaluate(s,rgb.z)} else {rgb.z};
    return k.Correction{value:r.point(x,y,z),changed:true};
}
pub fn curve(source:g.Image,d:Definition,channel:String,o:adjust.Output)->Result<g.Image,String> {
    let image=adjust.frame(source,false)?;
    let rgb=image.descriptor.intent=="color";
    let component=channel=="r" || channel=="g" || channel=="b";
    if channel!="all" && ((rgb && !component) || (!rgb && channel!="value")) {
        return Err("Curve channel does not match the typed image");
    }
    let s=sampler(d,"none","none")?;
    let key=if rgb {channel} else {"value"};
    let edits=adjust.native(image).map(fn(p)=>change(p,s,key));
    return adjust.prepared(image,o,edits);
}
pub fn runCurve(source:g.Image,d:Definition,channel:String,o:adjust.Output)->Result<g.Value,String> {
    return ports.value(curve(source,d,channel,o));
}
