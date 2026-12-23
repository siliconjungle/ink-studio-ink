module StudioLensRaster;
import "js_number.ink" as n;
import "rig.ink" as r;

pub fn pack(mode:u32,data:List<f64>,channels:u32,likelihood:List<f64>,validity:List<f64>,threshold:f64)->List<f64> {
    var result:Buffer<f64>=Buffer.empty();
    var p:u32=0;
    for item in buffer_fill(quot_or(length(data),channels,0),0).freeze() {
        let i=p*channels;
        let x=data.at_or(i,0f64);
        let y=data.at_or(i+1,0f64);
        let z=if channels==3 {data.at_or(i+2,0f64)} else {1f64};
        let texel=if mode==0 {motion(x,y,likelihood.at_or(p,1f64),validity.at_or(p,1f64),threshold)}
            else {if mode==1 {[x,y,z,0f64]} else {indexed(x,y,channels)}};
        for value in texel {result=result.push(value);}
        p=p+1;
    }
    return result.freeze();
}
fn motion(x:f64,y:f64,strength:f64,valid:f64,threshold:f64)->List<f64> {
    if strength<threshold || valid==0f64 {return [0f64,0f64,0f64,0f64];}
    return [x,y,strength,1f64];
}
fn indexed(x:f64,y:f64,channels:u32)->List<f64> {
    let a=if channels==2 {y} else {255f64};
    return [r.max(0f64,x),0f64,0f64,if x<0f64 {0f64} else {a}];
}
record Change {row:f64,offset:List<f64>,scale:List<f64>,bank:f64,}
fn update(prev:Change,row:Change)->Change {
    let changed=length(row.scale)>0;
    return Change {row:if changed {row.row} else {prev.row},
        offset:if length(row.offset)>0 {row.offset} else {prev.offset},
        scale:if changed {row.scale} else {prev.scale},bank:r.max(0f64,row.bank)};
}
fn fields(state:Change)->List<f64> {
    return [state.offset.at_or(0,0f64),state.offset.at_or(1,0f64),state.scale.at_or(0,1f64),
        state.scale.at_or(1,1f64),state.row,state.bank,0f64,0f64];
}
pub fn registers(changes:List<Change>,height:u32)->List<f64> {
    let empty=Change {row:-1f64,offset:[],scale:[],bank:0f64};
    var out:Buffer<f64>=Buffer.empty();
    var state:Change=Change {row:0f64,offset:[],scale:[],bank:0f64};
    var next:u32=0;
    var y:f64=0f64;
    for tick in buffer_fill(height,0).freeze() {
        let row=changes.at_or(next,empty);
        if row.row==y {next=next+1;state=update(state,row);}
        for field in fields(state) {out=out.push(field);}
        y=y+1f64;
    }
    return out.freeze();
}
pub fn cycle(indices:List<u32>,period:f64,direction:f64,phase:f64,time:f64)->List<u32> {
    let count=f64_from_u32(length(indices));
    let t=n.remainder(time,period)/period+phase;
    let step=floor((t-floor(t))*count+8.881784197001252e-16f64*count);
    let offset=n.uint32(count+direction*step);
    return indices.map_indexed(fn(i)=>fn(x)=>indices.at_or(rem_or(i+offset,length(indices),0),0));
}
pub fn cue(times:List<f64>,time:f64)->u32 {
    var stop:Bool=false;
    var selected:u32=0;
    for t in times {
        if time<t {stop=true;}
        if !stop {selected=selected+1;}
    }
    return selected;
}
pub fn project(matrix:r.Matrix,offset:r.Point,p:r.Point,w:f64,h:f64,tangent:f64,aspect:f64,near:f64,far:f64,ortho:Bool)->List<f64> {
    let v=r.add(r.apply(matrix,p),offset);
    let depth= -v.z;
    if !(depth>=near && depth<=far) {return [];}
    let scale=h/(2f64*tangent)/(if ortho {1f64} else {depth});
    return [w*0.5f64+v.x*scale*(w/(h*aspect)),h*0.5f64-v.y*scale];
}
pub fn place(center:List<f64>,offset:List<f64>,size:List<f64>,linear:Bool)->List<f64> {
    let origin=center.map_indexed(fn(i)=>fn(x)=>x+offset.at_or(i,0f64)-size.at_or(i,0f64)/2f64);
    return [if linear {origin.at_or(0,0f64)} else {n.round(origin.at_or(0,0f64))},
        if linear {origin.at_or(1,0f64)} else {n.round(origin.at_or(1,0f64))},size.at_or(0,0f64),size.at_or(1,0f64)];
}
pub fn line(pin:List<f64>,dest:List<f64>,linear:Bool)->List<f64> {
    let edge=pin.map_indexed(fn(i)=>fn(x)=>r.max(dest.at_or(i,0f64),r.min(x,dest.at_or(i,0f64)+dest.at_or(i+2,0f64))));
    let coords=[pin.at_or(0,0f64),pin.at_or(1,0f64),edge.at_or(0,0f64),edge.at_or(1,0f64)];
    return coords.map(fn(x)=>if linear {x} else {floor(x)+0.5f64});
}
pub fn leader(line:List<f64>,width:f64)->f64 {
    return if line.at_or(0,0f64)!=line.at_or(2,0f64) || line.at_or(1,0f64)!=line.at_or(3,0f64) {width} else {0f64};
}
