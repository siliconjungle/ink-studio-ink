module Studio.RenderBudget;

import "rig.ink" as r;
import "geometry_math.ink" as math;
import "render_shadow_volume.ink" as volume;

record Span {start:u32,end:u32,}
record Group {box:volume.Box,radius:f64,}
record Plane {axis:r.Point,offset:f64,normal:f64,}

// FrameBudget.artScale
pub fn artScale(width:u32,height:u32,preferred:f64,budget:Option<f64>,limit:f64)->Result<f64,String> {
    if budget==None {return Ok(preferred);}
    let pixels=budget.fold(fn(v)=>v,fn(unit)=>0f64);
    if !is_finite(pixels) || pixels<=0f64 {return Err("Pixel budget must be a positive number");}
    let required=ceil(sqrt(f64_from_u32(width)*f64_from_u32(height)/pixels));
    return Ok(r.min(limit,r.max(preferred,required)));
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

// Splat fields 4, 8 and 10 are the diagonal of the covariance
// matrix. Three times the square root of its trace encloses the dab.
fn spread(rows:List<f64>,i:u32,prior:f64)->f64 {
    let offset=i*16;
    let raw=rows.at_or(offset+11,0f64);
    let diagonal=rows.at_or(offset+4,0f64)+rows.at_or(offset+8,0f64)+rows.at_or(offset+10,0f64);
    if !is_finite(raw) || !is_finite(diagonal) {return -1f64;}
    let rounded=floor(raw+0.5f64);
    let tag=rounded-16f64*floor(rounded/16f64);
    if tag!=0f64 && tag!=1f64 && tag!=4f64 && tag!=7f64 {return -1f64;}
    return r.max(prior,diagonal);
}
fn group(rows:List<f64>,first:u32,n:u32,mobile:List<Span>)->Group {
    let free=Group{box:volume.Box{valid:false,first:first,count:n,center:r.zero(),radius:r.zero()},radius:0f64};
    var fixed:Bool=true;
    for slot in mobile {
        if first<slot.end && first+n>slot.start {fixed=false;}
    }
    if !fixed {return free;}
    let trace=repeat_until(n,0f64,fn(x)=>x<0f64,fn(j)=>fn(x)=>spread(rows,first+j,x));
    if trace<0f64 {return free;}
    let box=volume.envelope(rows,first*16,(first+n)*16,16,first,n,0f64);
    return Group{box:box,radius:3f64*sqrt(trace)};
}

// FrameBudget.staticGroups
pub fn staticGroups(rows:List<f64>,n:u32,mobile:List<Span>,size:u32)->Result<List<Group>,String> {
    if size==0 || n>wrapping_shr(length(rows),4) {return Err("Expected a positive group size and a splat count within the data");}
    let blocks=math.unsigned(ceil(f64_from_u32(n)/f64_from_u32(size)));
    let empty:Buffer<Group>=Buffer.empty();
    let result=repeat_until(blocks,empty,fn(out)=>false,fn(k)=>fn(out)=>
        out.push(group(rows,k*size,choose(n-k*size<size,n-k*size,size),mobile)));
    return Ok(result.freeze());
}

fn column(clip:List<f64>,i:u32,axis:u32,sign:f64,inset:f64)->f64 {
    return inset*clip.at_or(i+3,0f64)+sign*clip.at_or(i+axis,0f64);
}
fn side(clip:List<f64>,axis:u32,sign:f64,inset:f64)->Plane {
    let v=r.point(column(clip,0,axis,sign,inset),column(clip,4,axis,sign,inset),column(clip,8,axis,sign,inset));
    return Plane{axis:v,offset:column(clip,12,axis,sign,inset),normal:math.len(v)};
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
