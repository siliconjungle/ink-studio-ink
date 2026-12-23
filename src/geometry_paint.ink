module StudioGeometryPaint;
import "geometry_profile.ink" as p;
import "geometry_surface.ink" as surface;
import "geometry_motion.ink" as motion;
import "geometry_masks.ink" as masks;
import "js_math.ink" as math;

// Brush radii stay in physical units. Coordinates are retained in the
// lifted chart while traversing a seam, then rebased at each chart turn.
record Chart { width:f64,height:f64,joined:Bool,periodic:Bool,joins:surface.Joins, }
record Copy { x:f64,y:f64,sign:f64,min:p.UV,max:p.UV, }
record Run { brush:masks.Brush,copies:List<Copy>, }
record Layer { erase:Bool,slot:u32,width:f64,runs:List<Run>, }
record Band { slot:u32,start:f64,width:f64, }
record Rectangle { slot:u32,min:p.UV,max:p.UV, }

fn shifts(periodic:Bool)->List<f64> {
    if periodic { return [-3f64,-2f64,-1f64,0f64,1f64,2f64,3f64]; }
    return [0f64];
}
fn copies(c:Chart,l:masks.Limits)->List<Copy> {
    if !c.joined { return []; }
    let u0=l.x0/c.width;
    let u1=l.x1/c.width;
    let v0=l.y0/c.height;
    let v1=l.y1/c.height;
    var out:Buffer<Copy>=Buffer.empty();
    for x in shifts(c.joins.periodicU) {
        let lo=math.max(0f64,u0-x);
        let hi=math.min(1f64,u1-x);
        if lo<=hi {
            let sign=surface.orientation(c.joins,x);
            let dy=if !c.joins.periodicV && sign== -1f64 { [1f64] } else { shifts(c.joins.periodicV) };
            for y in dy {
                let a=sign*(v0-y);
                let b=sign*(v1-y);
                let bottom=math.max(0f64,math.min(a,b));
                let top=math.min(1f64,math.max(a,b));
                if bottom<=top {
                    out=out.push(Copy{x:x,y:y,sign:sign,min:p.uv(lo,bottom),max:p.uv(hi,top)});
                }
            }
        }
    }
    return out.freeze();
}
fn run(c:Chart,points:List<masks.Disc>,softness:f64)->Run {
    let brush=masks.brush(points,softness,0f64,true);
    return Run{brush:brush,copies:copies(c,brush.extent)};
}
fn measure(c:Chart,at:p.UV,radius:f64)->masks.Disc {
    return masks.Disc{x:at.x*c.width,y:at.y*c.height,radius:radius};
}
fn step(c:Chart,at:p.UV,previous:p.UV)->p.UV {
    if c.joined { return surface.liftNear(c.joins,at,previous,p.uv(c.width,c.height)); }
    if c.periodic { return p.uv(previous.x+motion.delta(at.x,previous.x,1f64),at.y); }
    return at;
}
fn rebase(c:Chart,at:p.UV)->p.UV {
    if c.joined { return surface.canonical(c.joins,at).uv; }
    if c.periodic { return p.uv(motion.wrap(at.x,1f64),at.y); }
    return at;
}
pub fn layer(c:Chart,points:List<p.UV>,width:f64,softness:f64,erase:Bool,slot:u32)->Layer {
    let first=points.at_or(0,p.uv(0f64,0f64));
    let radius=width/2f64;
    var previous:p.UV=if c.joined { rebase(c,first) } else { first };
    var rows:Buffer<masks.Disc>=Buffer.empty();
    rows=rows.push(measure(c,previous,radius));
    var runs:Buffer<Run>=Buffer.empty();
    var split:Bool=false;
    var pending:Bool=false;
    for point in points.drop(1) {
        let next=step(c,point,previous);
        previous=rebase(c,next);
        rows=rows.push(measure(c,next,radius));
        let seam=if c.joined { next.x!=previous.x || next.y!=previous.y } else {
            c.periodic && (next.x<0f64 || next.x>=1f64)
        };
        pending=!seam;
        if seam {
            runs=runs.push(run(c,rows.freeze(),softness));
            rows=Buffer.empty();
            rows=rows.push(measure(c,previous,radius));
            split=true;
        }
    }
    if pending || !split { runs=runs.push(run(c,rows.freeze(),softness)); }
    return Layer{erase:erase,slot:slot,width:c.width,runs:runs.freeze()};
}

fn changes(periodic:Bool)->List<f64> { return if periodic { [-1f64,0f64,1f64] } else { [0f64] }; }
fn coverage(layer:Layer,x:f64,y:f64,periodic:Bool)->f64 {
    var value:f64=0f64;
    for row in layer.runs {
        let b=row.brush.extent;
        if value<1f64 && y>=b.y0 && y<=b.y1 {
            for shift in changes(periodic) {
                let at=x+shift*layer.width;
                if at>=b.x0 && at<=b.x1 { value=math.max(value,masks.sweep(row.brush,at,y).weight); }
            }
        }
    }
    return value;
}
fn lifted(layer:Layer,uv:p.UV,height:f64)->f64 {
    var value:f64=0f64;
    for row in layer.runs {
        if value<1f64 {
            for copy in row.copies {
                if uv.x>=copy.min.x && uv.x<=copy.max.x && uv.y>=copy.min.y && uv.y<=copy.max.y {
                    let x=(uv.x+copy.x)*layer.width;
                    let y=(uv.y*copy.sign+copy.y)*height;
                    value=math.max(value,masks.sweep(row.brush,x,y).weight);
                }
            }
        }
    }
    return value;
}
fn mix(amount:f64,coverage:f64,erase:Bool)->f64 {
    if erase { return amount*(1f64-coverage); }
    return amount+(1f64-amount)*coverage;
}
record Paint { chart:Chart,layers:List<Layer>, }
pub fn sample(paint:Paint,u:f64,v:f64,initial:f64)->f64 {
    let c=paint.chart;
    let at=p.uv(u,v);
    var amount:f64=initial;
    if c.joined {
        if !surface.contains(c.joins,at) { return amount; }
        let uv=surface.canonical(c.joins,at).uv;
        for layer in paint.layers { amount=mix(amount,lifted(layer,uv,c.height),layer.erase); }
        return amount;
    }
    if v<0f64 || v>1f64 || (!c.periodic && (u<0f64 || u>1f64)) { return amount; }
    let x=(if c.periodic { motion.wrap(u,1f64) } else { u })*c.width;
    let y=v*c.height;
    for layer in paint.layers { amount=mix(amount,coverage(layer,x,y,c.periodic),layer.erase); }
    return amount;
}
pub fn loopPoint(band:Band,x:f64,y:f64,length:f64)->p.UV {
    return p.uv(motion.station(band.start,band.width,x)/length,y);
}
pub fn sampleLoop(paint:Paint,band:Band,u:f64,v:f64,initial:f64)->f64 {
    if !surface.inside(p.uv(u,v)) { return initial; }
    let x=u*band.width;
    let station=motion.wrap(motion.station(band.start,band.width,u),paint.chart.width);
    let y=v*paint.chart.height;
    var amount:f64=initial;
    for layer in paint.layers {
        if layer.slot==0 || layer.slot==band.slot {
            let amountAt=coverage(layer,if layer.slot==0 { station } else { x },y,layer.slot==0);
            amount=mix(amount,amountAt,layer.erase);
        }
    }
    return amount;
}

fn rectangles(layer:Layer,c:Chart,periodic:Bool)->List<Rectangle> {
    var out:Buffer<Rectangle>=Buffer.empty();
    for row in layer.runs {
        if c.joined {
            for copy in row.copies { out=out.push(Rectangle{slot:layer.slot,min:copy.min,max:copy.max}); }
        } else {
            let b=row.brush.extent;
            for shift in changes(periodic) {
                let left=math.max(0f64,b.x0/layer.width+shift);
                let right=math.min(1f64,b.x1/layer.width+shift);
                if left<=right {
                    let lo=p.uv(left,math.max(0f64,b.y0/c.height));
                    let hi=p.uv(right,math.min(1f64,b.y1/c.height));
                    out=out.push(Rectangle{slot:layer.slot,min:lo,max:hi});
                }
            }
        }
    }
    return out.freeze();
}
pub fn dirty(paint:Paint)->List<Rectangle> {
    var out:Buffer<Rectangle>=Buffer.empty();
    for layer in paint.layers {
        for rect in rectangles(layer,paint.chart,paint.chart.periodic) { out=out.push(rect); }
    }
    return out.freeze();
}
pub fn dirtyLoop(paint:Paint,bands:List<Band>)->List<Rectangle> {
    var out:Buffer<Rectangle>=Buffer.empty();
    let total=paint.chart.width;
    for layer in paint.layers {
        for rect in rectangles(layer,paint.chart,layer.slot==0) {
            if layer.slot!=0 { out=out.push(rect); }
            else {
                for band in bands {
                    let lo=math.max(0f64,(rect.min.x*total-band.start)/band.width);
                    let hi=math.min(1f64,(rect.max.x*total-band.start)/band.width);
                    if lo<=hi {
                        out=out.push(Rectangle{slot:band.slot,min:p.uv(lo,rect.min.y),max:p.uv(hi,rect.max.y)});
                    }
                }
            }
        }
    }
    return out.freeze();
}
