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
// Read through a buffer so fetching an individual tap never materializes
// the full source list. Odd extents retain the fractional area at each side.
fn coverage(width:u32,channels:u32,x:k.MipSpan,y:k.MipSpan)->List<k.TextureTap> {
    var taps:Buffer<k.TextureTap>=Buffer.empty();
    for j in k.seq(y.count) {
        let wy=k.mipWeight(y,y.start+j);
        for i in k.seq(x.count) {
            let index=((j+y.start)*width+x.start+i)*channels;
            let weight=k.mipWeight(x,x.start+i)*wy;
            taps=taps.push(k.TextureTap{index:index,weight:weight});
        }
    }
    return taps.freeze();
}
fn integrate(raw:List<f64>,width:u32,count:u32,straight:Bool,xs:List<k.MipSpan>,ys:List<k.MipSpan>)->List<f64> {
    let data=buffer(raw);
    let channels=k.seq(count);
    var values:Buffer<f64>=Buffer.empty();
    for y in ys {
        for x in xs {
            let taps=coverage(width,count,x,y);
            for c in channels {
                var sum:f64=0f64;
                for tap in taps {
                    let gain=if straight && c+1<count {tap.weight*data.at_or(tap.index+count-1,0f64)} else {tap.weight};
                    sum=sum+gain*data.at_or(tap.index+c,0f64);
                }
                values=values.push(sum);
            }
        }
    }
    return values.freeze();
}
fn reduce(source:Level,size:k.MipSize)->Level {
    let width=source.width;
    let height=source.height;
    let xs=k.seq(size.width).map(fn(i)=>k.mipSpan(i,width,size.width));
    let ys=k.seq(size.height).map(fn(i)=>k.mipSpan(i,height,size.height));
    let values=integrate(source.data,width,source.channels,source.straight,xs,ys);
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
