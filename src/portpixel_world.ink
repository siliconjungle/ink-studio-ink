module StudioRasterWorld;
import "js_number.ink" as n;
record Material { type:String,pattern:String,space:String,scale:f64,strength:f64,stage:String,ink:Bool, }
pub fn material(space:String,scale:f64,strength:f64,stage:String,ink:Bool)->Material {
    return Material{type:"projected",pattern:"raster",space:space,scale:scale,strength:strength,stage:stage,ink:ink};
}
pub fn atlas(data:List<u32>,threshold:u32)->List<i32> {
    var out:Buffer<i32>=Buffer.empty();
    var i:u32=0;
    for v in data {
        if rem_or(i,4,0)==3 {
            let rgb=data.at_or(i-3,0)*65536+data.at_or(i-2,0)*256+data.at_or(i-1,0);
            out=out.push(if v<threshold { -1 } else { n.int32(f64_from_u32(rgb)) });
        }
        i=i+1;
    }
    return out.freeze();
}
