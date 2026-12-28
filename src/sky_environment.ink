module Studio.SkyEnvironment;
import "portsky_core.ink" as k;
import "portcolor_core.ink" as color;
import "rig.ink" as r;

// Frames consume resolved sRGB channels. Profile crossfades take place
// before overcast, in linear light, including interrupted transitions.
record Profile {
    zenith:r.Point,horizon:r.Point,ground:r.Point,sunColor:r.Point,overcastColor:r.Point,
    sunAzimuth:f64,sunAltitude:f64,sunSize:f64,sunStrength:f64,overcast:f64,
}
pub fn rgb(hex:u32)->r.Point {
    return r.point(k.channel(f64_from_u32(wrapping_shr(hex,16)&255)),
        k.channel(f64_from_u32(wrapping_shr(hex,8)&255)),k.channel(f64_from_u32(hex&255)));
}
pub fn defaults()->Profile {
    return Profile{zenith:rgb(0x234a80),horizon:rgb(0xaec5cc),ground:rgb(0x263442),
        sunColor:rgb(0xffe7be),overcastColor:rgb(0x788897),sunAzimuth:2.8f64,sunAltitude:0.36f64,
        sunSize:0.022f64,sunStrength:0.6f64,overcast:0f64};
}
fn channel(a:f64,b:f64,w:f64)->f64 {
    return color.encoded(k.mix(color.linear(a),color.linear(b),w));
}
fn blend(a:r.Point,b:r.Point,w:f64)->r.Point {
    return r.point(channel(a.x,b.x,w),channel(a.y,b.y,w),channel(a.z,b.z,w));
}
pub fn transition(a:Profile,b:Profile,weight:f64)->Profile {
    if weight<=0f64 {return a;}
    if weight>=1f64 {return b;}
    return Profile{zenith:blend(a.zenith,b.zenith,weight),horizon:blend(a.horizon,b.horizon,weight),
        ground:blend(a.ground,b.ground,weight),sunColor:blend(a.sunColor,b.sunColor,weight),
        overcastColor:blend(a.overcastColor,b.overcastColor,weight),
        sunAzimuth:k.skyAngle(a.sunAzimuth,b.sunAzimuth,weight),sunAltitude:k.mix(a.sunAltitude,b.sunAltitude,weight),
        sunSize:k.mix(a.sunSize,b.sunSize,weight),sunStrength:k.mix(a.sunStrength,b.sunStrength,weight),
        overcast:k.mix(a.overcast,b.overcast,weight)};
}

record Splat {axis:r.Point,right:r.Point,up:r.Point,width:f64,height:f64,opacity:f64,tint:r.Point,}
fn xyz(v:List<f64>)->r.Point {return r.point(v.at_or(0,0f64),v.at_or(1,0f64),v.at_or(2,0f64));}
pub fn splat(az:f64,el:f64,width:f64,height:f64,paint:r.Point,opacity:f64,gain:f64,tint:r.Point)->Splat {
    return Splat{axis:xyz(k.direction(az,el)),right:k.right(az),up:xyz(k.up(az,el)),
        width:width,height:height,opacity:k.layerGain(opacity,gain,0f64),
        tint:r.point(paint.x*tint.x,paint.y*tint.y,paint.z*tint.z)};
}
// A palette sampler is supplied at evaluation time so animated programs
// can share one frame. The built-in sampler is the full spectrum ramp.
record Palette {source:String,low:f64,span:f64,strength:f64,gain:f64,reflections:Bool,}
pub fn palette(source:String,strength:f64)->Palette {
    let span=choose(source=="elevation",1.5707963267948966f64,choose(source=="azimuth",6.283185307179586f64,1f64));
    return Palette{source:source,low:0f64,span:span,strength:strength,gain:1f64,reflections:true};
}
record Backdrop {orthoFov:f64,splats:List<Splat>,ramp:Palette,field:Palette,}
pub fn backdrop()->Backdrop {
    return Backdrop{orthoFov:38f64,splats:[],ramp:palette("elevation",0f64),field:palette("elevation",0f64)};
}
record Sky {
    orthoFov:f64,zenith:r.Point,horizon:r.Point,ground:r.Point,sunColor:r.Point,
    sun:r.Point,sunStrength:f64,sunEdge:f64,sunCore:f64,replacesSun:Bool,layers:List<Layer>,
    splats:List<Splat>,ramp:Palette,field:Palette,
}
pub fn frame(p:Profile,b:Backdrop)->Sky {
    let cloud=p.overcast;
    let veil=p.overcastColor;
    return Sky{orthoFov:k.radians(b.orthoFov),sun:xyz(k.sunDirection(p.sunAzimuth,p.sunAltitude)),
        zenith:k.vectorMix(p.zenith,veil,cloud*0.82f64),horizon:k.vectorMix(p.horizon,veil,cloud*0.68f64),
        ground:k.vectorMix(p.ground,veil,cloud*0.35f64),sunColor:p.sunColor,
        sunStrength:k.solarGain(p.sunStrength,cloud),sunEdge:k.sunEdge(p.sunSize,1f64),
        sunCore:k.sunEdge(p.sunSize,0.86f64),replacesSun:false,layers:[],splats:b.splats.filter(fn(a)=>a.opacity>0f64),
        ramp:Palette{..b.ramp,strength:k.layerGain(b.ramp.strength,b.ramp.gain,cloud)},
        field:Palette{..b.field,strength:k.layerGain(b.field.strength,b.field.gain,0f64)}};
}
pub fn forReflection(s:Sky)->Sky {
    if !s.field.reflections {return Sky{..s,field:palette("elevation",0f64)};}
    return s;
}
fn atmosphere(s:Sky,ray:r.Point,disk:Bool,bands:fn(f64)->f64,ramp:fn(f64)->r.Point,field:fn(f64)->Option<r.Point>)->r.Point {
    let endColor=if ray.y>0f64 {s.zenith} else {s.ground};
    let light=k.sunlight(ray.y,r.dot(ray,s.sun),disk&&!s.replacesSun,s.sunEdge,s.sunCore,s.sunStrength);
    var paint:r.Point=k.vectorMix(s.horizon,endColor,bands(k.gradient(ray.y)));
    if ray.y>=0f64 && s.ramp.strength>0f64 {
        let t=k.ramp(ray,s.ramp.source=="elevation",s.ramp.low,s.ramp.span);
        paint=k.vectorMix(paint,ramp(k.unitColor(t)),s.ramp.strength);
    }
    let f=s.field;
    if f.strength>0f64 {
        let value=if f.source=="sunlight" {light} else {k.field(ray,f.source=="elevation",f.low)};
        // Bands can start above zero. Preserve the base below the first stop.
        let base=paint;
        let tint=field(k.normalized(value,f.low,f.span));
        paint=tint.fold(fn(c)=>k.vectorMix(base,c,f.strength),fn(unit)=>base);
    }
    return k.vectorMix(paint,s.sunColor,light);
}
pub fn scatteringWith(s:Sky,ray:r.Point,bands:fn(f64)->f64,ramp:fn(f64)->r.Point,field:fn(f64)->Option<r.Point>)->r.Point {
    let d=if ray.y<0f64 {k.horizon(ray.x,ray.z)} else {ray};
    return atmosphere(s,d,false,bands,ramp,field);
}
pub fn shadeWith(s:Sky,ray:r.Point,bands:fn(f64)->f64,ramp:fn(f64)->r.Point,field:fn(f64)->Option<r.Point>)->r.Point {
    var paint:r.Point=atmosphere(s,ray,true,bands,ramp,field);
    for a in s.splats {
        let alpha=k.splat(ray,a.axis,a.right,a.up,a.width,a.height,a.opacity);
        if alpha>0f64 {paint=k.vectorMix(paint,a.tint,alpha);}
    }
    return paintLayers(s.layers,ray,paint);
}
fn spectrum(t:f64)->r.Point {return xyz(color.hsv(t,1f64,1f64));}
pub fn shade(s:Sky,ray:r.Point)->r.Point {
    return shadeWith(s,ray,fn(t)=>t,fn(t)=>spectrum(t),fn(t)=>Some(spectrum(t)));
}
pub fn scattering(s:Sky,ray:r.Point)->r.Point {
    return scatteringWith(s,ray,fn(t)=>t,fn(t)=>spectrum(t),fn(t)=>Some(spectrum(t)));
}

record Air {start:f64,density:f64,contrast:f64,}
record Settings {enabled:Bool,start:Option<f64>,density:Option<f64>,contrast:Option<f64>,}
pub fn settings(enabled:Bool)->Settings {return Settings{enabled:enabled,start:None,density:None,contrast:None};}
fn overlay(a:Air,s:Settings)->Air {
    if !s.enabled {return a;}
    return Air{start:s.start.fold(fn(x)=>x,fn(unit)=>a.start),density:s.density.fold(fn(x)=>x,fn(unit)=>a.density),
        contrast:s.contrast.fold(fn(x)=>x,fn(unit)=>a.contrast)};
}
pub fn aerial(authored:Settings,override:Option<Settings>,profile:Settings)->Result<Option<Air>,String> {
    let last=override.fold(fn(a)=>a,fn(unit)=>authored);
    if !last.enabled {return Ok(None);}
    let base=overlay(Air{start:8f64,density:0.065f64,contrast:0.15f64},profile);
    let a=overlay(overlay(base,authored),last);
    if !k.bounded(a.start,0f64,1000000f64)||!k.bounded(a.density,0f64,64f64)||!k.bounded(a.contrast,0f64,1f64) {
        return Err("Aerial perspective settings out of range");
    }
    if !k.aerialActive(a.density,a.contrast) {return Ok(None);}
    return Ok(Some(a));
}

// Seekable full-profile weather transitions. Capture the colour and sun
// heading at interruption, including the authored order of equal times.
record Event {at:f64,duration:f64,smooth:Bool,target:Profile,}
record Segment {event:Event,from:Profile,}
record Timeline {initial:Profile,segments:List<Segment>,}
fn atSegment(q:Segment,t:f64)->Profile {
    if t>=q.event.at+q.event.duration {return q.event.target;}
    let u=k.unitColor((t-q.event.at)/q.event.duration);
    return transition(q.from,q.event.target,choose(q.event.smooth,k.ease(u),u));
}
pub fn compile(initial:Profile,events:List<Event>)->Result<Timeline,String> {
    if length(events)>2048 {return Err("Too many sky transitions");}
    let order=k.hitOrder(events.map(fn(e)=>e.at));
    let fallback=Event{at:0f64,duration:1f64,smooth:false,target:initial};
    var last:Segment=Segment{from:initial,event:fallback};
    var segments:Buffer<Segment>=Buffer.empty();
    var valid:Bool=true;
    for i in order {
        let e=events.at_or(i,fallback);
        if !k.bounded(e.at,-1e9f64,1e9f64)||!k.bounded(e.duration,0f64,1e9f64)||e.at+e.duration<=e.at {
            valid=false;
        } else {
            let captured=atSegment(last,e.at);
            last=Segment{event:e,from:captured};
            segments=segments.push(last);
        }
    }
    if !valid {return Err("Invalid sky transition time or duration");}
    return Ok(Timeline{initial:initial,segments:segments.freeze()});
}
pub fn sample(timeline:Timeline,seconds:f64)->Profile {
    var previous:Option<Segment>=None;
    for q in timeline.segments {if seconds>=q.event.at {previous=Some(q);}}
    return previous.fold(fn(q)=>atSegment(q,seconds),fn(unit)=>timeline.initial);
}

// Resolved poses from celestial-tracks.js. Directional light uses disk
// coverage, while the painted sky uses the mask area at each ray.
record Body {
    id:String,kind:String,target:String,azimuth:f64,elevation:f64,radius:f64,distance:f64,
    opacity:f64,phase:f64,softness:f64,roll:f64,darkOpacity:f64,glow:f64,glowRadius:f64,
    tint:r.Point,dark:r.Point,
}
pub fn body(id:String,kind:String,az:f64,el:f64)->Body {
    let star=kind=="star";
    let moon=kind=="moon";
    return Body{id:id,kind:kind,target:"",azimuth:az,elevation:el,
        radius:choose(star,0.003f64,choose(moon,0.039f64,0.026f64)),
        distance:choose(star,1000f64,choose(moon,10f64,100f64)),opacity:1f64,phase:1f64,
        softness:0.06f64,roll:0f64,darkOpacity:0.92f64,glow:0f64,glowRadius:0f64,
        tint:rgb(choose(star,0xfff4e5,choose(moon,0xe4edff,0xffe5bd))),dark:rgb(0x141b31)};
}
record Pose {source:Body,axis:r.Point,disk:k.Disk,}
record Layer {pose:Pose,masks:List<Pose>,}
record Sun {axis:r.Point,tint:r.Point,gain:f64,}
record Celestial {replacesSun:Bool,sun:Option<Sun>,layers:List<Layer>,}
fn pose(a:Body)->Pose {
    return Pose{source:a,axis:xyz(k.direction(a.azimuth,a.elevation)),
        disk:k.disk(a.azimuth,a.elevation,a.radius,a.phase,a.softness,a.glowRadius,a.roll)};
}
fn primary(layer:Layer)->Sun {
    let a=layer.pose;
    var gain:f64=a.source.opacity*k.above(a.axis.y,a.source.radius);
    for mask in layer.masks {
        let area=k.coverage(a.source.radius,mask.source.radius,r.dot(a.axis,mask.axis));
        gain=k.eclipse(gain,mask.source.opacity,area);
    }
    return Sun{axis:a.axis,tint:a.source.tint,gain:gain};
}
pub fn celestials(bodies:List<Body>,primarySun:String)->Celestial {
    let masks=bodies.filter(fn(a)=>a.kind=="eclipse"&&a.opacity>0f64).map(fn(a)=>pose(a));
    let visible=bodies.filter(fn(a)=>a.kind!="eclipse");
    let order=k.hitOrder(visible.map(fn(a)=> -a.distance));
    var layers:Buffer<Layer>=Buffer.empty();
    var sun:Option<Sun>=None;
    var replace:Bool=false;
    for i in order {
        let a=visible.at_or(i,body("","star",0f64,0f64));
        let layer=Layer{pose:pose(a),masks:masks.filter(fn(v)=>v.source.target==a.id)};
        if a.kind=="sun" {
            replace=true;
            if a.id==primarySun {sun=Some(primary(layer));}
        }
        if a.opacity>0f64 {layers=layers.push(layer);}
    }
    return Celestial{replacesSun:replace,sun:sun,layers:layers.freeze()};
}
fn attach(s:Sky,c:Celestial)->Sky {
    let base=Sky{..s,layers:c.layers,replacesSun:c.replacesSun};
    if !c.replacesSun {return base;}
    return match c.sun {
        None=>Sky{..base,sunStrength:0f64},
        Some(a)=>Sky{..base,sun:a.axis,sunColor:a.tint,sunStrength:s.sunStrength*a.gain},
    };
}
pub fn withCelestials(s:Option<Sky>,c:Celestial,background:r.Point)->Option<Sky> {
    if length(c.layers)==0 && (!c.replacesSun||s==None) {return s;}
    let base=s.fold(fn(a)=>a,fn(unit)=>Sky{..frame(defaults(),backdrop()),orthoFov:k.radians(60f64),
        sun:r.point(0f64,1f64,0f64),sunStrength:0f64,sunColor:background,sunEdge:0f64,sunCore:1f64,
        horizon:background,zenith:background,ground:background});
    return Some(attach(base,c));
}
fn paintBody(p:Pose,ray:r.Point,alpha:f64,paint:r.Point)->r.Point {
    let a=p.source;
    if a.kind!="moon" {return k.vectorMix(paint,a.tint,alpha);}
    let d=p.disk;
    let lit=k.moon(ray,d.right,xyz(d.up),d.sinRadius,d.light,a.phase);
    return k.vectorMix(paint,k.vectorMix(a.dark,a.tint,lit),alpha*k.mix(a.darkOpacity,1f64,lit));
}
fn paintLayers(layers:List<Layer>,ray:r.Point,source:r.Point)->r.Point {
    if ray.y<0f64 {return source;}
    var paint:r.Point=source;
    for layer in layers {
        let p=layer.pose;
        let angle=r.dot(ray,p.axis);
        let halo=k.glow(angle,p.disk.haloEdge,p.source.opacity,p.source.glow);
        if halo>0f64 {paint=k.vectorMix(paint,p.source.tint,halo);}
        var alpha:f64=p.source.opacity*k.area(angle,p.disk.edge,p.disk.core);
        if alpha>0f64 {
            for mask in layer.masks {
                let cover=k.area(r.dot(ray,mask.axis),mask.disk.edge,mask.disk.core);
                alpha=k.eclipse(alpha,mask.source.opacity,cover);
            }
            if alpha>0f64 {paint=paintBody(p,ray,alpha,paint);}
        }
    }
    return paint;
}
