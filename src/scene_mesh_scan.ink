module Studio.SceneMeshScan;
import "scene_meshes.ink" as s;
import "scene_mesh.ink" as mesh;
import "geometry_math.ink" as math;
import "geometry_profile.ink" as p;
import "portlook_batch.ink" as batch;
import "portlook_core.ink" as look;
import "sprite_surface.ink" as sprite;
import "rig.ink" as r;

// Registered RGBA scan materials with default semantic mip settings.
// Presence flags distinguish a default from a value explicitly authored
// in the original registration. Source RGBA words are in RRGGBBAA order.
record Scan {
    material:String,explicitColor:Bool,explicitCutoff:Bool,normal:List<u32>,
    rough:Option<f64>,roughness:List<u32>,pixels:List<u32>,sourceView:List<f64>,angles:List<f64>,
}
pub fn scan(id:String)->Scan {
    return Scan{material:id,explicitColor:false,explicitCutoff:false,normal:[],rough:None,roughness:[],
        pixels:[],sourceView:[],angles:[]};
}
record Info {width:u32,height:u32,captured:Bool,registration:String,sourceView:List<f64>,angles:List<f64>,}
// Retain the level inputs. Resolve them at upload time so picking and
// reposing never rebuild a material's full texture pyramid.
record Chain {slot:u32,material:String,info:Info,visible:Bool,source:s.Material,scan:Scan,}
pub fn semanticLevels(c:Chain)->List<batch.Image> {
    return if c.visible {levels(c.source,c.scan)} else {[]};
}
record Registered {source:s.Input,mesh:s.SceneMesh,scans:List<Scan>,chains:List<Chain>,}
record Texel {x:u32,y:u32,pigment:Option<u32>,roughness:Option<f64>,normal:Option<r.Point>,}
record Edit {mesh:String,material:String,registration:String,texels:List<Texel>,}
record Asset {format:String,version:u32,edits:List<Edit>,}
pub fn asset(edits:List<Edit>)->Asset {return Asset{format:"ink-studio/scan-paint",version:1,edits:edits};}
fn validCapture(a:Scan,n:u32)->Bool {
    let v=a.sourceView;
    let t=a.angles;
    if length(a.pixels)==0 {return length(v)==0&&length(t)==0;}
    return length(a.pixels)==n && length(v)==4 && s.allFinite(v) &&
        (v.at_or(3,0f64)==1f64 || v.at_or(3,0f64)==0f64 && math.len(mesh.point(v,0))>=1e-8f64) &&
        (length(t)==0 || length(t)==2 && t.at_or(0,0f64)>= -1f64 && t.at_or(0,0f64)<t.at_or(1,0f64) && t.at_or(1,0f64)<=1f64);
}
fn valid(a:Scan,m:s.Material)->Bool {
    let n=m.width*m.height;
    return m.width<=1024 && m.height<=1024 && length(m.pixels)==n &&
        (length(a.normal)==0 || length(a.normal)==n) &&
        a.rough.fold(fn(v)=>s.unit(v)&&length(a.roughness)==0,fn(u)=>true) &&
        (length(a.roughness)==0 || length(a.roughness)==n && foldl(a.roughness,true,fn(b)=>fn(ok)=>ok&&b<=255)) &&
        validCapture(a,n);
}
fn array(items:List<String>)->String {
    let body=foldl(items,"",fn(item)=>fn(prev)=>if prev=="" {item} else {string_concat(prev,string_concat(",",item))});
    return string_concat("[",string_concat(body,"]"));
}
fn num(x:f64)->String {return if x==0f64 {"0"} else {mesh.text(x)};}
fn numbers(values:List<f64>)->String {return if length(values)==0 {"null"} else {array(values.map(fn(v)=>num(v)))};}
fn header(m:s.Material,a:Scan)->String {
    let color=if a.explicitColor||m.color!=16777215 {num(f64_from_u32(m.color))} else {"null"};
    let cutoff=if a.explicitCutoff||m.alphaCutoff!=0.5f64 {num(m.alphaCutoff)} else {"null"};
    let id=string_concat("\"",string_concat(m.id,"\""));
    return array([num(f64_from_u32(m.width)),num(f64_from_u32(m.height)),id,color,cutoff,"null",numbers(a.sourceView),numbers(a.angles)]);
}
// Hash typed arrays as their native little-endian bytes. For material
// names require printable ASCII without JSON escaping in this adapter.
fn plain(id:String)->Bool {
    return repeat_until(string_byte_len(id),true,fn(ok)=>!ok,fn(i)=>fn(ok)=>safe(s.byte(id,i)));
}
fn safe(b:u32)->Bool {return b>=32 && b<127 && b!=34 && b!=92;}
fn mix(h:u32,b:u32)->u32 {return (h^b)*16777619;}
fn word(h:u32,w:u32)->u32 {
    let lo=mix(mix(h,w&255),wrapping_shr(w,8)&255);
    return mix(mix(lo,wrapping_shr(w,16)&255),wrapping_shr(w,24));
}
fn text(h:u32,v:String)->u32 {
    return repeat_until(string_byte_len(v),h,fn(n)=>false,fn(i)=>fn(n)=>mix(n,s.byte(v,i)));
}
fn floats(h:u32,v:List<f64>)->u32 {return foldl(v,h,fn(x)=>fn(n)=>word(n,f32_bits(f32_from_f64(x))));}
fn pixels(h:u32,v:List<u32>)->u32 {return foldl(v,h,fn(x)=>fn(n)=>word(n,s.abgr(x)));}
fn hex(h:u32)->String {
    var v:u32=h;
    var out:String="";
    for i in 0..8 {
        let k=v&15;
        out=string_concat(string_slice("0123456789abcdef",k,k+1).fold(fn(c)=>c,fn(u)=>""),out);
        v=wrapping_shr(v,4);
    }
    return out;
}
fn registration(m:s.SceneMesh,authoredSlots:Bool,material:s.Material,a:Scan)->String {
    let initial=text(2166136261,header(material,a));
    let uv=s.coords(m.layouts,s.resolve(m.bindings,"pigment"));
    let base=floats(floats(initial,m.rest),uv);
    let indices=foldl(m.indices,base,fn(i)=>fn(h)=>word(h,i));
    let ids=if authoredSlots {foldl(m.slots,indices,fn(i)=>fn(h)=>mix(h,i))} else {indices};
    let color=pixels(pixels(ids,material.pixels),a.normal);
    let rough=a.rough.fold(fn(v)=>text(color,num(v)),fn(u)=>foldl(a.roughness,color,fn(b)=>fn(h)=>mix(h,b)));
    return hex(pixels(rough,a.pixels));
}
fn bytes(words:List<u32>)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for w in words {
        let rgb=s.rgb(wrapping_shr(w,8));
        out=out.push(rgb.x).push(rgb.y).push(rgb.z).push(f64_from_u32(w&255));
    }
    return out.freeze();
}
fn levels(m:s.Material,a:Scan)->List<batch.Image> {
    let pigment=bytes(p.indices(length(m.pixels)).map(fn(i)=>s.paint(m,i,false)));
    let rule=look.MipRule{variance:1f64,coverage:0.06f64,palette:[],protect:[],normal:length(a.normal)>0,
        scan:length(a.pixels)>0,rough:a.rough.fold(fn(v)=>v,fn(u)=>0.65f64),metal:0f64,perPixel:0};
    let src=look.SourceRow{pigment:pigment,normal:bytes(a.normal),appearance:bytes(a.pixels),indices:[],
        roughness:a.roughness.map(fn(v)=>f64_from_u32(v)),metal:[],emission:[]};
    return batch.chain(m.width,m.height,rule,src,batch.colors());
}
fn chain(m:s.SceneMesh,src:s.Input,a:Scan,slot:u32)->Chain {
    let material=src.materials.at_or(slot,s.solid("",0));
    let angles=if length(a.pixels)>0 && length(a.angles)==0 {[0.75f64,0.99f64]} else {a.angles};
    let info=Info{width:material.width,height:material.height,captured:length(a.pixels)>0,
        registration:registration(m,length(src.source.tmat)>0,material,a),sourceView:a.sourceView,angles:angles};
    let visible=m.layer.regions.at_or(slot,sprite.whole(0,0)).width>0;
    return Chain{slot:slot,material:a.material,info:info,visible:visible,source:material,scan:a};
}
fn slotOf(src:s.Input,id:String)->u32 {
    let n=length(src.materials);
    return repeat_until(n,n,fn(k)=>k<n,fn(i)=>fn(k)=>if src.materials.at_or(i,s.solid("",0)).id==id {i} else {n});
}
fn applyNormals(m:s.SceneMesh,scans:List<Scan>,src:s.Input)->s.SceneMesh {
    if !foldl(scans,false,fn(a)=>fn(any)=>any||length(a.normal)>0) {return m;}
    let image=m.layer.surface.atlas.image;
    var out:Buffer<u32>=buffer_fill(image.width*image.height,0);
    for a in scans {
        let rect=m.layer.regions.at_or(slotOf(src,a.material),sprite.whole(0,0));
        if length(a.normal)>0 {
            for y in p.indices(rect.height) {
                for x in p.indices(rect.width) {
                    out=out.set((rect.y+y)*image.width+rect.x+x,s.abgr(a.normal.at_or(y*rect.width+x,0)));
                }
            }
        }
    }
    let surface=sprite.Mesh{..m.layer.surface,normalPixels:out.freeze()};
    return s.SceneMesh{..m,layer:s.Layer{..m.layer,surface:surface}};
}
pub fn register(src:s.Input,scans:List<Scan>)->Result<Registered,String> {
    let m=s.create(src)?;
    if length(scans)>length(src.materials) || !s.unique(scans.map(fn(a)=>a.material)) {return Err("Duplicate scan material");}
    var ok:Bool=true;
    var total:u32=0;
    for a in scans {
        let slot=slotOf(src,a.material);
        let rect=m.layer.regions.at_or(slot,sprite.whole(0,0));
        total=total+rect.width*rect.height;
        ok=ok&&plain(a.material)&&valid(a,src.materials.at_or(slot,s.solid("",0)));
    }
    if !ok || total>1048576 {return Err("Invalid scan registration or texture budget");}
    return Ok(prepare(m,src,scans));
}
fn prepare(m:s.SceneMesh,src:s.Input,scans:List<Scan>)->Registered {
    var chains:Buffer<Chain>=Buffer.empty();
    for a in scans {chains=chains.push(chain(m,src,a,slotOf(src,a.material)));}
    return Registered{source:src,mesh:applyNormals(m,scans,src),scans:scans,chains:chains.freeze()};
}
pub fn scanMaterial(a:Registered,id:String)->Result<Info,String> {
    let missing:Result<Info,String>=Err("Unknown registered scan material");
    return foldl(a.chains,missing,fn(item)=>fn(prev)=>if item.material==id {Ok(item.info)} else {prev});
}
pub fn pose(a:Registered,positions:List<f64>)->Result<Registered,String> {
    let live=s.pose(a.mesh,positions)?;
    return Ok(Registered{..a,mesh:live});
}

fn blank()->Texel {return Texel{x:0,y:0,pigment:None,roughness:None,normal:None};}
fn direction(n:r.Point)->Bool {return math.len(n)>1e-8f64 && is_finite(math.len(n));}
fn validEdit(t:Texel,m:s.Material)->Bool {
    return t.x<m.width && t.y<m.height && (t.pigment!=None||t.roughness!=None||t.normal!=None) &&
        t.pigment.fold(fn(c)=>c<=16777215,fn(u)=>true) && t.roughness.fold(fn(v)=>s.unit(v),fn(u)=>true) &&
        t.normal.fold(fn(n)=>direction(n),fn(u)=>true);
}
record Changes {values:List<Texel>,pigment:Bool,rough:Bool,normal:Bool,}
fn changes(m:s.Material,edits:List<Texel>)->Result<Changes,String> {
    if length(edits)==0 || length(edits)>m.width*m.height {return Err("Expected bounded scan texel edits");}
    var values:Buffer<Texel>=buffer_fill(m.width*m.height,blank());
    var valid:Bool=true;
    var pigment:Bool=false;
    var rough:Bool=false;
    var normal:Bool=false;
    for t in edits {
        let index=t.y*m.width+t.x;
        valid=valid && validEdit(t,m) && values.at_or(index,blank())==blank();
        values=values.set(index,t);
        pigment=pigment||t.pigment!=None;
        rough=rough||t.roughness!=None;
        normal=normal||t.normal!=None;
    }
    if !valid {return Err("Invalid or duplicate scan texel");}
    return Ok(Changes{values:values.freeze(),pigment:pigment,rough:rough,normal:normal});
}
fn recolor(m:s.Material,c:Changes,i:u32)->u32 {
    let raw=m.pixels.at_or(i,0);
    return c.values.at_or(i,blank()).pigment.fold(fn(color)=>color*256+(raw&255),fn(u)=>s.paint(m,i,true));
}
fn channel(v:f64,len:f64)->u32 {return math.unsigned(128f64+floor(127f64*v/len+0.5f64));}
fn encode(n:r.Point)->u32 {
    let len=math.len(n);
    return ((channel(n.x,len)*256+channel(n.y,len))*256+channel(n.z,len))*256+255;
}
fn finish(x:f64)->u32 {return math.unsigned(floor(x*255f64+0.5f64));}
fn editScan(a:Scan,c:Changes,n:u32)->Scan {
    let default=finish(a.rough.fold(fn(v)=>v,fn(u)=>0.65f64));
    let normal=if c.normal {p.indices(n).map(fn(i)=>c.values.at_or(i,blank()).normal.fold(fn(v)=>encode(v),
        fn(u)=>a.normal.at_or(i,0)))} else {a.normal};
    let rough=if c.rough {p.indices(n).map(fn(i)=>c.values.at_or(i,blank()).roughness.fold(fn(v)=>finish(v),
        fn(u)=>a.roughness.at_or(i,default)))} else {a.roughness};
    return Scan{..a,explicitColor:a.explicitColor||c.pigment,normal:normal,roughness:rough,
        rough:if c.rough {None} else {a.rough}};
}
record Draft {materials:List<s.Material>,scans:List<Scan>,}
fn paintOne(a:Registered,d:Draft,e:Edit)->Result<Draft,String> {
    let info=scanMaterial(a,e.material)?;
    if info.registration!=e.registration {return Err("Stale scan registration");}
    let slot=slotOf(a.source,e.material);
    let m=d.materials.at_or(slot,s.solid("",0));
    let c=changes(m,e.texels)?;
    let n=m.width*m.height;
    let revised=if c.pigment {s.Material{..m,color:16777215,pixels:p.indices(n).map(fn(i)=>recolor(m,c,i))}} else {m};
    return Ok(Draft{materials:d.materials.map(fn(old)=>if old.id==e.material {revised} else {old}),
        scans:d.scans.map(fn(old)=>if old.material==e.material {editScan(old,c,n)} else {old})});
}
fn next(a:Registered,prev:Result<Draft,String>,e:Edit)->Result<Draft,String> {
    let draft=prev?;
    return paintOne(a,draft,e);
}
fn apply(a:Registered,edits:List<Edit>)->Result<Registered,String> {
    if length(edits)==0 {return Ok(a);}
    if length(edits)>length(a.scans) || !s.unique(edits.map(fn(e)=>e.material)) {return Err("Duplicate or unknown scan material");}
    let start:Result<Draft,String>=Ok(Draft{materials:a.source.materials,scans:a.scans});
    var state:Result<Draft,String>=start;
    for e in edits {state=next(a,state,e);}
    let d=state?;
    // The pinned edit rebuilds only the pigment chart and the authored
    // normals on the rest geometry, then reapplies the current pose once.
    let m=a.mesh;
    let geometry=mesh.Mesh{..a.source.source,pos:m.rest,uvs:s.coords(m.layouts,s.resolve(m.bindings,"pigment")),normals:m.normals};
    let src=s.Input{..a.source,id:m.id,objectId:m.objectId,source:geometry,materials:d.materials,layouts:[],bindings:[],faces:[]};
    return rebuild(src,d.scans,m);
}
fn rebuild(src:s.Input,scans:List<Scan>,m:s.SceneMesh)->Result<Registered,String> {
    let updated=register(src,scans)?;
    if s.revision(m)==0f64 {return Ok(updated);}
    return pose(updated,m.positions);
}
fn advance(prev:Result<List<Registered>,String>,a:Registered,edits:List<Edit>)->Result<List<Registered>,String> {
    let rows=prev?;
    let changed=apply(a,edits.filter(fn(e)=>e.mesh==a.mesh.id))?;
    return Ok(rows.concat([changed]));
}
pub fn paintMeshes(rows:List<Registered>,asset:Asset)->Result<List<Registered>,String> {
    if asset.format!="ink-studio/scan-paint" || asset.version!=1 || length(asset.edits)>2048 {
        return Err("Expected a version 1 scan paint asset");
    }
    let ids=rows.map(fn(a)=>a.mesh.id);
    if !foldl(asset.edits,true,fn(e)=>fn(ok)=>ok && foldl(ids,false,fn(id)=>fn(found)=>found||id==e.mesh)) {
        return Err("Missing scan mesh");
    }
    let start:Result<List<Registered>,String>=Ok([]);
    var result:Result<List<Registered>,String>=start;
    for a in rows {result=advance(result,a,asset.edits);}
    return result;
}
record Layer {draw:s.Layer,chains:List<Chain>,}
pub fn layers(authored:List<Registered>,enabled:Bool,additional:List<Registered>,paint:Option<Asset>)->Result<List<Layer>,String> {
    if !enabled {return Ok([]);}
    let all=authored.concat(additional);
    let checked=s.listMeshes(all.map(fn(a)=>a.mesh),true,[])?;
    if length(checked)==0 && paint==None {return Ok([]);}
    let edited:Result<List<Registered>,String>=paint.fold(fn(data)=>paintMeshes(all,data),fn(u)=>Ok(all));
    let items=edited?;
    return Ok(items.map(fn(a)=>Layer{draw:s.layer(a.mesh),chains:a.chains.filter(fn(c)=>c.visible)}));
}

// Replacing a registered material also replaces the normal atlas and
// semantic levels, even if the new mesh has the same pose revision.
record Resident {surface:sprite.Resident,registrations:List<String>,}
record Upload {plan:sprite.Plan,chains:List<Chain>,next:Resident,}
pub fn upload(a:Registered,surface:u64,cycle:u64,prior:Option<Resident>)->Result<Upload,String> {
    let ids=a.chains.map(fn(c)=>c.info.registration);
    let previous:Option<sprite.Resident>=prior.fold(fn(old)=>if old.registrations==ids {Some(old.surface)} else {None},fn(u)=>None);
    let plan=s.upload(a.mesh,surface,cycle,previous)?;
    return Ok(Upload{plan:plan,chains:if plan.replace {a.chains.filter(fn(c)=>c.visible)} else {[]},
        next:Resident{surface:plan.next,registrations:ids}});
}

record Frame {daylight:Bool,appearance:f64,}
pub fn scanFrame(daylight:Bool,appearance:f64)->Result<Frame,String> {
    if !s.unit(appearance) {return Err("Scan appearance must be a unit weight");}
    return Ok(Frame{daylight:daylight,appearance:appearance});
}
fn pixel(image:batch.Image,u:f64,v:f64)->look.Pixel {
    let x=math.unsigned(look.texelX(r.sat(u),f64_from_u32(image.w)));
    let y=math.unsigned(look.texelX(r.sat(v),f64_from_u32(image.h)));
    let stride=image.w*image.h*4;
    let at=(y*image.w+x)*4;
    let bytes=p.indices(16).map(fn(i)=>image.rgba.at_or(at+quot_or(i,4,0)*stride+(i&3),0f64));
    return look.Pixel{bytes:bytes,threshold:(y&3)*4+(x&3)};
}
pub fn sample(images:List<batch.Image>,u:f64,v:f64,footprint:f64)->Option<look.Sample> {
    return sampleLevels(images,u,v,footprint,1f64);
}
pub fn sampleLevels(images:List<batch.Image>,u:f64,v:f64,footprint:f64,strength:f64)->Option<look.Sample> {
    if length(images)==0 {return None;}
    let lod=r.min(look.lod(footprint),f64_from_u32(length(images)-1));
    let blank=batch.Image{w:1,h:1,rgba:[]};
    let a=images.at_or(math.unsigned(floor(lod)),blank);
    let b=images.at_or(math.unsigned(ceil(lod)),blank);
    let rank=[0f64,8f64,2f64,10f64,12f64,4f64,14f64,6f64,3f64,11f64,1f64,9f64,15f64,7f64,13f64,5f64];
    return Some(look.sampleMip(pixel(a,u,v),pixel(b,u,v),lod-floor(lod),strength,length(a.rgba)==a.w*a.h*16,rank));
}
fn vec(v:r.Point)->List<f64> {return [v.x,v.y,v.z];}
pub fn shade(frame:Frame,info:Info,surface:look.Sample,normal:r.Point,view:r.Point,at:r.Point)->r.Point {
    let m=look.Material{roughness:surface.roughness,emission:surface.emission,sheen:0.28f64,captured:surface.captured,
        daylight:frame.daylight,ambient:1f64,custom:false,intensity:1f64,floatLight:false,appearance:frame.appearance,
        source:info.sourceView,angles:info.angles,position:vec(at),irradiance:[],highlight:[]};
    let light=math.unit(r.point(-0.45f64,0.66f64,0.60f64));
    return mesh.point(look.mipLighting(surface.color,vec(normal),vec(view),vec(light),m),0);
}
