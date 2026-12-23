module StudioLensStages;
import "rig.ink" as r;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "portcolor_raised.ink" as transfer;
import "geometry_math.ink" as g;

pub fn post(name:String)->Bool {return name=="frame" || name=="palette";}
pub fn stage(name:String)->Bool {return name=="material" || name=="lit" || post(name);}
pub fn normalized(v:f64)->Bool {return v>=0f64 && v<=1f64;}
pub fn amount(weight:f64,strength:f64,mask:f64)->f64 {return weight*strength*mask;}
pub fn applyRule(weight:f64,palette:Bool)->Bool {return if palette {weight>=0.5f64} else {weight>0f64};}
pub fn interpolate(a:f64,b:f64,t:f64)->f64 {return a+(b-a)*t;}
pub fn clamp(v:f64)->f64 {return m.max(0f64,m.min(1f64,v));}
pub fn byte(v:f64)->f64 {return n.round(clamp(v)*255f64);}
pub fn pack(v:r.Point)->f64 {return byte(v.x)*65536f64+byte(v.y)*256f64+byte(v.z);}
pub fn unpack(v:f64)->r.Point {
    return g.divide(r.point(n.right(v,16f64),n.bit_and(n.right(v,8f64),255f64),n.bit_and(v,255f64)),255f64);
}
pub fn bytes(v:r.Point)->r.Point {return g.divide(v,255f64);}
pub fn packed(v:r.Point)->f64 {return v.x*65536f64+v.y*256f64+v.z;}
pub fn baked(v:f64)->r.Point {
    let color=n.round(v);
    return bytes(r.point(n.bit_and(color,255f64),n.bit_and(n.right(color,8f64),255f64),n.bit_and(n.right(color,16f64),255f64)));
}
pub fn changed(v:r.Point,initial:f64)->f64 {
    let color=byte(v.x)+256f64*byte(v.y)+65536f64*byte(v.z);
    return if color==n.round(initial) {-1f64} else {color};
}
fn linear(v:r.Point)->r.Point {return r.point(transfer.decode(v.x),transfer.decode(v.y),transfer.decode(v.z));}
fn luma(v:r.Point)->f64 {return 0.2126f64*v.x+0.7152f64*v.y+0.0722f64*v.z;}
fn gain(base:f64,lit:f64,fallback:f64)->f64 {
    return if base>0f64 {m.min(1f64,lit/base)} else {fallback};
}
fn repaintChannel(base:f64,lit:f64,paint:f64,fallback:f64)->f64 {
    return transfer.encode(paint*gain(base,lit,fallback)+m.max(0f64,lit-base));
}
pub fn repaint(shaded:r.Point,base:r.Point,painted:r.Point)->r.Point {
    let a=linear(base);
    let b=linear(shaded);
    let c=linear(painted);
    let k=gain(luma(a),luma(b),1f64);
    return r.point(repaintChannel(a.x,b.x,c.x,k),repaintChannel(a.y,b.y,c.y,k),repaintChannel(a.z,b.z,c.z,k));
}
record Flags {
    deep:Bool,shutter:Bool,motion:Bool,raw:Bool,palette:f64,paint:Bool,
}
record Finish {
    pix:Bool,fine:Bool,styles:Bool,atlases:Bool,sprites:Bool,decals:Bool,useDecals:Bool,
    meshes:Bool,useMeshes:Bool,relief:Bool,useRelief:Bool,previews:Bool,usePreviews:Bool,layers:Bool,
}
record Contribution {
    optical:Bool,water:Bool,useWater:Bool,corrections:Bool,useCorrections:Bool,coverage:Bool,constraints:Bool,optics:Bool,
}
record Lighting {
    relighting:Bool,sun:Bool,area:Bool,bounce:Bool,lamps:Bool,emission:Bool,live:Bool,
}
record Rule {name:String,mask:Bool,driver:Bool,}
fn needsFinish0(a:Finish)->Bool {return a.pix || a.fine || a.styles;}
fn needsFinish1(a:Finish)->Bool {return a.atlases || a.sprites || a.useDecals && a.decals || a.useMeshes && (a.meshes || a.useRelief && a.relief) || a.usePreviews && a.previews || a.layers;}
fn needsContribution0(b:Contribution)->Bool {return b.optical || b.useWater && b.water || b.useCorrections && b.corrections || b.coverage || b.constraints || b.optics;}
fn needsLighting0(c:Lighting)->Bool {return c.relighting || c.sun || c.area || c.bounce || c.lamps || c.emission;}
pub fn issues(f:Flags,a:Finish,b:Contribution,c:Lighting,rules:List<Rule>)->List<String> {
    var out:Buffer<String>=Buffer.empty();
    if f.deep {out=out.push("deep-compositing");}
    if f.shutter {out=out.push("programmable-exposure");}
    if f.motion {out=out.push("motional-coverage");}
    if !f.raw && f.palette>64f64 {out=out.push("palette-limit");}
    var active:Bool=f.paint;
    var after:Bool=false;
    var masked:Bool=false;
    for rule in rules {
        active=true;
        after=after || post(rule.name);
        masked=masked || rule.mask || rule.driver;
    }
    if active {
        if after {out=out.push("post-stage");}
        if masked {out=out.push("spatial-stage-mask");}
        if needsFinish0(a) {out=out.push("textured-splat-color");}
        if needsFinish1(a) {
            out=out.push("surface-finish");
        }
        if needsContribution0(b) {
            out=out.push("contribution-color");
        }
        if needsLighting0(c) {out=out.push("live-lighting");}
    }
    if c.live {out=out.push("live-pixel-boundaries");}
    return out.freeze();
}

pub fn enabled(raw:Bool,disabled:Bool)->Bool {return !raw && !disabled;}
pub fn hasPaint(names:List<String>)->Bool {
    var found:Bool=false;
    for name in names {found=found || name=="material";}
    return found;
}
pub fn hasRules(count:f64)->Bool {return count>0f64;}

record Rates {scene:f64,environment:f64,foliage:f64,cloth:f64,rain:f64,water:f64,emissive:f64,}
record Times {scene:f64,environment:f64,foliage:f64,cloth:f64,rain:f64,falling:f64,water:f64,emissive:f64,}
fn channel(t:f64,rate:f64,fallback:f64)->f64 {
    if rate<0f64 {return fallback;}
    return if rate==0f64 {t} else {floor(t*rate+0.00000001f64)/rate};
}
pub fn clocks(time:f64,sky:f64,step:Bool,pixel:Bool,explicit:Bool,rates:Rates)->Times {
    let scene=channel(time,if step && pixel && !explicit {10f64} else {rates.scene},time);
    let env=channel(sky,rates.environment,sky);
    return Times{scene:scene,environment:env,foliage:channel(time,rates.foliage,scene),
        cloth:channel(time,rates.cloth,scene),rain:channel(sky,rates.rain,env),
        falling:channel(sky,rates.rain,scene),water:channel(time,rates.water,scene),emissive:channel(time,rates.emissive,scene)};
}
pub fn clockSource(domains:Bool,take:Bool,bind:Bool,frame:Bool)->u32 {
    if !domains && !take {return 0;}
    if bind {return 1;}
    if frame {return 2;}
    return 3;
}
pub fn validTimes(values:List<f64>)->Bool {
    var valid:Bool=true;
    for v in values {valid=valid && is_finite(v);}
    return valid;
}
pub fn mode(raw:Bool,stages:Bool,tone:Bool)->String {
    if raw {return "raw";}
    if stages {return "stages";}
    if tone {return "tone";}
    return "palette";
}
pub fn rows(height:f64,px:f64)->f64 {return ceil(height/px);}
pub fn active(density:f64)->Bool {return density>0f64;}
pub fn analytic(name:String)->Bool {return name=="fog" || name=="box" || name=="sphere" || name=="shaft";}
pub fn overLimit(count:f64)->Bool {return count>16f64;}

record Operation {amount:f64,applied:Bool,palette:Bool,dither:Bool,interpolate:Bool,}
pub fn operation(weight:f64,strength:f64,mask:f64,palette:Bool,pixel:Bool,name:String)->Operation {
    let value=amount(weight,strength,mask);
    let active=applyRule(value,palette);
    return Operation{amount:value,applied:active,palette:active && palette,dither:pixel && post(name),
        interpolate:active && !palette && value!=1f64};
}
pub fn mix(input:List<f64>,target:List<f64>,weight:f64)->List<f64> {
    return target.map_indexed(fn(i)=>fn(value)=>interpolate(input.at_or(i,f64_from_bits(9221120237041090560)),value,weight));
}
pub fn materialSlot(i:f64,material:Bool,lit:Bool)->f64 {
    return if material || lit {i*16f64+7f64} else {-1f64};
}
pub fn reference(color:f64)->f64 {return color-1f64;}
