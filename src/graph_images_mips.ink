module Studio.GraphImageMips;
import "graph_images.ink" as g;
import "portimages_core.ink" as k;

// Every generated level is area-weighted, linear and associated. Only the
// original level can still need multiplication by its stored coverage.
record Level {width:u32,height:u32,channels:u32,straight:Bool,data:List<f64>,}
fn level(w:u32,h:u32,channels:u32,straight:Bool,data:List<f64>)->Level {
    return Level{width:w,height:h,channels:channels,straight:straight,data:data};
}
fn empty()->Level {return level(0,0,0,false,[]);}
fn reduce(source:Level,size:k.MipSize)->Level {
    let grid=k.MipGrid{width:source.width,height:source.height,outWidth:size.width,outHeight:size.height,
        channels:source.channels,straight:source.straight};
    let values=k.mipBatch(source.data,grid,0,size.height,0);
    return level(size.width,size.height,source.channels,false,values);
}
fn build(source:Level,sizes:List<k.MipSize>)->List<Level> {
    var levels:Buffer<Level>=Buffer.empty();
    var prev:Level=source;
    for size in sizes {
        prev=reduce(prev,size);
        levels=levels.push(prev);
    }
    return levels.freeze();
}
fn fits(used:u32,bytes:u32)->Bool {
    let limit:u32=192*1024*1024;
    return used<=limit && bytes<=limit-used;
}
fn bytes(sizes:List<k.MipSize>,channels:u32)->u32 {
    var count:u32=0;
    for s in sizes {count=count+s.width*s.height*channels*8;}
    return count;
}
fn schedule(r:g.Raster,count:u32,index:u32)->List<k.MipSize> {
    return k.mipSchedule(r.width,r.height,count+1,index);
}
