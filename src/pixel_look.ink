module Studio.PixelLook;
import "render_color_stages.ink" as c;
import "render_stage_curves.ink" as authored;
import "render_stage_space.ink" as space;
import "portcolor_noise.ink" as noise;
import "portpixel_look.ink" as pixel;
import "portpixel_grade.ink" as quant;
import "portcolor_core.ink" as core;
import "js_math.ink" as m;
import "js_number.ink" as n;

record Stop {at:f64,color:u32,}
record Settings {cutoff:f64,stops:List<Stop>,pattern:String,amount:f64,seed:f64,preserveDots:Bool,}
record Tone {settings:Settings,width:u32,height:u32,thresholds:List<f32>,palette:List<u32>,}
fn stipple()->Settings {
    return Settings{cutoff:0.19f64,pattern:"bayer",amount:1f64,seed:0f64,preserveDots:true,
        stops:[Stop{at:0f64,color:0},Stop{at:0.14f64,color:0x176bfa},Stop{at:0.37f64,color:0x44c73d},
        Stop{at:0.57f64,color:0xe85dc9},Stop{at:0.77f64,color:0xff8d27},Stop{at:1f64,color:0xfff1cd}]};
}
fn valid(s:Settings)->Bool {
    if !(s.cutoff>=0f64 && s.cutoff<1f64 && s.amount>=0f64 && s.amount<=1f64 &&
        m.abs(s.seed)<=9007199254740991f64 && floor(s.seed)==s.seed) {return false;}
    if s.pattern!="bayer" && s.pattern!="blue-noise" {return false;}
    let first=s.stops.at_or(0,Stop{at:-1f64,color:0});
    if length(s.stops)<2 || length(s.stops)>48 || first.at!=0f64 || first.color!=0 {return false;}
    var prev:f64=-1f64;
    var ok:Bool=true;
    for stop in s.stops {
        ok=ok && stop.at>prev && stop.color<=16777215;
        prev=stop.at;
    }
    return ok && prev==1f64;
}
// PixelLook.prepareTone. The precomputed rank path lets multiple looks
// share one void-and-cluster tile without rerunning the seed.
fn withRanks(s:Settings,w:u32,h:u32,ranks:List<u32>)->Result<Tone,String> {
    let count=length(ranks);
    if !valid(s) || w==0 || h==0 || quot_or(count,w,0)!=h || rem_or(count,w,0)!=0 {return Err("Invalid tone or tile");}
    let values=ranks.map(fn(i)=>f32_from_f64(noise.threshold(f64_from_u32(i),f64_from_u32(w),f64_from_u32(h))));
    return Ok(Tone{settings:s,width:w,height:h,thresholds:values,palette:s.stops.map(fn(stop)=>stop.color)});
}
fn prepareTone(s:Settings)->Result<Tone,String> {
    if !valid(s) {return Err("Invalid tone settings");}
    if s.pattern=="blue-noise" {return withRanks(s,32,32,noise.ranks(n.uint32(s.seed)));}
    var ranks:Buffer<f32>=Buffer.empty();
    for i in 0..16 {
        ranks=ranks.push(f32_from_f64(pixel.bayer(f64_from_u32(i),floor(f64_from_u32(i)/4f64))));
    }
    let thresholds=ranks.freeze();
    return Ok(Tone{settings:s,width:4,height:4,thresholds:thresholds,palette:s.stops.map(fn(stop)=>stop.color)});
}
fn toneIndex(t:Tone,rgb:c.RGB,x:f64,y:f64)->u32 {
    let light=c.luma(rgb);
    if light<=t.settings.cutoff {return 0;}
    let value=pixel.normalized(light,t.settings.cutoff);
    var low:u32=0;
    for stop in t.settings.stops {
        if value>stop.at && stop.at>0f64 && stop.at<1f64 {low=low+1;}
    }
    let at=n.uint32(pixel.tile(x,y,f64_from_u32(t.width),f64_from_u32(t.height)));
    let rank=f64_from_f32(t.thresholds.at_or(at,0.5));
    let a=t.settings.stops.at_or(low,Stop{at:0f64,color:0});
    let b=t.settings.stops.at_or(low+1,Stop{at:1f64,color:0});
    return n.uint32(pixel.tone(value,a.at,b.at,rank,t.settings.amount,f64_from_u32(low)).z);
}
fn swatch(word:u32)->c.RGB {
    return c.rgb(c.channel(wrapping_shr(word,16)),c.channel(wrapping_shr(word,8)),c.channel(word));
}
fn gradePalette(colors:List<c.RGB>)->List<u32> {return colors.map(fn(v)=>quant.pack(v.r,v.g,v.b));}

// Prepared display-space transfers. Cube storage follows .cube red-fastest
// order, distinct from the renderer's tiled lit lookup.
record Cube {size:u32,lo:c.RGB,hi:c.RGB,data:List<c.RGB>,trilinear:Bool,policy:String,}
fn noCube()->Cube {
    return Cube{size:0,lo:swatch(0),hi:swatch(16777215),data:[],trilinear:false,policy:"clamp"};
}
fn triple(v:List<f64>)->c.RGB {return c.rgb(v.at_or(0,0f64),v.at_or(1,0f64),v.at_or(2,0f64));}
fn cubeCoord(v:f64,lo:f64,hi:f64,l:Cube)->f64 {
    let extent=f64_from_u32(l.size-1);
    if l.policy!="extrapolate" {
        if v<=lo {return 0f64;}
        if v>=hi {return extent;}
    }
    return core.axis(v,lo,hi-lo,extent);
}
fn offset(cell:List<f64>,i:u32)->u32 {return n.uint32(cell.at_or(i,0f64)/3f64);}
fn lookup(l:Cube,v:c.RGB)->c.RGB {
    if l.size<2 {return v;}
    if !space.finite(v) || (l.policy=="error" && space.outside(v,l.lo,l.hi)) {return space.invalid();}
    let q=c.rgb(cubeCoord(v.r,l.lo.r,l.hi.r,l),cubeCoord(v.g,l.lo.g,l.hi.g,l),cubeCoord(v.b,l.lo.b,l.hi.b,l));
    if !space.finite(q) {return space.invalid();}
    return interpolate(l,q);
}
fn interpolate(l:Cube,q:c.RGB)->c.RGB {
    let cell=core.lattice(q.r,q.g,q.b,f64_from_u32(l.size),l.trilinear);
    let x=cell.at_or(1,0f64);
    let y=cell.at_or(2,0f64);
    let z=cell.at_or(3,0f64);
    let k=offset(cell,0);
    let u=offset(cell,4);
    let w=offset(cell,5);
    let h=offset(cell,6);
    let zero=swatch(0);
    let a=l.data.at_or(k,zero);
    let b=l.data.at_or(k+u,zero);
    let d=l.data.at_or(k+u+w,zero);
    let e=l.data.at_or(k+offset(cell,7),zero);
    if l.trilinear {
        let lo=c.blend(c.blend(a,b,x),c.blend(l.data.at_or(k+w,zero),d,x),y);
        let hi=c.blend(c.blend(l.data.at_or(k+h,zero),l.data.at_or(k+h+u,zero),x),
            c.blend(l.data.at_or(k+h+w,zero),e,x),y);
        return c.blend(lo,hi,z);
    }
    return c.rgb(core.tetra(x,y,z,a.r,b.r,d.r,e.r),core.tetra(x,y,z,a.g,b.g,d.g,e.g),core.tetra(x,y,z,a.b,b.b,d.b,e.b));
}

// Remap selectors have been expanded to palette indices. The last matching
// rule wins. Locks from any active indexed step override the final remap.
record Rule {slot:u32,target:c.RGB,}
record Remap {rules:List<Rule>,protect:List<u32>,}
record Curves {ramp:List<c.Stop>,channels:List<c.Stop>,}
// factor holds saturation, contrast, exposure stops, hue degrees, or
// the chroma limit. Channel mixers and chroma corrections use matrix rows.
record Replacement {from:u32,to:u32,}
// For a baked stack only the leading lookup steps carry a fallback.
// The next plan starts at the immediately following step. If preparing
// that plan failed, only an out-of-domain sample needs the error.
record Fallback {strength:f64,error:String,}
record Step {matrix:List<c.RGB>,offset:c.RGB,replacements:List<Replacement>,kind:String,amount:f64,factor:f64,pivot:f64,curves:Curves,paths:List<authored.Path>,lut:Cube,remap:Remap,color:Option<space.Contract>,fallback:Option<Fallback>,}
record Plan {transfer:Curves,lut:Cube,steps:List<Step>,strength:f64,remap:Remap,}
fn empty()->Plan {
    return Plan{transfer:Curves{ramp:[],channels:[]},lut:noCube(),steps:[],strength:1f64,remap:Remap{rules:[],protect:[]}};
}
fn step(kind:String,factor:f64)->Step {
    let p=empty();
    return Step{matrix:[],offset:swatch(0),replacements:[],kind:kind,factor:factor,pivot:0.5f64,amount:1f64,curves:p.transfer,paths:[],lut:p.lut,remap:p.remap,color:None,fallback:None};
}
fn clamp(v:c.RGB)->c.RGB {return c.rgb(c.clip(v.r),c.clip(v.g),c.clip(v.b));}
fn rounded(v:c.RGB)->c.RGB {return c.rgb(m.fround(v.r),m.fround(v.g),m.fround(v.b));}
fn transfer(t:Curves,v:c.RGB)->c.RGB {
    let base=if length(t.ramp)>0 {c.ramp(t.ramp,c.luma(v))} else {clamp(v)};
    if length(t.channels)>0 {return c.channels(t.channels,base);}
    return if length(t.ramp)>0 {base} else {v};
}
fn locked(p:Remap,i:u32)->Bool {
    var yes:Bool=false;
    for slot in p.protect {yes=yes || slot==i;}
    return yes;
}
fn remapped(p:Remap,v:c.RGB,i:u32)->c.RGB {
    var rgb:c.RGB=v;
    for rule in p.rules {if rule.slot==i {rgb=rule.target;}}
    return rgb;
}
fn channel(v:c.RGB,row:c.RGB,bias:f64)->f64 {
    return core.channel(v.r,v.g,v.b,row.r,row.g,row.b,bias);
}
fn matrixStep(s:Step,v:c.RGB)->c.RGB {
    let a=s.matrix.at_or(0,swatch(0));
    let b=s.matrix.at_or(1,swatch(0));
    if s.kind=="channelMix" {
        return c.rgb(channel(v,a,s.offset.r),channel(v,b,s.offset.g),channel(v,s.matrix.at_or(2,swatch(0)),s.offset.b));
    }
    if a==swatch(0) && b==swatch(0) {return v;}
    let lab=triple(core.lab(core.linear(v.r),core.linear(v.g),core.linear(v.b)));
    if lab.r<=0f64 || lab.r>=1f64 {return v;}
    return triple(core.correct(lab.r,lab.g,lab.b,a.r,a.g,a.b,b.r,b.g,b.b,s.factor));
}
fn replace(v:c.RGB,pairs:List<Replacement>)->c.RGB {
    if !(core.exact(v.r) && core.exact(v.g) && core.exact(v.b)) {return v;}
    let word=quant.pack(v.r,v.g,v.b);
    var result:c.RGB=v;
    for pair in pairs {if pair.from==word {result=swatch(pair.to);}}
    return result;
}
fn rawStep(s:Step,v:c.RGB,i:u32)->c.RGB {
    if s.kind=="exposure" {return c.stretch(v,0f64,core.exposure(s.factor));}
    if s.kind=="hue" {
        let shift=core.shift(s.factor);
        return if shift==0f64 {v} else {triple(core.rotate(v.r,v.g,v.b,shift))};
    }
    if s.kind=="swatchReplace" {return replace(v,s.replacements);}
    if s.kind=="channelMix" || s.kind=="oklabChroma" {return matrixStep(s,v);}
    if s.kind=="saturation" {return c.saturate(v,s.factor);}
    if s.kind=="contrast" {return c.stretch(v,s.pivot,s.factor);}
    if s.kind=="curves" {
        if length(s.paths)>0 {return authored.transfer(s.paths,v);}
        return transfer(s.curves,v);
    }
    if s.kind=="lut" {return lookup(s.lut,v);}
    return remapped(s.remap,v,i);
}
fn contractStep(s:Step,v:c.RGB,i:u32,profile:space.Contract)->c.RGB {
    let unit=s.kind!="lut" && s.kind!="curves";
    let input=space.enter(profile.input,v,unit);
    if !space.finite(input) {return space.invalid();}
    let value=if s.kind=="curves" {authored.declared(s.paths,input,profile)} else {rawStep(s,input,i)};
    return space.leave(profile.output,value,unit);
}
fn operation(s:Step,v:c.RGB,i:u32)->c.RGB {
    return match s.color {
        Some(profile)=>contractStep(s,v,i,profile),
        None=>rawStep(s,v,i),
    };
}
// ColorStack.sample works in binary64. Only palette output passes through
// Float32 before clipping. A frame LUT goes directly to the RGBA8 quantizer.
fn includes(l:Cube,v:c.RGB)->Bool {
    return v.r>=l.lo.r && v.r<=l.hi.r && v.g>=l.lo.g && v.g<=l.hi.g && v.b>=l.lo.b && v.b<=l.hi.b;
}
fn stackSample(steps:List<Step>,start:c.RGB,i:u32,strength:f64)->c.RGB {
    if strength==0f64 {return start;}
    var out:c.RGB=start;
    var gain:f64=strength;
    var active:Bool=true;
    for s in steps {
        if active && s.amount!=0f64 {
            if s.fallback!=None && !includes(s.lut,start) {
                let next=s.fallback.fold(fn(a)=>a,fn(unit)=>Fallback{strength:1f64,error:""});
                gain=gain*next.strength;
                active=next.error=="" && gain!=0f64;
                if next.error!="" {out=space.invalid();}
            } else {
                let changed=operation(s,out,i);
                out=if s.amount==1f64 {changed} else {c.blend(out,changed,s.amount)};
                active=s.fallback==None && space.finite(out);
            }
        }
    }
    return if gain==1f64 {out} else {c.blend(start,out,gain)};
}
pub fn checkedStack(steps:List<Step>,v:c.RGB,i:u32,strength:f64)->Result<c.RGB,String> {
    if !core.unit(strength) || !space.finite(v) {return Err("Invalid stack amount or input color");}
    let value=stackSample(steps,v,i,strength);
    if !space.finite(value) {return Err("Color stack failed during transfer or source lookup");}
    return Ok(value);
}
// Unmasked, non-indexed display stack. Every run of 25 samples spans
// red at a single green/blue position in the packed stage lookup.
fn frameBand(data:Buffer<u32>,steps:List<Step>,start:u32)->Buffer<u32> {
    var words:Buffer<u32>=data;
    for x in 0..25 {
        let color=stackSample(steps,c.lattice(start+x),0,1f64);
        words=words.push(c.litWord(color));
    }
    return words;
}
fn sample(p:Plan,base:c.RGB,v:c.RGB,i:u32,shaped:Bool)->c.RGB {
    var protect:Bool=locked(p.remap,i);
    for s in p.steps {
        protect=protect || (p.strength!=0f64 && s.amount!=0f64 && s.kind=="paletteRemap" && locked(s.remap,i));
    }
    if protect {return rounded(base);}
    let start=lookup(p.lut,transfer(p.transfer,v));
    let grade=rounded(stackSample(p.steps,start,i,p.strength));
    let resolved=remapped(p.remap,grade,i);
    return if shaped || resolved!=grade {rounded(clamp(resolved))} else {grade};
}
fn cubeValid(l:Cube)->Bool {
    return l.size==0 || (l.size>=2 && l.size<=256 && length(l.data)==l.size*l.size*l.size &&
        core.increasing(l.lo.r,l.hi.r) && core.increasing(l.lo.g,l.hi.g) && core.increasing(l.lo.b,l.hi.b) &&
        (l.policy=="clamp" || l.policy=="error" || l.policy=="extrapolate"));
}
fn validStep(s:Step)->Bool {
    if !core.unit(s.amount) || !is_finite(s.factor) {return false;}
    if !s.fallback.fold(fn(f)=>s.kind=="lut" && s.amount==1f64 && core.unit(f.strength),fn(unit)=>true) {return false;}
    if s.color!=None {
        if s.kind=="swatchReplace" || s.kind=="oklabChroma" || s.kind=="paletteRemap" {return false;}
        if !s.color.fold(fn(p)=>space.valid(p.input) && space.valid(p.output),fn(unit)=>true) {return false;}
    }
    if s.kind=="channelMix" {return length(s.matrix)==3;}
    if s.kind=="oklabChroma" {return length(s.matrix)==2 && s.factor>0f64 && s.factor<=0.5f64;}
    if s.kind=="exposure" {return is_finite(core.exposure(s.factor));}
    if s.kind=="swatchReplace" {return length(s.replacements)<=48;}
    if s.kind=="contrast" {return core.unit(s.pivot) && s.factor>=0f64;}
    if s.kind=="saturation" {return s.factor>=0f64;}
    if s.kind=="curves" {return length(s.curves.ramp)+length(s.curves.channels)+length(s.paths)>0;}
    if s.kind=="lut" {return s.lut.size>=2 && cubeValid(s.lut);}
    return s.kind=="paletteRemap" || s.kind=="hue";
}
// PixelLook.colorGrade for the normalized display-referred path. An empty
// output represents the absent grade. Prior entries are complete RGB triples.
fn colorGrade(palette:List<u32>,prior:List<c.RGB>,p:Plan)->Result<List<c.RGB>,String> {
    let shaped=length(p.transfer.ramp)+length(p.transfer.channels)+p.lut.size+length(p.steps)>0;
    if !shaped && length(p.remap.rules)+length(p.remap.protect)==0 {return Ok([]);}
    if length(p.steps)>64 || !cubeValid(p.lut) || !(p.strength>=0f64 && p.strength<=1f64) {return Err("Invalid grade");}
    var ok:Bool=true;
    for s in p.steps {ok=ok && validStep(s);}
    if !ok {return Err("Unsupported or invalid grade operation");}
    var output:Buffer<c.RGB>=Buffer.empty();
    var i:u32=0;
    for word in palette {
        let base=swatch(word);
        output=output.push(sample(p,base,prior.at_or(i,base),i,shaped));
        i=i+1;
    }
    return Ok(output.freeze());
}

// Uniform layout from the original frame pass: RGB and position per stop.
// The threshold texture stays separate so it can also serve a one-bit pass.
fn toneStops(t:Tone)->List<f32> {
    var data:Buffer<f32>=buffer_fill(192,0.0);
    var k:u32=0;
    for stop in t.settings.stops {
        let color=swatch(stop.color);
        data=data.set(k,f32_from_f64(color.r)).set(k+1,f32_from_f64(color.g));
        data=data.set(k+2,f32_from_f64(color.b)).set(k+3,f32_from_f64(stop.at));
        k=k+4;
    }
    return data.freeze();
}
graphics {
    // Frame stages read the resolved byte image. Preserve sub-byte values
    // for a disabled look, where there is no intermediate texture.
    fn frameLookup(rgb:Vec3<f32>,slot:f32)->Vec3<f32> {
        if slot<0.5 {return rgb;}
        let source=round(clamp(rgb,Vec3<f32>(0.0),Vec3<f32>(1.0))*255.0)/255.0;
        return c.renderStageLit(source,slot);
    }
    fn framePalette(rgb:Vec3<f32>,pixel:Vec2<i32>,height:i32,start:u32,count:u32,side:u32,strength:f32)->Vec3<f32> {
        let artPixel=Vec2<i32>(pixel.x,height-1-pixel.y);
        return c.renderStagePalette(rgb,artPixel,start,count,start+count,side,strength);
    }
    // Caller supplies the stops around toneValue, in ascending order,
    // and the rank at the art pixel. No fixed resource slots are reserved.
    fn toneValue(rgb:Vec3<f32>,cutoff:f32)->f32 {
        let light=dot(rgb,Vec3<f32>(0.30,0.55,0.15));
        return max(0.0,(light-cutoff)/(1.0-cutoff));
    }
    fn toneBand(value:f32,a:Vec4<f32>,b:Vec4<f32>,rank:f32,amount:f32)->Vec3<f32> {
        if value<=0.0 {return Vec3<f32>(0.0,0.0,0.0);}
        let share=(value-a.w)/(b.w-a.w);
        if share>=mix(0.5,rank,amount) {return b.xyz;}
        return a.xyz;
    }
}
