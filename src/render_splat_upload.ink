module Studio.RenderSplatUpload;

import "render_splats.ink" as splats;
import "render_budget.ink" as budget;
import "splats_lod.ink" as lod;
import "splats_codec.ink" as codec;
import "rig.ink" as r;

// p79-splat-lod.js writeRow / packSplats. Only the native data channel
// belongs here. Animated callers can instead supply their existing 16
// floats per slot, including the flags and auxiliary lanes at 11..15.
record StaticSplat {position:r.Point,color:r.Point,opacity:f64,cov:lod.Cov,normal:Option<r.Point>,}
fn bounded(v:r.Point,lo:f64,hi:f64)->Bool {
    return v.x>=lo && v.x<=hi && v.y>=lo && v.y<=hi && v.z>=lo && v.z<=hi;
}
fn valid(s:StaticSplat)->Bool {
    let q=s.cov;
    return bounded(s.position,-1e6f64,1e6f64) && bounded(s.color,0f64,1f64) &&
        s.opacity>=0f64 && s.opacity<=1f64 &&
        bounded(r.point(q.a,q.b,q.c),-1e12f64,1e12f64) &&
        bounded(r.point(q.d,q.e,q.f),-1e12f64,1e12f64) && lod.valid(q) &&
        s.normal.fold(fn(n)=>bounded(n,-1e6f64,1e6f64) && lod.normal(n),fn(unit)=>true);
}
pub fn pack(rows:List<StaticSplat>,alphaScale:f64)->Result<List<f32>,String> {
    if length(rows)>250000 || !(alphaScale>=1e-6f64 && alphaScale<=10f64) {
        return Err("Native splat packing needs a bounded static splat list");
    }
    var data:Buffer<f32>=Buffer.empty();
    var ok:Bool=true;
    for s in rows {
        ok=ok && valid(s);
        if ok {
            for value in lod.pack(s.position,s.color,s.cov,s.opacity,alphaScale) {
                data=data.push(f32_from_f64(value));
            }
        }
    }
    if !ok {return Err("Invalid native splat");}
    return Ok(data.freeze());
}

// Rebirth app.js uploadWorld / textureRows. One row is 512 slots of
// four RGBA32F texels each. count excludes spare capacity. The source
// may already contain extra inactive rows, or need final zero padding.
record Layout {count:u32,capacity:u32,rows:u32,words:u32,}
pub fn layout(words:u32,count:u32,capacity:u32)->Result<Layout,String> {
    let slots=if capacity==0 {count} else {capacity};
    if (words&15)!=0 || count>wrapping_shr(words,4) || count>slots || slots>268434944 {
        return Err("Invalid splat texture layout");
    }
    return Ok(Layout{count:count,capacity:slots,rows:wrapping_shr(slots+511,9),words:words});
}
// Transfer offsets index the original source in floats. The suffix
// described by zeros must be cleared even when staging space is reused.
record Transfer {rect:splats.Rectangle,read:u32,zeros:u32,}
fn transfer(rect:splats.Rectangle,words:u32)->Transfer {
    let size=rect.width*rect.height*4;
    let left=if rect.offset<words {words-rect.offset} else {0};
    let read=if left<size {left} else {size};
    return Transfer{rect:rect,read:read,zeros:size-read};
}
fn validRectangle(q:splats.Rectangle)->Bool {
    return q.x<2048 && q.width>0 && q.width<=2048-q.x && ((q.x|q.width)&3)==0 &&
        q.height>0 && q.y<524287 && q.height<=524287-q.y &&
        (q.height==1 || q.width==2048) && q.offset==q.y*8192+q.x*4;
}
// Only padded transfers need staging on a renderer with source offsets.
// Explicitly request the contiguous payload for other consumers. Validate
// coordinates before computing products or allocating a padded suffix.
pub fn payload(data:List<f32>,t:Transfer)->Result<List<f32>,String> {
    let q=t.rect;
    if !validRectangle(q) {return Err("Invalid splat transfer rectangle");}
    if (length(data)&15)!=0 || transfer(q,length(data))!=t {
        return Err("Splat transfer no longer matches source");
    }
    let start=if t.read==0 {0} else {q.offset};
    let part=data.drop(start).take(t.read);
    if t.zeros==0 {return Ok(part);}
    let suffix:Buffer<f32>=buffer_fill(t.zeros,0.0);
    return Ok(part.concat(suffix.freeze()));
}

// KIT.rendering.splats.upload. A native texture has the same row layout
// as the source. Only a full-width rectangle spans multiple rows, so
// each write is contiguous even for non-power-of-two row widths.
record Submission {texture:Buffer<f32>,writes:List<Transfer>,error:String,}
fn rejected(texture:Buffer<f32>,error:String)->Submission {
    return Submission{texture:texture,writes:[],error:error};
}
fn submit(texture:Buffer<f32>,data:List<f32>,writes:List<Transfer>)->Submission {
    var out:Buffer<f32>=texture;
    for t in writes {
        let at=t.rect.offset;
        out=repeat_until(t.read,out,fn(b)=>false,fn(i)=>fn(b)=>b.set(at+i,data.at_or(at+i,0.0)));
        out=repeat_until(t.zeros,out,fn(b)=>false,fn(i)=>fn(b)=>b.set(at+t.read+i,0.0));
    }
    return Submission{texture:out,writes:writes,error:""};
}
pub fn upload(texture:Buffer<f32>,data:List<f32>,first:u32,last:u32,rowWidth:u32)->Submission {
    let plan=splats.upload(length(data),first,last,rowWidth);
    if !plan.valid {return rejected(texture,"Invalid splat texture range");}
    if first<last && last>wrapping_shr(texture.len(),4) {
        return rejected(texture,"Splat destination too small");
    }
    let words=length(data);
    return submit(texture,data,plan.rectangles.map(fn(q)=>transfer(q,words)));
}
pub fn upload512(texture:Buffer<f32>,data:List<f32>,first:u32,last:u32)->Submission {
    return upload(texture,data,first,last,512);
}

// Execute a full, dirty or owned-row plan in the standard 512-slot
// layout. Validate the entire list before touching resident data. An
// outdated plan must not partially update a neighboring actor or leave
// old data in the padded suffix.
pub fn submitPlan(texture:Buffer<f32>,data:List<f32>,writes:List<Transfer>)->Submission {
    let limit=texture.len();
    let words=length(data);
    var valid:Bool=(words&15)==0;
    for t in writes {
        let q=t.rect;
        valid=valid && validRectangle(q) && transfer(q,words)==t &&
            q.offset<=limit && q.width*q.height*4<=limit-q.offset;
    }
    if !valid {return rejected(texture,"Invalid splat upload plan");}
    return submit(texture,data,writes);
}
fn append(out:Buffer<Transfer>,l:Layout,first:u32,last:u32)->Buffer<Transfer> {
    let rects=splats.upload512(l.rows*8192,first,last);
    var result:Buffer<Transfer>=out;
    for rect in rects.rectangles {result=result.push(transfer(rect,l.words));}
    return result;
}
// The original call to KIT.rendering.splats.upload uses exact half-open
// actor spans. Do not expand across another actor, even for hidden dabs.
pub fn exact(l:Layout,spans:List<budget.Span>)->Result<List<Transfer>,String> {
    var out:Buffer<Transfer>=Buffer.empty();
    var ok:Bool=true;
    for span in spans {
        ok=ok && span.start<=span.end && span.end<=l.capacity && span.end<=wrapping_shr(l.words,4);
        if ok {out=append(out,l,span.start,span.end);}
    }
    if !ok {return Err("Invalid splat texture range");}
    return Ok(out.freeze());
}
// Dirty rows from deform_splats and other animators use FrameBudget's
// permitted gap. A consumer can acknowledge each successful run with
// RenderBudget.uploaded; planning alone never consumes dirty markers.
pub fn stage(l:Layout,dirty:List<u32>,gap:u32)->Result<List<Transfer>,String> {
    if length(dirty)>l.rows {return Err("Dirty row outside splat texture");}
    var out:Buffer<Transfer>=Buffer.empty();
    for span in budget.uploadRows(dirty,gap) {
        out=append(out,l,span.start*512,span.end*512);
    }
    return Ok(out.freeze());
}

record Resident {live:List<u32>,}
record Plan {allocate:Bool,writes:List<Transfer>,next:Resident,}
// A replacement world always resets residency, even at the same height.
pub fn full(l:Layout)->Plan {
    let writes=append(Buffer.empty(),l,0,l.rows*512);
    let live:Buffer<u32>=buffer_fill(l.rows,1);
    return Plan{allocate:true,writes:writes.freeze(),next:Resident{live:live.freeze()}};
}

// GameplayEffectPages supplies a sorted pair of half-open slot ranges.
// A shared boundary row must neither test nor overwrite the owned slots.
fn ownedRanges(l:Layout,owned:List<budget.Span>)->Bool {
    var start:u32=0;
    var ok:Bool=true;
    for s in owned {
        ok=ok && start<=s.start && s.start<=s.end && s.end<=l.capacity;
        start=s.end;
    }
    return ok;
}
fn primary(first:u32,last:u32,owned:List<budget.Span>)->List<budget.Span> {
    var parts:Buffer<budget.Span>=Buffer.empty();
    var cursor:u32=first;
    for s in owned {
        if s.start<last && s.end>cursor && s.start<s.end {
            if cursor<s.start {parts=parts.push(budget.Span{start:cursor,end:s.start});}
            cursor=s.end;
        }
    }
    if cursor<last {parts=parts.push(budget.Span{start:cursor,end:last});}
    return parts.freeze();
}
fn primaryWrites(l:Layout,dirty:List<u32>,owned:List<budget.Span>)->List<Transfer> {
    var out:Buffer<Transfer>=Buffer.empty();
    for run in budget.uploadRows(dirty,0) {
        for span in primary(512*run.start,512*run.end,owned) {
            out=append(out,l,span.start,span.end);
        }
    }
    return out.freeze();
}
// app.js streamRowNeedsUpload. The list of dirty rows is already
// filtered by the caller for any independently submitted actor pose.
// Install next only after all writes succeed.
pub fn stream(l:Layout,data:Buffer<f32>,before:Resident,dirty:List<u32>,owned:List<budget.Span>)->Result<Plan,String> {
    if l.words!=data.len() || length(dirty)>l.rows || !ownedRanges(l,owned) {
        return Err("Invalid splat stream update");
    }
    if length(before.live)!=l.rows {return Ok(full(l));}
    var live:Buffer<u32>=buffer(before.live);
    var selected:Buffer<u32>=buffer_fill(l.rows,0);
    var row:u32=0;
    for flag in dirty {
        if flag!=0 {
            let parts=primary(512*row,512*row+512,owned);
            var shown:Bool=false;
            for span in parts {
                var j:u32=span.start*16;
                while !shown && j<span.end*16 && j<l.words limit 512 {
                    shown=data.at_or(j+3,0.0)>0.0 && data.at_or(j+1,0.0)>= -30.0;
                    j=j+16;
                }
            }
            if length(parts)>0 {
                if shown || live.at_or(row,0)!=0 {selected=selected.set(row,1);}
                live=live.set(row,if shown {1} else {0});
            }
        }
        row=row+1;
    }
    let writes=primaryWrites(l,selected.freeze(),owned);
    return Ok(Plan{allocate:false,writes:writes,next:Resident{live:live.freeze()}});
}

// Slate editor/plumage.js decode + reserve.use. Sheet IDs identify
// immutable source art, including its opacity setting. Share the decoded
// rows between bands. Palette indices only change in the resident copy.
record Sheet {id:String,count:u32,data:List<f32>,}
record Band {start:u32,capacity:u32,joint:u32,sheet:String,count:u32,}
record Placement {
    data:Buffer<f32>,band:Band,error:String,
    spans:List<budget.Span>,writes:List<Transfer>,rows:List<Transfer>,
}
pub fn decodeSheet(id:String,bytes:List<u32>,expected:u32,strength:f64)->Result<Sheet,String> {
    if id==""||!is_finite(strength)||strength<0f64 {return Err("Invalid splat sheet");}
    let sheet=codec.decodeLimited(bytes,4000000,Some(expected))?;
    if strength==1f64 {return Ok(Sheet{id:id,count:sheet.count,data:sheet.data});}
    let data=sheet.data.map_indexed(fn(i)=>fn(v)=>if (i&15)==3 {f32_from_f64(f64_from_f32(v)*strength)} else {v});
    return Ok(Sheet{id:id,count:sheet.count,data:data});
}
pub fn reserve(start:u32,capacity:u32,joint:u32)->Band {
    return Band{start:start,capacity:capacity,joint:joint,sheet:"",count:0};
}
fn unchanged(data:Buffer<f32>,b:Band,error:String)->Placement {
    return Placement{data:data,band:b,error:error,spans:[],writes:[],rows:[]};
}
// The campaign accumulates dirty spans. The editor writes complete
// covered rows from the updated store. A direct actor upload instead
// uses writes, preserving neighboring slots in the same texture row.
pub fn placeSheet(data:Buffer<f32>,b:Band,s:Sheet)->Placement {
    let words=data.len();
    let slots=wrapping_shr(words,4);
    if (words&15)!=0||slots>268434944||b.start>slots||b.capacity>slots-b.start||
        s.id==""||s.count>b.capacity||length(s.data)!=s.count*16 {
        return unchanged(data,b,"Invalid splat band or sheet size");
    }
    if b.sheet==s.id {return unchanged(data,b,"");}
    let next=Band{..b,sheet:s.id,count:s.count};
    if s.count==0 {return unchanged(data,next,"");}
    var store:Buffer<f32>=data;
    var i:u32=b.start*16;
    let joint=f64_from_u32(b.joint);
    for value in s.data {
        let lane=i&15;
        let v=if lane==12||lane==13 {f32_from_f64(f64_from_f32(value)+joint)} else {value};
        store=store.set(i,v);
        i=i+1;
    }
    let l=Layout{count:slots,capacity:slots,rows:wrapping_shr(slots+511,9),words:words};
    let span=budget.Span{start:b.start,end:b.start+s.count};
    let writes=append(Buffer.empty(),l,span.start,span.end);
    let rows=append(Buffer.empty(),l,span.start&0xfffffe00,(span.end+511)&0xfffffe00);
    return Placement{data:store,band:next,error:"",spans:[span],writes:writes.freeze(),rows:rows.freeze()};
}
// Visibility and frost change the prefix only. A thaw reuses the exact
// pre-frost order without another decode or texture upload.
pub fn drawEnd(b:Band,distance:f64,frost:f64)->u32 {
    let level=r.sat((24f64-distance)/18f64);
    let visible=f64_from_u32(b.count)*(1f64-0.946f64*r.sat(frost))*level*level*(3f64-2f64*level);
    return b.start+u32_from_f64(floor(visible+0.5f64)).fold(fn(n)=>n,fn(e)=>0);
}

// Assign a fixed upload to independent visible spans. Satisfy short
// requests first and split remaining slots evenly in original draw order.
// No summed capacity is needed, even when the requests exceed u32.
pub fn shares(requests:List<u32>,capacity:u32)->List<u32> {
    var room:u32=capacity;
    var left:u32=length(requests);
    var capped:Bool=false;
    for n in requests.sort() {
        if !capped && n<=quot_or(room,left,0) {
            room=room-n;
            left=left-1;
        } else {capped=true;}
    }
    if !capped {return requests;}
    let base=quot_or(room,left,0);
    let small=left-rem_or(room,left,0);
    var index:u32=0;
    var out:Buffer<u32>=Buffer.empty();
    for n in requests {
        if n<=base {out=out.push(n);} else {
            out=out.push(if index<small {base} else {base+1});
            index=index+1;
        }
    }
    return out.freeze();
}
