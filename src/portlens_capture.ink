module StudioLensCapture;
import "portcolor_raised.ink" as transfer;
import "rig.ink" as r;
import "js_number.ink" as n;

record Tile {width:u32,height:u32,fps:f64,captured:Bool,time:f64,}
record Step {index:u32,next:u32,defer:Bool,pixels:u32,}
pub fn rewind(hasTime:Bool,previous:f64,time:f64)->Bool {return hasTime && time<previous;}
pub fn schedule(tiles:List<Tile>,start:u32,time:f64,maxViews:u32,maxPixels:u32)->List<Step> {
    var steps:Buffer<Step>=Buffer.empty();
    var deferred:Bool=false;
    var pixels:u32=0;
    var count:u32=0;
    var next:u32=start;
    var index:u32=start;
    for fallback in tiles {
        let tile=tiles.at_or(index,fallback);
        if !tile.captured || !(time-tile.time+1e-10f64<1f64/tile.fps) {
            let area=tile.width*tile.height;
            if !deferred {
                if count>=maxViews || pixels+area>maxPixels {
                    deferred=true;
                    next=index;
                } else {
                    next=rem_or(index+1,length(tiles),0);
                    pixels=pixels+area;
                    count=count+1;
                }
            }
            steps=steps.push(Step{index:index,next:next,defer:deferred,pixels:pixels});
        }
        index=rem_or(index+1,length(tiles),0);
    }
    return steps.freeze();
}
pub fn ortho(explicit:Bool,projected:Bool,projection:String)->u32 {
    if explicit {return 0;}
    if !projected {return 1;}
    return if projection=="orthographic" {2} else {3};
}
record Row {start:u32,end:u32,local:u32,}
pub fn rows(x:u32,y:u32,w:u32,h:u32,width:u32)->List<Row> {
    return buffer_fill(h,0).freeze().map_indexed(fn(i)=>fn(v)=>Row{
        start:((y+i)*width+x)*4,end:((y+i)*width+x+w)*4,local:i*w});
}
pub fn rgba(rgb:List<u32>,alpha:List<u32>)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for c in rgb {
        out=out.push(c);
        if rem_or(i,3,0)==2 {out=out.push(alpha.at_or(quot_or(i,3,0),255));}
        i=i+1;
    }
    return out.freeze();
}
pub fn plate(values:List<f64>)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    var alpha:f64=0f64;
    for value in values {
        if (i&3)==0 {alpha=values.at_or(i+3,0f64);}
        out=out.push(if (i&3)==3 {value} else {transfer.decode(value)*alpha});
        i=i+1;
    }
    return out.freeze();
}
pub fn difference(current:List<f64>,previous:List<f64>)->List<f64> {
    return current.map_indexed(fn(i)=>fn(v)=>v-previous.at_or(i,f64_from_bits(9221120237041090560)));
}
pub fn enabled(order:List<u32>,stage:u32)->List<Bool> {
    return order.map(fn(group)=>group<=stage);
}
pub fn reveal(base:List<f64>,ghost:List<f64>,a:List<f64>,b:List<f64>,outline:List<f64>,opacity:f64)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for coverage in a {
        let amount=r.sat(b.at_or(i,0f64)-coverage)*opacity;
        if amount>0.003f64 {
            out=out.push(f64_from_u32(i));
            for c in 0..3 {
                let j=i*3+c;
                let target=ghost.at_or(j,0f64)*0.45f64+outline.at_or(c,0f64)*0.55f64;
                out=out.push(n.round(base.at_or(j,0f64)*(1f64-amount)+target*amount));
            }
        }
        i=i+1;
    }
    return out.freeze();
}
