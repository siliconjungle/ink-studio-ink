module Studio.RenderBudget;

import "rig.ink" as r;
import "js_number.ink" as js;
import "js_math.ink" as real;
import "geometry_math.ink" as math;
import "render_shadow_volume.ink" as volume;

record Span {start:u32,end:u32,}
record Group {box:volume.Box,radius:f64,}
record Plane {axis:r.Point,offset:f64,normal:f64,}

// FrameBudget.artScale
pub fn artScale(width:u32,height:u32,preferred:f64,budget:Option<f64>,limit:f64)->Result<f64,String> {
    return artScaleCss(f64_from_u32(width),f64_from_u32(height),preferred,budget,limit);
}
// Split panes and aspect-constrained CSS sizes may be fractional.
pub fn artScaleCss(width:f64,height:f64,preferred:f64,budget:Option<f64>,limit:f64)->Result<f64,String> {
    if budget==None {return Ok(preferred);}
    let pixels=budget.fold(fn(v)=>v,fn(unit)=>0f64);
    if !is_finite(pixels) || pixels<=0f64 {return Err("Pixel budget must be a positive number");}
    let required=ceil(sqrt(width*height/pixels));
    return Ok(real.min(limit,real.max(preferred,required)));
}

// FrameBudget.uploadRows
pub fn uploadRows(rows:List<u32>,gap:u32)->List<Span> {
    var spans:Buffer<Span>=Buffer.empty();
    var i:u32=0;
    var first:u32=0;
    var end:u32=0;
    for flag in rows {
        if flag!=0 {
            if end==0 || i-end>gap {
                if end>0 {spans=spans.push(Span{start:first,end:end});}
                first=i;
            }
            end=i+1;
        }
        i=i+1;
    }
    if end>0 {spans=spans.push(Span{start:first,end:end});}
    return spans.freeze();
}

// Only clear a run after its upload succeeds. If a later submission
// fails the caller still owns every unacknowledged dirty row.
pub fn uploaded(rows:List<u32>,span:Span)->List<u32> {
    if span.end>length(rows) || span.start>=span.end {return rows;}
    let clean:Buffer<u32>=buffer_fill(span.end-span.start,0);
    return rows.take(span.start).concat(clean.freeze()).concat(rows.drop(span.end));
}

// A consumer reports the first exception as Some(message). Finish the
// successful prefix in one pass. The failed range and later rows are
// returned intact so the next frame can retry them.
record Submission {rows:List<u32>,completed:List<Span>,error:Option<String>,}
pub fn submitRows(rows:List<u32>,gap:u32,send:fn(Span)->Option<String>)->Submission {
    let runs=uploadRows(rows,gap);
    var done:u32=0;
    var end:u32=0;
    var error:Option<String>=None;
    for run in runs {
        if error==None {
            error=send(run);
            if error==None {done=done+1;end=run.end;}
        }
    }
    return Submission{rows:uploaded(rows,Span{start:0,end:end}),completed:runs.take(done),error:error};
}

// Read directly from either packed Float32 world.data or a numeric
// list. Compute the box and covariance radius in one pass per group.
record Source {wide:List<f64>,packed:List<f32>,}
fn read(rows:Source,i:u32)->f64 {
    return if length(rows.packed)==0 {rows.wide.at_or(i,0f64)} else {f64_from_f32(rows.packed.at_or(i,0.0))};
}
record Bounds {lo:r.Point,hi:r.Point,trace:f64,moving:Bool,}
fn extend(b:Bounds,rows:Source,i:u32,checkKind:Bool)->Bounds {
    let offset=i*16;
    if checkKind {
        let kind=js.uint32(js.round(read(rows,offset+11)))&15;
        if kind!=0 && kind!=1 && kind!=4 && kind!=7 {return Bounds{..b,moving:true};}
    }
    let x=read(rows,offset);
    let y=read(rows,offset+1);
    let z=read(rows,offset+2);
    let diagonal=read(rows,offset+4)+read(rows,offset+8)+read(rows,offset+10);
    return Bounds{lo:r.point(real.min(b.lo.x,x),real.min(b.lo.y,y),real.min(b.lo.z,z)),
        hi:r.point(real.max(b.hi.x,x),real.max(b.hi.y,y),real.max(b.hi.z,z)),
        trace:real.max(b.trace,diagonal),moving:false};
}
fn groupFrom(rows:Source,first:u32,n:u32,mobile:List<Span>,checkKind:Bool)->Group {
    let free=Group{box:volume.Box{valid:false,first:first,count:n,center:r.zero(),radius:r.zero()},radius:0f64};
    var fixed:Bool=n>0;
    for slot in mobile {
        if first<slot.end && first+n>slot.start {fixed=false;}
    }
    if !fixed {return free;}
    let q=r.point(read(rows,first*16),read(rows,first*16+1),read(rows,first*16+2));
    let initial=Bounds{lo:q,hi:q,trace:0f64,moving:false};
    let b=repeat_until(n,initial,fn(v)=>v.moving,fn(j)=>fn(v)=>extend(v,rows,first+j,checkKind));
    if b.moving {return free;}
    let box=volume.Box{valid:true,first:first,count:n,center:r.scale(r.add(b.lo,b.hi),0.5f64),
        radius:r.scale(r.sub(b.hi,b.lo),0.5f64)};
    return Group{box:box,radius:3f64*sqrt(b.trace)};
}
fn groupsFrom(rows:Source,words:u32,n:u32,mobile:List<Span>,size:u32)->Result<List<Group>,String> {
    if size==0 || n>wrapping_shr(words,4) {return Err("Expected a positive group size and a splat count within the data");}
    let blocks=math.unsigned(ceil(f64_from_u32(n)/f64_from_u32(size)));
    let empty:Buffer<Group>=Buffer.empty();
    let result=repeat_until(blocks,empty,fn(out)=>false,fn(k)=>fn(out)=>
        out.push(groupFrom(rows,k*size,choose(n-k*size<size,n-k*size,size),mobile,true)));
    return Ok(result.freeze());
}
pub fn staticGroups(rows:List<f64>,n:u32,mobile:List<Span>,size:u32)->Result<List<Group>,String> {
    return groupsFrom(Source{wide:rows,packed:[]},length(rows),n,mobile,size);
}
pub fn staticGroupsPacked(rows:List<f32>,n:u32,mobile:List<Span>,size:u32)->Result<List<Group>,String> {
    return groupsFrom(Source{wide:[],packed:rows},length(rows),n,mobile,size);
}

fn column(clip:List<f64>,i:u32,axis:u32,sign:f64,inset:f64)->f64 {
    return inset*clip.at_or(i+3,0f64)+sign*clip.at_or(i+axis,0f64);
}
fn side(clip:List<f64>,axis:u32,sign:f64,inset:f64)->Plane {
    let v=r.point(column(clip,0,axis,sign,inset),column(clip,4,axis,sign,inset),column(clip,8,axis,sign,inset));
    return Plane{axis:v,offset:column(clip,12,axis,sign,inset),normal:real.hypot_all([v.x,v.y,v.z])};
}
fn inside(item:Group,sides:List<Plane>,scale:f64,padding:f64)->Bool {
    if !item.box.valid {return true;}
    let margin=item.radius*scale+padding;
    let half=item.box.radius;
    var kept:Bool=true;
    for plane in sides {
        let axis=plane.axis;
        let support=math.abs(axis.x)*half.x+math.abs(axis.y)*half.y+math.abs(axis.z)*half.z;
        if r.dot(axis,item.box.center)+plane.offset+support+margin*plane.normal<0f64 {kept=false;}
    }
    return kept;
}

// FrameBudget.visibleIndices
pub fn visibleIndices(groups:List<Group>,clip:List<f64>,scale:f64,inset:f64,padding:f64)->Result<List<u32>,String> {
    if length(clip)!=16 {return Err("Expected a column-major clip matrix");}
    let sides=[side(clip,0,-1f64,inset),side(clip,0,1f64,inset),side(clip,1,-1f64,inset),side(clip,1,1f64,inset)];
    var out:Buffer<u32>=Buffer.empty();
    for item in groups {
        if inside(item,sides,scale,padding) {
            let begin=item.box.first;
            out=repeat_until(item.box.count,out,fn(items)=>false,fn(j)=>fn(items)=>items.push(begin+j));
        }
    }
    return Ok(out.freeze());
}

// Caller-owned output retains its tail, as in an Int32Array used by
// several views. Count is the submitted length even if storage is short.
record Selection {indices:List<u32>,count:u32,}
pub fn visibleInto(groups:List<Group>,clip:List<f64>,output:List<u32>,scale:f64,inset:f64,padding:f64)->Result<Selection,String> {
    let ids=visibleIndices(groups,clip,scale,inset,padding)?;
    let written=ids.take(length(output)).concat(output.drop(length(ids)));
    return Ok(Selection{indices:written,count:length(ids)});
}

// app.mul4 accumulates in Number and stores only the final product
// in a Float32Array. The clip matrix is column-major.
pub fn cameraClip(projection:List<f32>,view:List<f32>)->Result<List<f64>,String> {
    if length(projection)!=16 || length(view)!=16 {return Err("Expected two 4x4 matrices");}
    var words:Buffer<f64>=Buffer.empty();
    for col in 0..4 {
        for row in 0..4 {
            var value:f64=0f64;
            for k in 0..4 {
                value=value+f64_from_f32(projection.at_or(4*k+row,0.0))*f64_from_f32(view.at_or(4*col+k,0.0));
            }
            words=words.push(real.fround(value));
        }
    }
    return Ok(words.freeze());
}

// The mesh counterpart of visibleIndices. One pose may own several
// contiguous draw blocks. Compact only the (pose, block, view) directory,
// preserving input order even for eyes with disjoint visibility. Each
// halfword holds a 12-bit pose address, two block bits and two view bits.
record ViewGroup {offset:u32,blocks:u32,mask:u32,}
record Directory {count:u32,words:Buffer<u32>,pending:u32,}
fn pushView(d:Directory,id:u32)->Directory {
    if (d.count & 1)==0 {return Directory{count:d.count+1,words:d.words,pending:id};}
    let pair=d.pending | wrapping_shl(id,16);
    return Directory{count:d.count+1,words:d.words.push(pair),pending:0};
}
fn addBlock(d:Directory,base:u32,mask:u32)->Directory {
    var next:Directory=d;
    for eye in 0..4 {
        if (mask & wrapping_shl(1,eye))!=0 {next=pushView(next,base+eye);}
    }
    return next;
}
// First word drives an instanced draw. The second is the directory
// start in words. Return None before any write to the immutable atlas
// if a packet would exceed the reserved prefix or the source budget.
pub fn packedViews(rows:List<u32>,groups:List<ViewGroup>,limit:u32)->Option<List<u32>> {
    let start=2+length(rows);
    if start>limit || start<=4 {return None;}
    var d:Directory=Directory{count:0,words:Buffer.empty(),pending:0};
    var valid:Bool=true;
    for g in groups {
        if g.offset>=length(rows) || g.offset>4093 || g.blocks>4 || g.mask>15 {valid=false;}
        if valid {
            for block in 0..4 {
                if block<g.blocks {d=addBlock(d,16*(2+g.offset)+4*block,g.mask);}
            }
        }
    }
    if !valid || start+wrapping_shr(d.count+1,1)>limit {return None;}
    let words=if (d.count & 1)!=0 {d.words.push(d.pending)} else {d.words};
    return Some([d.count,start].concat(rows).concat(words.freeze()));
}

graphics {
    fn viewGroupEntry(pair:u32,job:u32)->u32 {
        return (pair>>(16u*(job&1u)))&65535u;
    }
}
