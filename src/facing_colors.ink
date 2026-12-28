module Studio.FacingColors;
import "rig.ink" as r;
import "geometry_math.ink" as geom;
import "splats_frames.ink" as splat;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "portpixel_look.ink" as pixels;

// RGB triples in this module use normalized display channels, in XYZ order.
fn rgb(word:u32)->r.Point {
    return r.point(f64_from_u32(wrapping_shr(word,16)&255)/255f64,
        f64_from_u32(wrapping_shr(word,8)&255)/255f64,f64_from_u32(word&255)/255f64);
}
record Role {name:String,slots:List<u32>,}
// Scene roles precede local aliases. The last valid binding wins.
fn roleColor(palette:List<u32>,roles:List<Role>,name:String,stop:String,index:f64)->Result<r.Point,String> {
    var slots:List<u32>=[];
    for role in roles {if role.name==name {slots=role.slots;}}
    let count=f64_from_u32(length(slots));
    let at=if stop=="" && index<0f64 && count==1f64 {0f64} else {pixels.stop(stop,count,index)};
    if !pixels.valid_index(at,count) {return Err("Missing or ambiguous role stop");}
    let word=palette.at_or(slots.at_or(n.uint32(at),length(palette)),16777216);
    if word>16777215 {return Err("Invalid palette slot");}
    return Ok(rgb(word));
}
record Band {maxAngle:f64,color:Option<r.Point>,steps:f64,}
record Stop {cosine:f64,color:Option<r.Point>,steps:f64,}
record Facing {shift:Bool,stops:List<Stop>,colors:List<r.Point>,}
record Direction {right:r.Point,front:r.Point,colors:List<Option<r.Point>>,width:f64,strength:f64,}
record Profile {facing:Facing,direction:Direction,}
fn none()->Profile {
    return Profile{facing:Facing{shift:false,stops:[],colors:[]},
        direction:Direction{right:r.zero(),front:r.zero(),colors:[],width:0f64,strength:0f64}};
}
fn unit(x:f64)->Bool {return x>=0f64 && x<=1f64;}
fn valid(p:r.Point)->Bool {return unit(p.x) && unit(p.y) && unit(p.z);}
fn norm(v:r.Point)->f64 {return m.hypot_all([v.x,v.y,v.z]);}
fn normalized(v:r.Point)->r.Point {
    let size=norm(v);
    return r.point(v.x/size,v.y/size,v.z/size);
}
// SurfaceLook.prepareFacing. None denotes a transparent replacement band.
// Supply an empty authored ramp to inherit the surface material ramp.
pub fn prepareFacing(shift:Bool,bands:List<Band>,ramp:List<r.Point>,inherited:List<r.Point>,validateOnly:Bool)->Result<Facing,String> {
    if length(bands)==0 || length(bands)>8 || (!shift && length(ramp)>0) {return Err("Invalid facing bands");}
    let colors:List<r.Point>=if !shift {[]} else {if length(ramp)==0 {inherited} else {ramp}};
    if length(colors)>64 || (shift && length(colors)==0 && !validateOnly) {return Err("Invalid facing ramp");}
    var ok:Bool=true;
    for color in colors {ok=ok && valid(color);}
    var prev:f64=-1f64;
    var stops:Buffer<Stop>=Buffer.empty();
    for band in bands {
        let a=band.maxAngle;
        ok=ok && a>=0f64 && a<=90f64 && a>prev;
        if shift {
            ok=ok && m.abs(band.steps)<64f64 && floor(band.steps)==band.steps && band.color==None;
        } else {
            ok=ok && band.steps==0f64 && band.color.fold(fn(v)=>valid(v),fn(e)=>true);
        }
        let cosine=if a==90f64 {0f64} else {m.fround(m.cos(a*r.pi()/180f64))};
        stops=stops.push(Stop{cosine:cosine,color:band.color,steps:band.steps});
        prev=a;
    }
    if !ok || prev!=90f64 {return Err("Invalid swatch, shift or angle sequence");}
    let list=stops.freeze();
    return Ok(Facing{shift:shift,stops:list,colors:colors});
}
// SurfaceLook.prepareDirection. Signed directionalColor views are ordered left, right, front, back.
record Layer {right:r.Point,front:r.Point,views:List<Option<r.Point>>,blendAngle:f64,strength:f64,}
fn layer(views:List<Option<r.Point>>)->Layer {
    return Layer{right:r.identity().x,front:r.identity().z,views:views,blendAngle:0f64,strength:1f64};
}
fn component(x:f64)->f64 {return m.max(0f64,m.min(1f64,x));}
fn displayColor(p:r.Point)->r.Point {return r.point(component(p.x),component(p.y),component(p.z));}
fn finite(p:r.Point)->Bool {return is_finite(p.x) && is_finite(p.y) && is_finite(p.z);}
pub fn prepareDirection(layers:List<Layer>)->Result<Direction,String> {
    if length(layers)==0 {return Ok(none().direction);}
    let s=layers.at_or(0,layer([]));
    if length(layers)!=1 || length(s.views)!=4 || !unit(s.strength) || !(s.blendAngle>=0f64 && s.blendAngle<=45f64) {
        return Err("Invalid signed directional layer");
    }
    if !(norm(s.right)>=1e-8f64 && norm(s.front)>=1e-8f64) {return Err("Zero directional axis");}
    let right=normalized(s.right);
    let authored=normalized(s.front);
    let alignment=r.dot(right,authored);
    if !(m.abs(alignment)<=0.99999f64) {return Err("Axes must be independent");}
    let front=normalized(r.sub(authored,r.scale(right,alignment)));
    var ok:Bool=true;
    var any:Bool=false;
    for v in s.views {
        ok=ok && v.fold(fn(x)=>finite(x),fn(e)=>true);
        any=any || v!=None;
    }
    if !ok {return Err("Invalid directional color");}
    if !any || s.strength==0f64 {return Ok(none().direction);}
    var colors:Buffer<Option<r.Point>>=Buffer.empty();
    for v in s.views {
        let color:Option<r.Point>=v.fold(fn(x)=>Some(displayColor(x)),fn(e)=>None);
        colors=colors.push(color);
    }
    let views=colors.freeze();
    return Ok(Direction{right:right,front:front,colors:views,width:s.blendAngle*r.pi()/180f64,strength:s.strength});
}
fn shifted(colors:List<r.Point>,base:r.Point,steps:f64)->r.Point {
    var nearest:f64=0f64;
    var error:f64=1e30f64;
    var i:f64=0f64;
    for color in colors {
        let d=r.sub(base,color);
        let score=r.dot(d,d);
        if score<error {nearest=i;error=score;}
        i=i+1f64;
    }
    return colors.at_or(n.uint32(m.max(0f64,m.min(i-1f64,nearest+steps))),base);
}
pub fn shade(f:Facing,base:r.Point,normal:r.Point,view:r.Point)->r.Point {
    return shadeInto(f,base,normal,view,base);
}
// An explicit output colour survives a transparent stop, zero shift
// or degenerate ray. The nearest swatch is still selected from base.
pub fn shadeInto(f:Facing,base:r.Point,normal:r.Point,view:r.Point,output:r.Point)->r.Point {
    let area=norm(normal)*norm(view);
    if !(area>=1e-8f64) {return output;}
    let cosine=m.abs(r.dot(normal,view)/area);
    var found:Bool=false;
    var out:r.Point=output;
    for band in f.stops {
        if !found && cosine>=band.cosine {
            found=true;
            out=if band.steps!=0f64 {shifted(f.colors,base,band.steps)} else {band.color.fold(fn(v)=>v,fn(e)=>output)};
        }
    }
    return out;
}
fn tint(a:r.Point,b:r.Point,t:f64)->r.Point {return r.add(a,r.scale(r.sub(b,a),t));}
pub fn shadeDirection(d:Direction,base:r.Point,view:r.Point)->r.Point {
    let x=r.dot(d.right,view);
    let z=r.dot(d.front,view);
    if m.hypot(x,z)<=1e-6f64*norm(view) {return base;}
    let side=d.colors.at_or(choose(x<0f64,0,1),None).fold(fn(v)=>v,fn(e)=>base);
    let end=d.colors.at_or(choose(z>=0f64,2,3),None).fold(fn(v)=>v,fn(e)=>base);
    let a=m.abs(x);
    let b=m.abs(z);
    let weight=if d.width>0f64 {r.smooth((m.atan2(b,a)-r.pi()/4f64+d.width)/(2f64*d.width))} else {choose(b>a,1f64,0f64)};
    return tint(base,tint(side,end,weight),d.strength);
}

// Zero means no profile. Internal slot numbers are one-based, so that
// rows + slot can be written directly into the signed texture tag.
fn width()->u32 {return 512;}
record Point {surface:u32,normal:r.Point,pixel:Bool,bone:u32,}
// Posed entries expose the original zero-based profile indices.
record Posed {index:u32,base:u32,slot:Option<u32>,}
record Binding {count:u32,rows:u32,height:u32,profiles:List<Profile>,posed:List<Posed>,data:List<f32>,}
record Definitions {slots:List<u32>,profiles:List<Profile>,}
fn definitions(surfaces:List<Profile>)->Definitions {
    var profiles:Buffer<Profile>=Buffer.empty();
    var slots:Buffer<u32>=Buffer.empty();
    var count:u32=0;
    var index:u32=0;
    for profile in surfaces {
        var slot:u32=0;
        if length(profile.facing.stops)>0 || profile.direction.strength>0f64 {
            var i:u32=0;
            for candidate in surfaces {
                if i<index && slot==0 && candidate==profile {slot=slots.at_or(i,0);}
                i=i+1;
            }
            if slot==0 {
                profiles=profiles.push(profile);
                count=count+1;
                slot=count;
            }
        }
        slots=slots.push(slot);
        index=index+1;
    }
    let keys=slots.freeze();
    let list=profiles.freeze();
    return Definitions{slots:keys,profiles:list};
}
fn posedEntry(i:u32,base:u32,slot:u32)->Posed {
    let posedSlot:Option<u32>=if slot>0 {Some(slot-1)} else {None};
    return Posed{index:i,base:base-1,slot:posedSlot};
}
fn duplicateSlots(defs:Definitions,points:List<Point>)->Binding {
    var lookup:Map<u64,u32>=Map.empty();
    var profiles:Buffer<Profile>=Buffer.empty();
    for profile in defs.profiles {profiles=profiles.push(profile);}
    var count:u32=length(defs.profiles);
    var posed:Buffer<Posed>=Buffer.empty();
    var i:u32=0;
    for point in points {
        let base=if point.surface>0 {defs.slots.at_or(point.surface-1,0)} else {0};
        if base>0 && point.bone!=0 {
            let profile=defs.profiles.at_or(base-1,none());
            var slot:u32=0;
            if profile.direction.strength>0f64 {
                let key=word_widen_u32_to_u64(base)*4294967296+word_widen_u32_to_u64(point.bone);
                slot=lookup.get_or(key,0);
                if slot==0 {
                    profiles=profiles.push(profile);
                    count=count+1;
                    slot=count;
                    lookup=lookup.set(key,slot);
                }
            }
            posed=posed.push(posedEntry(i,base,slot));
        }
        i=i+1;
    }
    let rows=quot_or(i,512,0)+choose(rem_or(i,512,0)>0,1,0);
    let list=profiles.freeze();
    let moving=posed.freeze();
    return Binding{count:i,rows:rows,height:rows+count,profiles:list,posed:moving,data:[]};
}
record Write {offset:u32,xyz:r.Point,w:f64,}
fn put(data:Buffer<f32>,v:Write)->Buffer<f32> {
    let i=v.offset;
    return data.set(i,f32_from_f64(v.xyz.x)).set(i+1,f32_from_f64(v.xyz.y))
        .set(i+2,f32_from_f64(v.xyz.z)).set(i+3,f32_from_f64(v.w));
}
fn profileRow(data:Buffer<f32>,row:u32,p:Profile)->Buffer<f32> {
    let start=row*2048;
    let f=p.facing;
    let d=p.direction;
    let head=r.point(f64_from_u32(length(f.stops)),f64_from_u32(length(f.colors)),choose(f.shift,1f64,0f64));
    var out:Buffer<f32>=put(data,Write{offset:start,xyz:head,w:choose(d.strength>0f64,1f64,0f64)});
    var k:u32=start+4;
    for stop in f.stops {
        let color=stop.color.fold(fn(v)=>v,fn(e)=>r.point(stop.steps,0f64,choose(f.shift,0f64,-1f64)));
        out=put(out,Write{offset:k,xyz:color,w:stop.cosine});
        k=k+4;
    }
    k=start+36;
    for color in f.colors {
        out=put(out,Write{offset:k,xyz:color,w:0f64});
        k=k+4;
    }
    k=start+292;
    if d.strength>0f64 {
        out=put(out,Write{offset:k,xyz:d.right,w:d.width});
        out=put(out,Write{offset:k+4,xyz:d.front,w:d.strength});
        k=k+8;
        for view in d.colors {
            out=put(out,Write{offset:k,xyz:view.fold(fn(v)=>v,fn(e)=>r.zero()),w:choose(view==None,0f64,1f64)});
            k=k+4;
        }
    }
    return out;
}
fn tag(rows:u32,slot:u32,pixel:Bool)->f64 {
    let id=f64_from_u32(rows+slot);
    return if pixel {-id} else {id};
}
// FacingColors.table. Surface IDs are the original surfaceData[i*8] values.
pub fn table(surfaces:List<Profile>,points:List<Point>)->Option<Binding> {
    let defs=definitions(surfaces);
    if length(defs.profiles)==0 {return None;}
    let b=duplicateSlots(defs,points);
    var data:Buffer<f32>=buffer_fill(b.height*2048,0.0);
    var i:u32=0;
    for point in points {
        let slot=if point.surface>0 {defs.slots.at_or(point.surface-1,0)} else {0};
        if slot>0 {data=put(data,Write{offset:i*4,xyz:point.normal,w:tag(b.rows,slot,point.pixel)});}
        i=i+1;
    }
    var row:u32=b.rows;
    for profile in b.profiles {
        data=profileRow(data,row,profile);
        row=row+1;
    }
    let texels=data.freeze();
    return Some(Binding{..b,data:texels});
}

// Pose samples are indexed by original point id. The frame's covector
// matrix is the inverse transpose, not the positional transformation.
record Frame {normal:Option<r.Point>,covector:r.Matrix,}
record Sample {normal:r.Point,pixel:Bool,kind:u32,free:Bool,frame:Option<Frame>,}
fn rest()->Sample {return Sample{normal:r.zero(),pixel:false,kind:0,free:false,frame:None};}
fn axisWrite(k:u32,axis:r.Point,frame:Frame,w:f64)->Write {
    return Write{offset:k,xyz:r.apply(frame.covector,axis),w:w};
}
// FacingColors.pose returns sparse RGBA writes. Empty means no upload.
// All writes are relative to the same texture, preserving untouched rows.
pub fn pose(b:Binding,samples:List<Sample>)->List<Write> {
    return poseRows(b.rows,b.profiles,b.posed,samples);
}
// For a resident texture retain just these three metadata fields.
fn activeSlot(entry:Posed,active:Bool)->u32 {
    return if active {entry.slot.fold(fn(v)=>v,fn(e)=>entry.base)} else {entry.base};
}
fn poseRows(rows:u32,profiles:List<Profile>,posed:List<Posed>,samples:List<Sample>)->List<Write> {
    return sparsePose(rows,profiles,posed,fn(i)=>samples.at_or(i,rest()));
}
// FacingColors.pose calls the CPU sampler only for posed, non-free
// rigid points. Orbit and two-bone skinning already run on the GPU.
fn facingSample(w:splat.World,i:u32)->Sample {
    let kind=n.uint32(floor(splat.value(w.data,i*16+11)+0.5f64))&15;
    let free=length(w.rig)==0 || w.free.at_or(i,false);
    let surface=splat.triple(w.surfaceData,i*8+1);
    let pixel=splat.value(w.pix,i*8)!=0f64;
    let sample=Sample{normal:surface,pixel:pixel,kind:kind,free:free,frame:None};
    if free || kind==5 || kind==12 || kind==13 {return sample;}
    let axes=splat.directions(w,i,splat.binding(w,i),r.identity(),0f64);
    let normal=splat.normal(r.apply(axes.covector,splat.normalSource(w,i)));
    return Sample{..sample,frame:Some(Frame{normal:normal,covector:axes.covector})};
}
pub fn poseWorld(b:Binding,w:splat.World)->List<Write> {
    return sparsePose(b.rows,b.profiles,b.posed,fn(i)=>facingSample(w,i));
}
fn sparsePose(rows:u32,profiles:List<Profile>,posed:List<Posed>,read:fn(u32)->Sample)->List<Write> {
    var updates:Buffer<Write>=Buffer.empty();
    var seen:Map<u32,Bool>=Map.empty();
    for entry in posed {
        let sample=read(entry.index);
        let kind=sample.kind&15;
        let active=!sample.free && kind!=5 && kind!=12 && kind!=13 && sample.frame!=None;
        let frame=sample.frame.fold(fn(v)=>v,fn(e)=>Frame{normal:None,covector:r.identity()});
        let normal=if active {frame.normal.fold(fn(v)=>v,fn(e)=>sample.normal)} else {sample.normal};
        let slot=activeSlot(entry,active);
        updates=updates.push(Write{offset:entry.index*4,xyz:normal,w:tag(rows,slot+1,sample.pixel)});
        if slot!=entry.base && !seen.get_or(slot,false) {
            let d=profiles.at_or(slot,none()).direction;
            let start=(rows+slot)*2048+292;
            updates=updates.push(axisWrite(start,d.right,frame,d.width));
            updates=updates.push(axisWrite(start+4,d.front,frame,d.strength));
            seen=seen.set(slot,true);
        }
    }
    return updates.freeze();
}

// The texture owner can apply sparse writes directly to its resident buffer.
pub fn applyPose(data:Buffer<f32>,writes:List<Write>)->Buffer<f32> {
    var output:Buffer<f32>=data;
    for update in writes {output=put(output,update);}
    return output;
}
// Retained version of pose for callers which read the table directly.
// The original reports true for every non-empty posed list, even when
// every point has just switched to an analytic or free pose.
record PosedTable {binding:Binding,changed:Bool,}
pub fn commitPose(b:Binding,writes:List<Write>)->PosedTable {
    if length(writes)==0 {return PosedTable{binding:b,changed:false};}
    let data=applyPose(buffer(b.data),writes).freeze();
    return PosedTable{binding:Binding{..b,data:data},changed:true};
}
pub fn poseTable(b:Binding,w:splat.World)->PosedTable {
    return commitPose(b,poseWorld(b,w));
}

// CPU evaluation of the packed RGBA32F rows. Read the signed tag from
// the current image: a freed bone falls back to the original profile
// even though its old transformed axes are still present in the table.
fn rowBand(data:List<f32>,k:u32,base:r.Point,cosine:f64)->r.Point {
    let count=n.uint32(splat.value(data,k));
    let colors=n.uint32(splat.value(data,k+1));
    var band:u32=0;
    for i in 0..8 {
        let at=k+4+i*4;
        if i<count && band==0 && cosine>=splat.value(data,at+3) {band=at;}
    }
    if band==0 {return base;}
    if splat.value(data,k+2)<0.5f64 {
        return if splat.value(data,band+2)<0f64 {base} else {splat.triple(data,band)};
    }
    let steps=splat.value(data,band);
    if steps==0f64 {return base;}
    var nearest:u32=0;
    var score:f64=1e9f64;
    var i:u32=0;
    while i<colors limit 64 {
        let d=r.sub(base,splat.triple(data,k+36+4*i));
        let dist=r.dot(d,d);
        if dist<score {nearest=i;score=dist;}
        i=i+1;
    }
    let slot=n.uint32(m.max(0f64,m.min(f64_from_u32(colors)-1f64,f64_from_u32(nearest)+steps)));
    return splat.triple(data,k+36+4*slot);
}
fn signedRow(data:List<f32>,at:u32)->Option<r.Point> {
    if splat.value(data,at+3)==0f64 {return None;}
    return Some(splat.triple(data,at));
}
fn rowDirection(data:List<f32>,k:u32,transform:r.Matrix)->Direction {
    let right=r.apply(transform,splat.triple(data,k));
    let front=r.apply(transform,splat.triple(data,k+4));
    return Direction{right:right,front:front,width:splat.value(data,k+3),strength:splat.value(data,k+7),
        colors:[signedRow(data,k+8),signedRow(data,k+12),signedRow(data,k+16),signedRow(data,k+20)]};
}
fn viewTransform(view:r.Matrix,model:r.Matrix)->r.Matrix {
    if m.abs(geom.det(model))<=1e-8f64 {return view;}
    return r.multiply(view,r.transpose(geom.inv(model)));
}
record Lens {view:r.Matrix,width:f64,height:f64,focal:f64,ortho:Bool,disabled:u32,}
fn ray(lens:Lens,x:f64,y:f64)->r.Point {
    if lens.ortho {return r.identity().z;}
    return r.point((lens.width*0.5f64-x)/lens.focal,(lens.height*0.5f64-y)/lens.focal,1f64);
}
fn rowTag(b:Binding,i:u32)->f64 {
    return if i>=b.count {0f64} else {splat.value(b.data,i*4+3)};
}
fn paintRow(b:Binding,i:u32,model:r.Matrix,lens:Lens,eye:r.Point,base:r.Point)->r.Point {
    let k=(n.uint32(m.abs(rowTag(b,i)))-1)*2048;
    let transform=viewTransform(lens.view,model);
    let normal=r.apply(transform,splat.triple(b.data,i*4));
    let area=norm(normal)*norm(eye);
    var color:r.Point=base;
    if (lens.disabled&1)==0 && area>=1e-8f64 {
        color=rowBand(b.data,k,base,m.abs(r.dot(normal,eye)/area));
    }
    if (lens.disabled&2)!=0 || splat.value(b.data,k+3)<0.5f64 {return color;}
    return shadeDirection(rowDirection(b.data,k+292,transform),color,eye);
}
// Indexed pattern owners defer negative tags to the indexed pass. The
// shader removes fog before the material operation and restores it once.
record Fragment {x:f64,y:f64,scale:f64,patternOwner:Bool,color:r.Point,fog:r.Point,amount:f64,}
pub fn facingFragment(b:Binding,i:u32,model:r.Matrix,lens:Lens,p:Fragment)->r.Point {
    let code=rowTag(b,i);
    if code==0f64 || (p.patternOwner && code<0f64) || p.amount>=0.999f64 {return p.color;}
    let scale=m.max(1f64,p.scale);
    let eye=ray(lens,(floor(p.x/scale)+0.5f64)*scale,(floor(p.y/scale)+0.5f64)*scale);
    let base=displayColor(geom.divide(r.sub(p.color,r.scale(p.fog,p.amount)),1f64-p.amount));
    return tint(paintRow(b,i,model,lens,eye,base),p.fog,p.amount);
}
pub fn indexedPose(w:splat.World,i:u32,time:f64)->r.Matrix {
    let at=i*16;
    let kind=n.uint32(floor(splat.value(w.data,at+11)+0.5f64))&15;
    if kind==5 {return geom.rot(r.identity().y,time*splat.value(w.data,at+13));}
    if kind==12 || kind==13 {
        let bone=n.uint32(floor(splat.value(w.data,at+12)+0.5f64));
        return splat.transform(w.bones,bone).axes;
    }
    return r.identity();
}
pub fn facingIndexed(b:Binding,i:u32,w:splat.World,time:f64,lens:Lens,x:f64,y:f64,color:r.Point)->r.Point {
    if rowTag(b,i)>=0f64 {return color;}
    return paintRow(b,i,indexedPose(w,i,time),lens,ray(lens,x,y),color);
}

graphics {
    fn facingRay(pixel:Vec2<f32>,size:Vec2<f32>,focal:f32,ortho:Bool)->Vec3<f32> {
        if ortho {return Vec3<f32>(0.0,0.0,1.0);}
        return Vec3<f32>((size*0.5-pixel)/focal,1.0);
    }
    // A negative cosine skips all bands (no row or degenerate vectors).
    fn facingCosine(row:Vec4<f32>,eye:Vec3<f32>)->f32 {
        let area=length(row.xyz)*length(eye);
        if row.w==0.0 || area<0.00000001 {return -1.0;}
        return abs(dot(row.xyz,eye)/area);
    }
    fn directionShade(base:Vec3<f32>,right:Vec4<f32>,front:Vec4<f32>,eye:Vec3<f32>,
        leftColor:Vec4<f32>,rightColor:Vec4<f32>,frontColor:Vec4<f32>,backColor:Vec4<f32>)->Vec3<f32> {
        let view=Vec2<f32>(dot(right.xyz,eye),dot(front.xyz,eye));
        if length(view)<=0.000001*length(eye) {return base;}
        var side=rightColor;
        var longitudinal=frontColor;
        if view.x<0.0 {side=leftColor;}
        if view.y<0.0 {longitudinal=backColor;}
        let axis=abs(view);
        var weight=0.0;
        if axis.y>axis.x {weight=1.0;}
        if right.w>0.0 {
            let angle=atan2(axis.y,axis.x);
            weight=smoothstep(0.78539816339-right.w,0.78539816339+right.w,angle);
        }
        let a=mix(base,side.xyz,side.w);
        let b=mix(base,longitudinal.xyz,longitudinal.w);
        return mix(base,mix(a,b,weight),front.w);
    }
}
