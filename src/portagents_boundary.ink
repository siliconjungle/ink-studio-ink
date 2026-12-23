module StudioOutputBoundary;
import "portagents_contract.ink" as c;

record Pointer {valid:Bool,parts:List<List<u32>>,}
pub fn pointer(units:List<u32>)->Pointer {
    var parts:Buffer<List<u32>>=Buffer.empty();
    var part:Buffer<u32>=Buffer.empty();
    var valid:Bool=units.at_or(0,0)==47;
    var escape:Bool=false;
    var first:Bool=true;
    for code in units {
        if !first {
            if escape {
                valid=valid&&(code==48||code==49);
                part=part.push(if code==48 {126} else {47});
                escape=false;
            } else {
                if code==47 {
                    parts=parts.push(part.freeze());
                    part=Buffer.empty();
                } else {
                    if code==126 {escape=true;} else {part=part.push(code);}
                }
            }
        }
        first=false;
    }
    return Pointer{valid:valid&&!escape,parts:parts.push(part.freeze()).freeze()};
}
pub fn safe(name:String)->Bool {
    return name!=""&&name!="constructor"&&name!="__proto__"&&name!="prototype";
}
pub fn grid(shape:List<f64>,spacing:List<f64>,count:f64,samples:f64)->Bool {
    var valid:Bool=length(shape)>=1&&length(shape)<=3&&length(shape)==length(spacing)&&c.integer(count,1f64,4f64);
    var size:f64=count;
    for dimension in shape {
        valid=valid&&c.integer(dimension,1f64,2097152f64);
        size=size*dimension;
    }
    for step in spacing {valid=valid&&step>0f64&&is_finite(step);}
    return valid&&samples==size&&size<=2097152f64;
}
pub fn raster(w:f64,h:f64,channels:f64,size:f64)->Bool {
    return c.integer(w,1f64,9007199254740991f64)&&c.integer(h,1f64,9007199254740991f64)&&
        w*h<=9007199254740991f64&&c.integer(channels,1f64,4f64)&&size==w*h*channels;
}
pub fn trace(rate:f64,start:f64,frames:f64,channels:f64)->Bool {
    return c.integer(rate,1f64,192000f64)&&c.integer(start,0f64,9007199254740991f64)&&
        c.integer(frames,0f64,8000000f64)&&start+frames<=9007199254740991f64&&
        channels>=1f64&&channels<=64f64&&frames*channels<=8000000f64;
}
pub fn audio(rate:f64,channels:f64,size:f64)->Bool {
    return c.integer(rate,1f64,9007199254740991f64)&&c.integer(channels,1f64,9007199254740991f64)&&
        size<=32000000f64&&floor(size/channels)*channels==size;
}
pub fn points(count:f64,size:f64)->Bool {return c.integer(count,0f64,250000f64)&&size==count*3f64;}
record Plane {axes:List<u32>,width:u32,height:u32,channels:u32,offset:u32,column:u32,row:u32,component:u32,contiguous:Bool,}
// A component equal to the input channel count denotes all channels.
pub fn plane(shape:List<u32>,count:u32,direction:u32,at:u32,component:u32)->Plane {
    let cut=length(shape)==3;
    let all=component==count;
    let u:u32=if cut&&direction==0 {1} else {0};
    let v:u32=if cut&&direction!=2 {2} else {1};
    let strides=[count,count*shape.at_or(0,1),count*shape.at_or(0,1)*shape.at_or(1,1)];
    let offset:u32=if cut {at*strides.at_or(direction,0)} else {0};
    return Plane{axes:if length(shape)==1 {[u]} else {[u,v]},width:shape.at_or(u,1),height:shape.at_or(v,1),
        channels:if all {count} else {1},offset:offset,column:strides.at_or(u,0),row:strides.at_or(v,0),
        component:if all {0} else {component},contiguous:(!cut||direction==2)&&(all||count==1)};
}
pub fn addresses(p:Plane,first:u32,count:u32)->List<u32> {
    return buffer_fill(count,0).freeze().map_indexed(fn(i)=>fn(unused)=>
        address(p,first+i));
}
fn address(p:Plane,i:u32)->u32 {
    let pixel=quot_or(i,p.channels,0);
    return p.offset+rem_or(pixel,p.width,0)*p.column+quot_or(pixel,p.width,0)*p.row+
        p.component+rem_or(i,p.channels,0);
}
