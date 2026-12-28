module Studio.RenderLightMap;
import "rig.ink" as rig;
import "js_math.ink" as math;
import "js_number.ink" as number;

// A word stores the original RGBA8 byte order with R in its low byte.
// Rectangles stay in transport-cell coordinates. Offsets affect the
// world-space sampling grid only, never placement in the shared bake.
record Rectangle {
    x:f64,z:f64,width:u32,height:u32,y:f64,colour:List<f64>,light:List<f64>,index:Option<u32>,
}
record LightMap {
    step:f64,dx:f64,dz:f64,left:f64,top:f64,x:f64,z:f64,width:u32,height:u32,version:u32,active:Bool,
    fields:List<Rectangle>,pixels:List<u32>,
}
// KIT.rendering.lightMap.create
pub fn create(step:f64,dx:f64,dz:f64)->Result<LightMap,String> {
    if !is_finite(step)||step<=0f64||!is_finite(dx)||!is_finite(dz) {
        return Err("Invalid light map transform");
    }
    return Ok(LightMap{step:step,dx:dx,dz:dz,left:0f64,top:0f64,x:0f64,z:0f64,width:0,height:0,version:0,
        active:false,fields:[],pixels:[]});
}
pub fn dispose(map:LightMap)->LightMap {
    return LightMap{..map,fields:[],pixels:[],active:false};
}
fn safe(x:f64)->Bool {return math.abs(x)<=9007199254740991f64&&floor(x)==x;}
fn valid(b:Rectangle)->Bool {
    if !safe(b.x)||!safe(b.z)||b.width==0||b.height==0||!is_finite(b.y)||length(b.colour)!=3 {return false;}
    if f64_from_u32(length(b.light))!=f64_from_u32(b.width)*f64_from_u32(b.height) {return false;}
    var ok:Bool=true;
    for c in b.colour {if !is_finite(c)||c<0f64 {ok=false;}}
    return ok;
}
fn unsigned(x:f64)->u32 {return u32_from_f64(x).fold(fn(i)=>i,fn(unit)=>0);}
record Extents {left:f64,top:f64,right:f64,bottom:f64,valid:Bool,}
fn bounds(fields:List<Rectangle>)->Extents {
    let limit=9007199254740991f64;
    var box:Extents=Extents{left:limit,top:limit,right: -limit,bottom: -limit,valid:true};
    for b in fields {
        box=Extents{left:math.min(box.left,b.x),top:math.min(box.top,b.z),
            right:math.max(box.right,b.x+f64_from_u32(b.width)),
            bottom:math.max(box.bottom,b.z+f64_from_u32(b.height)),valid:box.valid&&valid(b)};
    }
    return box;
}
fn fits(w:f64,h:f64)->Bool {
    return safe(w)&&safe(h)&&w>0f64&&h>0f64&&w*h<=4294967295f64;
}
pub fn install(map:LightMap,fields:List<Rectangle>)->Result<LightMap,String> {
    if length(fields)==0 {return Ok(LightMap{..dispose(map),version:map.version+1});}
    let box=bounds(fields);
    if !box.valid {return Err("Invalid light rectangle");}
    let x=box.left;
    let z=box.top;
    let w=box.right-x;
    let h=box.bottom-z;
    if !fits(w,h) {return Err("Invalid light map extents");}
    let count=unsigned(w*h);
    var pixels:List<u32>=map.pixels;
    if length(pixels)!=count {
        let blank:Buffer<u32>=buffer_fill(count,0);
        pixels=blank.freeze();
    }
    return Ok(LightMap{..map,left:x,top:z,x:x*map.step,z:z*map.step,width:unsigned(w),height:unsigned(h),
        active:false,fields:fields,pixels:pixels});
}
fn byte(word:u32,shift:u32)->u32 {return wrapping_shr(word,shift)&255;}
fn add(old:f64,e:f64,c:f64)->u32 {
    return number.uint32(math.min(255f64,old+number.round(e*c)))&255;
}
fn paint(old:u32,e:f64,r:f64,g:f64,b:f64,level:u32)->u32 {
    let x=f64_from_u32(byte(old,0));
    let y=f64_from_u32(byte(old,8));
    let z=f64_from_u32(byte(old,16));
    let a=if e>=math.max(x,math.max(y,z)) {level} else {byte(old,24)};
    return add(x,e,r)+wrapping_shl(add(y,e,g),8)+wrapping_shl(add(z,e,b),16)+wrapping_shl(a,24);
}
fn overlay(out:Buffer<u32>,b:Rectangle,start:u32,stride:u32)->Buffer<u32> {
    let r=b.colour.at_or(0,0f64);
    let g=b.colour.at_or(1,0f64);
    let blue=b.colour.at_or(2,0f64);
    let level=unsigned(math.max(0f64,math.min(255f64,number.round((b.y+10f64)*7f64))));
    var pixels:Buffer<u32>=out;
    var j:u32=0;
    for e in b.light {
        let i=start+quot_or(j,b.width,0)*stride+rem_or(j,b.width,0);
        let old=pixels.at_or(i,0);
        pixels=pixels.set(i,paint(old,e,r,g,blue,level));
        j=j+1;
    }
    return pixels;
}
// None enables all switches. An unindexed rectangle always contributes.
pub fn mix(map:LightMap,enabled:Option<List<Bool>>)->LightMap {
    return mixWith(map,fn(i)=>enabled.fold(fn(flags)=>flags.at_or(i,false),fn(unit)=>true));
}
// A runtime source can use sparse ids or a predicate over shared room
// state. Query only indexed rectangles, once each in install order.
pub fn mixWith(map:LightMap,enabled:fn(u32)->Bool)->LightMap {
    if length(map.fields)==0 {return map;}
    var pixels:Buffer<u32>=buffer_fill(map.width*map.height,0);
    var active:Bool=false;
    for b in map.fields {
        let on=b.index.fold(fn(i)=>enabled(i),fn(unit)=>true);
        if on {
            active=true;
            let start=unsigned(b.x-map.left)+unsigned(b.z-map.top)*map.width;
            pixels=overlay(pixels,b,start,map.width);
        }
    }
    return LightMap{..map,pixels:pixels.freeze(),active:active,version:map.version+1};
}

// The stamp alone determines upload work. A new context must release the
// old texture and allocate RGBA8 with linear filtering and clamp-to-edge.
record UploadStamp {width:u32,height:u32,version:u32,}
record Upload {allocate:Bool,replace:Bool,update:Bool,stamp:UploadStamp,}
pub fn bind(map:LightMap,previous:Option<UploadStamp>)->Result<Upload,String> {
    if !map.active||length(map.pixels)==0 {return Err("Cannot bind an inactive light map");}
    let stamp=UploadStamp{width:map.width,height:map.height,version:map.version};
    let allocate=previous.fold(fn(v)=>false,fn(unit)=>true);
    let old=previous.fold(fn(v)=>v,fn(unit)=>stamp);
    let dirty=allocate||old.version!=stamp.version;
    let replace=dirty&&(allocate||old.width!=stamp.width||old.height!=stamp.height);
    return Ok(Upload{allocate:allocate,replace:replace,update:dirty&&!replace,stamp:stamp});
}

// One instance owns at most one RGBA8 texture. A context token identifies
// the device, independently of which texture unit a view uses. The host
// keeps the handle and runs these operations only after a successful bind.
record Texture {context:u32,stamp:UploadStamp,pixels:List<u32>,}
record Instance {map:LightMap,texture:Option<Texture>,}
record Binding {next:Instance,release:Option<u32>,unit:u32,upload:Upload,}
record Disposal {next:Instance,release:Option<u32>,}

pub fn retain(map:LightMap)->Instance {return Instance{map:map,texture:None};}
pub fn installOn(s:Instance,fields:List<Rectangle>)->Result<Instance,String> {
    // An empty install invalidates sampling but leaves reusable storage.
    let map=install(s.map,fields)?;
    return Ok(Instance{..s,map:map});
}
pub fn mixOn(s:Instance,enabled:fn(u32)->Bool)->Instance {
    return Instance{..s,map:mixWith(s.map,enabled)};
}
fn owner(s:Instance)->Option<u32> {return s.texture.fold(fn(t)=>Some(t.context),fn(unit)=>None);}
// The bound RGBA8 image is retained independently of the pending room
// mix. Immutable buffers let a successful whole-image upload share its
// words, including when the source moves to a different device.
fn resident(s:Instance,upload:Upload)->List<u32> {
    if upload.replace || upload.update {return s.map.pixels;}
    return s.texture.fold(fn(v)=>v.pixels,fn(unit)=>[]);
}
pub fn bindTo(s:Instance,context:u32,unit:u32)->Result<Binding,String> {
    let previous:Option<UploadStamp>=s.texture.fold(fn(t)=>if t.context==context {Some(t.stamp)} else {None},fn(u)=>None);
    let upload=bind(s.map,previous)?;
    let release:Option<u32>=if upload.allocate {owner(s)} else {None};
    let texture=Texture{context:context,stamp:upload.stamp,pixels:resident(s,upload)};
    return Ok(Binding{next:Instance{..s,texture:Some(texture)},release:release,unit:unit,upload:upload});
}
pub fn disposeOn(s:Instance)->Disposal {
    return Disposal{next:retain(dispose(s.map)),release:owner(s)};
}

record Field {r:f64,g:f64,b:f64,a:f64,}
record Grid {x:f64,z:f64,inverse:f64,width:f64,}
record UV {u:f64,v:f64,inside:Bool,}
pub fn grid(map:LightMap,local:Bool)->Grid {
    if !map.active {return Grid{x:0f64,z:0f64,inverse:0f64,width:0f64};}
    let x=if local {map.x} else {map.x+map.dx};
    let z=if local {map.z} else {map.z+map.dz};
    return Grid{x:x,z:z,inverse:1f64/map.step,width:f64_from_u32(map.width)};
}
pub fn page_uv(p:rig.Point,n:rig.Point,g:Grid,width:f64,height:f64,rows:f64)->UV {
    let x=(p.x+0.168f64*n.x-g.x)*g.inverse+0.5f64;
    let y=(p.z+0.168f64*n.z-g.z)*g.inverse+0.5f64;
    if math.min(x,y)<0.5f64||x>g.width-0.5f64||y>rows-0.5f64||width<=0f64||height<=0f64 {
        return UV{u:0f64,v:0f64,inside:false};
    }
    return UV{u:(x+(width-g.width))/width,v:y/height,inside:true};
}
pub fn unpack(word:u32)->Field {
    return Field{r:f64_from_u32(byte(word,0))/255f64,g:f64_from_u32(byte(word,8))/255f64,
        b:f64_from_u32(byte(word,16))/255f64,a:f64_from_u32(byte(word,24))/255f64};
}
fn blend(a:Field,b:Field,t:f64)->Field {
    return Field{r:a.r+(b.r-a.r)*t,g:a.g+(b.g-a.g)*t,b:a.b+(b.b-a.b)*t,a:a.a+(b.a-a.a)*t};
}
fn clamp(x:f64,upper:f64)->f64 {return math.max(0f64,math.min(upper,x));}
// LOD zero, normalized RGBA8, linear filtering with clamp-to-edge.
pub fn sample(words:List<u32>,width:u32,height:u32,uv:UV)->Field {
    if !uv.inside||width==0||height==0||f64_from_u32(width)*f64_from_u32(height)>f64_from_u32(length(words)) {
        return unpack(0);
    }
    let x=clamp(uv.u*f64_from_u32(width)-0.5f64,f64_from_u32(width-1));
    let y=clamp(uv.v*f64_from_u32(height)-0.5f64,f64_from_u32(height-1));
    let l=unsigned(floor(x));
    let r=if l<width-1 {l+1} else {l};
    let top=unsigned(floor(y))*width;
    let bottom=if top<(height-1)*width {top+width} else {top};
    let a=blend(unpack(words.at_or(top+l,0)),unpack(words.at_or(top+r,0)),x-floor(x));
    let b=blend(unpack(words.at_or(bottom+l,0)),unpack(words.at_or(bottom+r,0)),x-floor(x));
    return blend(a,b,y-floor(y));
}
fn smooth(a:f64,b:f64,x:f64)->f64 {
    return rig.smooth((x-a)/(b-a));
}
pub fn page_light(p:rig.Point,n:rig.Point,time:f64,field:Field)->rig.Point {
    let h=p.y-(field.a*(255f64/7f64)-10f64);
    let lift=(1f64-smooth(0.32f64,2.84f64,math.abs(h)))*(1f64-smooth(0.48f64,1.83f64,h)*rig.sat(n.y));
    let heat=math.max(0f64,field.r-math.max(field.b,field.g));
    let flutter=1f64+heat*(0.063f64*math.sin(time*6.53f64+p.x)+0.037f64*math.sin(time*9.72f64-p.z));
    let a=lift*flutter;
    let b=0.89f64+0.11f64*math.max(0f64,n.y);
    return rig.point(field.r*a*b,field.g*a*b,field.b*a*b);
}
pub fn evaluate(map:LightMap,local:Bool,p:rig.Point,n:rig.Point,time:f64)->rig.Point {
    return evaluateAtlas(map,local,p,n,time,map.pixels,map.width,map.height);
}
// SPILL_MAP shares the host's atlas with unrelated texels. Its transport
// occupies the rightmost columns and starts at row zero. Reject samples
// outside the occupied rows before filtering the packed pixels.
pub fn evaluateAtlas(map:LightMap,local:Bool,p:rig.Point,n:rig.Point,time:f64,
    words:List<u32>,width:u32,height:u32)->rig.Point {
    if !map.active||width<map.width||height<map.height {return rig.point(0f64,0f64,0f64);}
    let uv=page_uv(p,n,grid(map,local),f64_from_u32(width),f64_from_u32(height),f64_from_u32(map.height));
    if !uv.inside {return rig.point(0f64,0f64,0f64);}
    return page_light(p,n,time,sample(words,width,height,uv));
}
pub fn sampleBound(b:Binding,local:Bool,p:rig.Point,n:rig.Point,time:f64)->rig.Point {
    return b.next.texture.fold(fn(t)=>evaluateAtlas(b.next.map,local,p,n,time,t.pixels,t.stamp.width,t.stamp.height),
        fn(unit)=>rig.zero());
}
// Slate field receivers use distance to the frost front, not terrain
// snow weight. A dry, uncovered receiver has cold=2 and liquid=0.
// Cool light passes through the crust. Molten and wet pixels self-light.
pub fn surface_response(light:rig.Point,cold:f64,liquid:f64,strength:f64)->f64 {
    let cover=if light.x>light.z {0.82f64*(1f64-smooth(0.76f64,1.08f64,cold))} else {0f64};
    return strength*(1f64-cover)*math.max(0f64,1f64-liquid);
}
pub fn reflect_page_light(base:rig.Point,light:rig.Point,strength:f64)->rig.Point {
    let value=math.max(0f64,base.x*0.25f64+base.y*0.59f64+base.z*0.16f64);
    let grain=0.31f64+0.77f64*value;
    return rig.point(base.x+grain*math.max(0f64,1f64-base.x)*light.x*strength,
        base.y+grain*math.max(0f64,1f64-base.y)*light.y*strength,
        base.z+grain*math.max(0f64,1f64-base.z)*light.z*strength);
}

// No bindings: the caller chooses a standalone texture or a right-aligned
// spill atlas. Sample linearly at lod 0 only when the returned z is positive.
graphics {
    // Storage-buffer callers can supply the four neighbours of
    // uv.xy*dim-0.5 and its fractional part, clamping both edge indices.
    fn lightMapPixel(word:u32)->Vec4<f32> {
        return Vec4<f32>(f32(word&255u),f32((word>>8u)&255u),f32((word>>16u)&255u),f32(word>>24u))/255.0;
    }
    fn lightMapSample(a:u32,b:u32,c:u32,d:u32,k:Vec2<f32>)->Vec4<f32> {
        let top=mix(lightMapPixel(a),lightMapPixel(b),k.x);
        let bottom=mix(lightMapPixel(c),lightMapPixel(d),k.x);
        return mix(top,bottom,k.y);
    }
    fn pageLightUV(p:Vec3<f32>,n:Vec3<f32>,grid:Vec4<f32>,dim:Vec2<f32>,rows:f32)->Vec3<f32> {
        let uv=(p.xz+n.xz*0.168-grid.xy)*grid.z+Vec2<f32>(0.5,0.5);
        if min(uv.x,uv.y)<0.5 || uv.x>grid.w-0.5 || uv.y>rows-0.5 {
            return Vec3<f32>(0.0,0.0,0.0);
        }
        return Vec3<f32>((uv.x+(dim.x-grid.w))/dim.x,uv.y/dim.y,1.0);
    }
    fn pageLight(p:Vec3<f32>,n:Vec3<f32>,time:f32,field:Vec4<f32>)->Vec3<f32> {
        let h=p.y-(field.w*(255.0/7.0)-10.0);
        let lift=(1.0-smoothstep(0.32,2.84,abs(h)))*(1.0-smoothstep(0.48,1.83,h)*clamp(n.y,0.0,1.0));
        let heat=max(0.0,field.x-max(field.z,field.y));
        let flutter=1.0+heat*(0.063*sin(time*6.53+p.x)+0.037*sin(time*9.72-p.z));
        return field.xyz*(lift*flutter)*(0.89+0.11*max(0.0,n.y));
    }
    fn surfaceResponse(light:Vec3<f32>,cold:f32,liquid:f32,strength:f32)->f32 {
        let cover=select(0.0,0.82*(1.0-smoothstep(0.76,1.08,cold)),light.x>light.z);
        return strength*(1.0-cover)*max(0.0,1.0-liquid);
    }
    fn reflectPageLight(base:Vec3<f32>,light:Vec3<f32>,strength:f32)->Vec3<f32> {
        let value=max(0.0,dot(base,Vec3<f32>(0.25,0.59,0.16)));
        let grain=max(Vec3<f32>(0.0,0.0,0.0),Vec3<f32>(1.0,1.0,1.0)-base)*(0.31+0.77*value);
        return base+grain*light*strength;
    }
}
