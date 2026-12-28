module Studio.RenderShadowField;
import "render_shadow_volume.ink" as shadow;
import "rig.ink" as r;

// Slate render/moon-shadows.js. Positions are the XYZUV stream in
// vertex order. Surface and buffer IDs stand in for JS object identity.
// Character ranges are sorted, non-overlapping draw ranges. A deck
// prefix is emitted under its moving transform by the caller.
record Span {first:u32,count:u32,}
record Part {key:String,first:u32,count:u32,slot:u32,}
record Surface {
    id:u32,bufferId:u32,vertices:List<f64>,castStart:u32,castEnd:u32,deckCount:u32,
    parts:List<Part>,characters:List<Span>,changes:List<Span>,actorOrSkin:Bool,
}
record Caster {box:shadow.Box,tree:u32,changes:Bool,revision:u32,}
record Motion {
    geometry:u32,skin:u32,foliage:u32,wind:f64,phase:f64,hz:f64,
    falling:u32,dead:List<u32>,actor:List<f64>,
}
record Light {
    center:r.Point,extent:f64,direction:r.Point,size:u32,tolerance:f64,stable:Bool,
    strength:f64,filter:f64,bias:f64,
}
record Stamp {
    id:u32,volume:shadow.Volume,size:u32,geometry:u32,skin:u32,foliage:u32,
    wind:f64,tick:f64,dead:List<u32>,actor:List<f64>,
}
record Cache {stamp:Option<Stamp>,bufferId:u32,casters:List<Caster>,}
record Plan {
    next:Cache,volume:shadow.Volume,strength:f64,filter:f64,bias:f64,
    redraw:Bool,replace:Bool,spans:List<u32>,clearTriangle:Bool,
}

pub fn surface(id:u32,vertices:List<f64>,first:u32,parts:List<Part>)->Surface {
    return Surface{id:id,bufferId:id,vertices:vertices,castStart:first,castEnd:quot_or(length(vertices),5,0),
        deckCount:0,parts:parts,characters:[],changes:[],actorOrSkin:false};
}
pub fn still()->Motion {
    return Motion{geometry:0,skin:0,foliage:0,wind:0f64,phase:0f64,hz:0f64,falling:0,dead:[],actor:[]};
}
pub fn light(center:r.Point,extent:f64,direction:r.Point)->Light {
    return Light{center:center,extent:extent,direction:direction,size:128,tolerance:0f64,stable:false,
        strength:1f64,filter:0f64,bias:0.038f64};
}
pub fn empty()->Cache {return Cache{stamp:None,bufferId:0,casters:[]};}
fn starts(spans:List<Span>)->Map<u32,Bool> {
    var seen:Map<u32,Bool>=Map.empty();
    for a in spans {seen=seen.set(a.first,true);}
    return seen;
}
fn padding(key:String,tree:Bool)->f64 {
    if tree||key=="marker" {return 2f64;}
    if key=="mushroom" {return 0.76f64;}
    if key=="windway" {return 4f64;}
    return 0.08f64;
}
fn box(s:Surface,first:u32,count:u32,pad:f64)->shadow.Box {
    return shadow.envelope(s.vertices,first*5,(first+count)*5,5,first,count,pad);
}
// An incomplete partition must fall back to the full caster range.
// Never cull an unaccounted tail by accepting just a prefix of boxes.
pub fn fieldVolumes(s:Surface)->List<Caster> {
    if s.actorOrSkin||length(s.parts)==0 {return [];}
    let excluded=starts(s.characters);
    let moving=starts(s.changes);
    let n=quot_or(length(s.vertices),5,0);
    var cursor:u32=s.castStart;
    var ok:Bool=true;
    var boxes:Buffer<Caster>=Buffer.empty();
    for p in s.parts {
        ok=ok&&cursor==p.first&&cursor<=n&&p.count<=n-cursor;
        if ok {
            cursor=cursor+p.count;
            if p.count>0&&p.key!="deck"&&p.key!="powder"&&!excluded.contains(p.first) {
                let tree=p.key=="bark"||p.key=="leaves";
                let one:u32=1;
                let bit:u32=if tree {wrapping_shl(one,p.slot&31)} else {0};
                let bounds=box(s,p.first,p.count,padding(p.key,tree));
                boxes=boxes.push(Caster{box:bounds,tree:bit,changes:moving.contains(p.first),revision:0});
            }
        }
    }
    if !ok||cursor!=n {return [];}
    return boxes.freeze();
}
fn revise(s:Surface,c:Caster,revision:u32)->Caster {
    if revision==0||!c.changes||c.revision==revision {return c;}
    let now=box(s,c.box.first,c.box.count,0.015f64);
    return Caster{box:now,tree:0,changes:true,revision:revision};
}
// Abbey rib fragments may disable individual index ranges even when
// their siblings still share the same object-space envelope.
pub fn runs(casters:List<Caster>,v:shadow.Volume,falling:u32,disabled:List<Bool>)->List<u32> {
    let modes=casters.map_indexed(fn(i)=>fn(c)=>if disabled.at_or(i,false) {-1f64}
        else {if (c.tree&falling)!=0 {1f64} else {0f64}});
    return shadow.runs(casters.map(fn(c)=>c.box),v,modes);
}
fn fallback(s:Surface)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    var start:u32=s.castStart+s.deckCount;
    for a in s.characters {
        if a.first>start {out=out.push(start).push(a.first-start);}
        start=a.first+a.count;
    }
    if s.castEnd>start {out=out.push(start).push(s.castEnd-start);}
    return out.freeze();
}
fn quantize(v:f64)->f64 {
    let x=v*512f64;
    let a=floor(x);
    return if x-a>=0.5f64 {a+1f64} else {a};
}
fn stamp(id:u32,v:shadow.Volume,size:u32,m:Motion)->Stamp {
    let tick=if m.hz==0f64 {m.phase} else {floor(m.phase*m.hz)};
    return Stamp{id:id,volume:v,size:size,geometry:m.geometry,skin:m.skin,foliage:m.foliage,
        wind:m.wind,tick:tick,dead:m.dead,actor:m.actor.map(fn(x)=>quantize(x))};
}
fn plan(c:Cache,v:shadow.Volume,l:Light,redraw:Bool,replace:Bool,spans:List<u32>,clear:Bool)->Plan {
    return Plan{next:c,volume:v,strength:r.min(1f64,l.strength),filter:r.max(0f64,l.filter),bias:r.max(0f64,l.bias),
        redraw:redraw,replace:replace,spans:spans,clearTriangle:clear};
}
fn render(old:Cache,s:Surface,l:Light,m:Motion,k:Stamp,deferred:Bool)->Plan {
    if old.stamp==Some(k) {return plan(old,k.volume,l,false,false,[],false);}
    let changed=old.bufferId!=s.bufferId||old.stamp.fold(fn(p)=>p.id!=s.id,fn(unit)=>true);
    let initial=if changed {fieldVolumes(s)} else {old.casters};
    let refresh=changed||old.stamp.fold(fn(p)=>p.geometry!=m.geometry,fn(unit)=>true);
    let boxes=if refresh {initial.map(fn(c)=>revise(s,c,m.geometry))} else {initial};
    let next=Cache{stamp:Some(k),bufferId:s.bufferId,casters:boxes};
    if length(boxes)==0 {return plan(next,k.volume,l,true,changed,fallback(s),false);}
    let spans=runs(boxes,k.volume,m.falling,[]);
    if deferred&&length(spans)==0 {
        let first=boxes.map(fn(c)=>c.box.first).at_or(0,0);
        return plan(next,k.volume,l,true,changed,[first,3],true);
    }
    return plan(next,k.volume,l,true,changed,spans,false);
}
// Surface-only cache. Supply shadowSkinRevision when present, otherwise
// skinRevision. Install next after drawing. A disabled frame keeps the
// last rendered basis and map available when the light returns.
pub fn prepare(old:Cache,s:Surface,l:Light,m:Motion,deferred:Bool)->Result<Plan,String> {
    if !(l.strength>0f64) {
        let prev=old.stamp.fold(fn(k)=>k.volume,fn(unit)=>shadow.Volume{center:r.zero(),extent:1f64,basis:shadow.absent()});
        return Ok(plan(old,prev,Light{..l,strength:0f64},false,false,[],false));
    }
    let n=quot_or(length(s.vertices),5,0);
    if rem_or(length(s.vertices),15,0)!=0||s.castStart>=n||rem_or(s.castStart,3,0)!=0||
        s.castEnd>n||s.castEnd<s.castStart||s.deckCount>s.castEnd-s.castStart {
        return Err("Surface shadow needs XYZ/UV triangles and the first caster vertex");
    }
    let p=l.center;
    if !is_finite(p.x)||!is_finite(p.y)||!is_finite(p.z)||!is_finite(l.extent)||!(l.extent>0f64)||!is_finite(l.strength) {
        return Err("Moon shadow needs a finite center, positive extent and finite strength");
    }
    let proposed=shadow.axes(l.direction);
    if !proposed.valid {return Err("Directional shadow direction must be a finite XYZ vector pointing above the ground");}
    if l.size<128||l.size>2048 {return Err("Shadow map resolution must be an integer from 128 to 2048");}
    let previous=old.stamp.fold(fn(k)=>k.volume.basis,fn(unit)=>shadow.absent());
    let v=shadow.volume(l.center,l.extent,previous,proposed,l.size,l.tolerance,l.stable);
    return Ok(render(old,s,l,m,stamp(s.id,v,l.size,m),deferred));
}

// Abbey entrance (abbey/render.js advance/draw). An indexed object
// owns one position envelope, but a fossil can retire its rib groups
// independently. Counts and offsets here are indices, never bytes.
record Piece {id:u32,count:u32,}
record Indexed {box:shadow.Box,owner:u32,mask:u32,}
pub fn indexed(points:List<r.Point>,placement:r.Transform,owner:u32,first:u32,count:u32,pieces:List<Piece>)->Result<List<Indexed>,String> {
    if count>4294967295-first||rem_or(count,3,0)!=0 {return Err("Invalid shadow index range");}
    var positions:Buffer<f64>=Buffer.empty();
    for p in points {
        let v=r.place(placement,p);
        positions=positions.push(f64_from_f32(f32_from_f64(v.x))).push(f64_from_f32(f32_from_f64(v.y))).push(f64_from_f32(f32_from_f64(v.z)));
    }
    let data=positions.freeze();
    let bounds=shadow.envelope(data,0,length(data),3,first,count,0.015f64);
    if !bounds.valid {return Err("Invalid shadow position range");}
    if length(pieces)==0 {return Ok([Indexed{box:bounds,owner:owner,mask:0}]);}
    let one:u32=1;
    var cursor:u32=first;
    var valid:Bool=true;
    var out:Buffer<Indexed>=Buffer.empty();
    for p in pieces {
        valid=valid&&p.count<=first+count-cursor&&rem_or(p.count,3,0)==0;
        if valid {
            let part=shadow.Box{..bounds,first:cursor,count:p.count};
            out=out.push(Indexed{box:part,owner:owner,mask:wrapping_shl(one,p.id&31)});
            cursor=cursor+p.count;
        }
    }
    if !valid||cursor!=first+count {return Err("Shadow pieces must partition the index range");}
    return Ok(out.freeze());
}
pub fn indexedRuns(entries:List<Indexed>,v:shadow.Volume,disabled:List<Bool>,masks:List<u32>)->List<u32> {
    let modes=entries.map(fn(p)=>if disabled.at_or(p.owner,false)||(masks.at_or(p.owner,0)&p.mask)!=0 {-1f64} else {0f64});
    return shadow.runs(entries.map(fn(p)=>p.box),v,modes);
}
