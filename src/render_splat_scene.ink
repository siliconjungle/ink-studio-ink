module Studio.RenderSplatScene;

import "render_splat_settings.ink" as settings;
import "render_splat_fields.ink" as fields;
import "render_airflow.ink" as air;
import "splats_frames.ink" as world;

// cli/render.js keeps the posed world first and appends compiled fields.
// Source IDs are caller-owned identities, not hashes of field contents.
// Replacing the source object must invalidate motion even at the same time.
record Sources {field:u64,emitter:u64,}
record Program {fields:Option<settings.Plan>,wind:air.Field,sources:Sources,}
record Reference {baseCount:u32,sources:Sources,ids:Option<List<f64>>,}
record Output {scene:world.World,reference:Reference,}
pub fn prepare(authored:settings.Source,override:settings.Source,wind:air.Field,sources:Sources)->Result<Program,String> {
    let plan=settings.settings(authored,override)?;
    let field=air.field(wind)?;
    return Ok(Program{fields:plan,wind:field,sources:sources});
}
fn breeze(wind:air.Field,q:fields.Travel)->fields.Wind {
    let v=air.travel(q.position,q.birth,q.time,fn(site)=>air.open(wind,site.time,air.source()));
    return v.fold(fn(d)=>fields.Wind{dx:d.x,dz:d.z},fn(e)=>fields.still());
}
fn storage(scene:world.World,n:u32,tracking:Bool)->fields.Frame {
    let zero:f32=0.0;
    let data=scene.data.concat(buffer_fill(n*16,zero).freeze());
    let total=wrapping_shr(length(data),4);
    let ids:Option<List<f64>>=if tracking {Some(buffer_fill(total,0f64).freeze())} else {None};
    return fields.Frame{data:data,birthIds:ids};
}
fn populate(program:Program,p:settings.Plan,time:f64,first:u32,rows:fields.Frame)->Result<fields.Frame,String> {
    return fields.write(p,first,time,rows,fn(q)=>breeze(program.wind,q));
}
// The extra rows have world-space covariance. Do not extend bone weights,
// material membership or rest-space source buffers over them.
pub fn render(program:Program,base:world.World,time:f64,tracking:Bool)->Result<Output,String> {
    if (length(base.data)&15)!=0 {return Err("Expected packed world splats");}
    let n=wrapping_shr(length(base.data),4);
    let ref=Reference{baseCount:n,sources:program.sources,ids:None};
    let p=program.fields.fold(fn(plan)=>plan,fn(e)=>settings.Plan{fields:[],count:0});
    if p.count==0 {return Ok(Output{scene:base,reference:ref});}
    if p.count>16384 || n>268435455-p.count {return Err("Splat scene size exceeds storage");}
    let out=populate(program,p,time,n,storage(base,p.count,tracking))?;
    return Ok(Output{scene:world.World{..base,data:out.data},reference:Reference{..ref,ids:out.birthIds}});
}

// cli/art-passes.js uses one owner and center pair per motion sample.
// It rejects a recycled field slot even when both centers are finite.
record View {width:u32,height:u32,centers:List<f32>,reference:Reference,}
record Vector {dx:f32,dy:f32,valid:u32,}
fn serial(row:Reference,slot:u32)->f64 {
    let missing=f64_from_bits(9221120237041090560);
    return row.ids.fold(fn(ids)=>ids.at_or(slot,missing),fn(e)=>missing);
}
fn same(a:Reference,b:Reference,index:u32)->Bool {
    if index<a.baseCount || a.ids==None {return true;}
    let current=serial(a,index);
    return a.sources==b.sources && a.baseCount==b.baseCount && is_finite(current) && current==serial(b,index);
}
fn invalid()->Vector {return Vector{dx:0.0,dy:0.0,valid:0};}
pub fn motion(current:View,previous:View,owner:i32)->Vector {
    if owner<0 || current.width!=previous.width || current.height!=previous.height ||
        length(current.centers)!=length(previous.centers) {return invalid();}
    let id=u32_from_f64(f64_from_i32(owner)).fold(fn(i)=>i,fn(e)=>4294967295);
    if id>=wrapping_shr(length(current.centers),1) || !same(current.reference,previous.reference,id) {
        return invalid();
    }
    let i=id*2;
    let x=current.centers.at_or(i,0.0);
    let old=previous.centers.at_or(i,0.0);
    if !is_finite(f64_from_f32(x)) || !is_finite(f64_from_f32(old)) {return invalid();}
    let y=current.centers.at_or(i+1,0.0)-previous.centers.at_or(i+1,0.0);
    return Vector{dx:x-old,dy:y,valid:255};
}
pub fn pass(current:View,previous:View,owner:List<i32>)->Result<List<Vector>,String> {
    let w=current.width;
    let h=current.height;
    if w==0 || h==0 || f64_from_u32(w)*f64_from_u32(h)!=f64_from_u32(length(owner)) {
        return Err("Expected one splat owner per pixel");
    }
    var out:Buffer<Vector>=Buffer.empty();
    var i:u32=0;
    for slot in owner {
        let y=quot_or(i,w,0);
        let src=(h-1-y)*w+rem_or(i,w,0);
        out=out.push(motion(current,previous,owner.at_or(src,-1)));
        i=i+1;
    }
    return Ok(out.freeze());
}
