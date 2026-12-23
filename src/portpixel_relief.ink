module StudioPortPixelRelief;
import "portpixel_rows.ink" as r;
import "js_math.ink" as m;
import "js_number.ink" as n;
record Padding { width:u32,height:u32,pad:u32, }
pub fn padded(w:u32,h:u32,radius:f64)->Padding {
    let pad=n.uint32(ceil(radius))+1;
    return Padding{width:w+2*pad,height:h+2*pad,pad:pad};
}
pub fn select(samples:List<f64>,pixels:List<f64>,channels:u32,level:f64,invert:Bool)->List<u32> {
    let alpha=channels==2 || channels==4;
    return samples.map_indexed(fn(i)=>fn(v)=>if (!alpha || pixels.at_or((i+1)*channels-1,0f64)>0f64) &&
        ((v>=level)!=invert) { 1 } else { 0 });
}
pub fn binary(distances:List<f64>,radius:f64)->List<u32> {
    return distances.map(fn(d)=>if d<=radius { 1 } else { 0 });
}
fn tint(data:Buffer<u32>,p:u32,rgba:List<u32>,weight:f64)->Buffer<u32> {
    let amount=weight*f64_from_u32(rgba.at_or(3,255))/255f64;
    var out:Buffer<u32>=data;
    for c in 0..3 {
        let v=f64_from_u32(out.at_or(p+c,0));
        let next=r.byte(v+(f64_from_u32(rgba.at_or(c,0))-v)*amount);
        out=out.set(p+c,next);
    }
    return out;
}
pub fn noise(pixels:List<u32>,overlay:List<u32>)->List<u32> {
    var out:Buffer<u32>=buffer(pixels);
    var p:u32=0;
    for v in pixels {
        let start=p-(p&3);
        let opacity=overlay.at_or(start+3,0);
        if (p&3)!=3 && pixels.at_or(start+3,0)>0 && opacity>0 {
            let weight=f64_from_u32(opacity)/255f64;
            let value=f64_from_u32(v);
            out=out.set(p,r.byte(value+(f64_from_u32(overlay.at_or(p,0))-value)*weight));
        }
        p=p+1;
    }
    return out.freeze();
}
record Row { pixels:List<u32>,mask:List<u32>, }
pub fn inner(pixels:List<u32>,coverage:List<f64>,color:List<u32>)->Row {
    var out:Buffer<u32>=buffer(pixels);
    var mask:Buffer<u32>=Buffer.empty();
    var p:u32=0;
    for v in coverage {
        let alpha=r.byte(v*255f64);
        mask=mask.push(alpha);
        if alpha>0 && pixels.at_or(p+3,0)>0 { out=tint(out,p,color,v); }
        p=p+4;
    }
    return Row{pixels:out.freeze(),mask:mask.freeze()};
}
pub fn erode(pixels:List<u32>,binary0:List<u32>,distances:List<f64>,radius:f64)->Row {
    var out:Buffer<u32>=buffer(pixels);
    var mask:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for v in binary0 {
        let keep=v!=0 && (radius==0f64 || -distances.at_or(i,0f64)>radius);
        mask=mask.push(if keep { 255 } else { 0 });
        if !keep && radius>0f64 { out=out.fill_range(i*4,4,0); }
        i=i+1;
    }
    return Row{pixels:out.freeze(),mask:mask.freeze()};
}
pub fn magnitude(x:f64,y:f64)->f64 { return m.hypot(x,y); }
pub fn relief(distances:List<f64>,width:f64)->List<f64> {
    return distances.map(fn(d)=>r.single(r.unit((-d-0.5f64)/width)));
}
record Light { x:f64,y:f64,width:f64,strength:f64,a:List<u32>,b:List<u32>, }
pub fn light(x:f64,y:f64,width:f64,strength:f64,a:List<u32>,b:List<u32>)->Light {
    let len=m.hypot(x,y);
    return Light{x:x/len,y:y/len,width:width,strength:strength,a:a,b:b};
}
record Relief { pixels:List<u32>,height:List<f64>, }
pub fn bevel(pixels:List<u32>,mask:List<u32>,above:List<f64>,row:List<f64>,below:List<f64>,s:Light)->Relief {
    var out:Buffer<u32>=buffer(pixels);
    var height:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for v in mask {
        height=height.push(if v==0 { 0f64 } else { row.at_or(i+1,0f64) });
        if v!=0 {
            let surface=(row.at_or(i,0f64)-row.at_or(i+2,0f64))*s.x+(above.at_or(i+1,0f64)-below.at_or(i+1,0f64))*s.y;
            let amount=r.unit(m.abs(surface)*s.width*0.8f64)*s.strength;
            if amount>0f64 { out=tint(out,i*4,if surface>0f64 { s.a } else { s.b },amount); }
        }
        i=i+1;
    }
    return Relief{pixels:out.freeze(),height:height.freeze()};
}
record End { step:u32,p:u32, }
record Grid { w:u32,h:u32,gap:u32, }
fn probe(g:Grid,values:List<u32>,x:f64,y:f64,step:u32)->End {
    if x<0f64 || y<0f64 || x>=f64_from_u32(g.w) || y>=f64_from_u32(g.h) { return End{step:0,p:0}; }
    let p=n.uint32(y)*g.w+n.uint32(x);
    return End{step:if values.at_or(p,0)!=0 { step } else { 4294967295 },p:p};
}
fn endpoint(g:Grid,values:List<u32>,x:f64,y:f64,dx:f64,dy:f64)->End {
    return repeat_until(g.gap,End{step:4294967295,p:0},fn(e)=>e.step!=4294967295,fn(i)=>fn(e)=>
        probe(g,values,x+dx*f64_from_u32(i+1),y+dy*f64_from_u32(i+1),i+1));
}
fn better(a:End,b:End)->End { return if a.step<b.step || (a.step==b.step && a.p<b.p) { a } else { b }; }
fn axis(g:Grid,values:List<u32>,x:f64,y:f64,dx:f64,dy:f64,old:End)->End {
    let a=endpoint(g,values,x,y,dx,dy);
    if a.step==0 || a.step>g.gap { return old; }
    let b=endpoint(g,values,x,y,-dx,-dy);
    if b.step==0 || b.step>g.gap || a.step+b.step-1>g.gap { return old; }
    return better(old,better(a,b));
}
fn owner(g:Grid,values:List<u32>,p:u32)->i32 {
    let x=f64_from_u32(rem_or(p,g.w,0));
    let y=f64_from_u32(quot_or(p,g.w,0));
    let a=axis(g,values,x,y,1f64,0f64,End{step:4294967295,p:0});
    let b=axis(g,values,x,y,0f64,1f64,a);
    let c=axis(g,values,x,y,1f64,1f64,b);
    let d=axis(g,values,x,y,1f64,-1f64,c);
    return if d.step>g.gap { -1 } else { n.int32(f64_from_u32(d.p)) };
}
pub fn bridge(g:Grid,values:List<u32>,start:u32,count:u32,offset:u32)->List<i32> {
    let ticks:Buffer<u32>=buffer_fill(count,0);
    var out:Buffer<i32>=Buffer.empty();
    var i:u32=start;
    for tick in ticks.freeze() {
        let p=if values.at_or(i,0)==0 { owner(g,values,i) } else { -1 };
        out=out.push(if p<0 { -1 } else { p+n.int32(f64_from_u32(offset)) });
        i=i+1;
    }
    return out.freeze();
}
pub fn close(binary0:List<u32>,distances:List<f64>,nearest:List<i32>,w:u32,pad:u32,radius:f64)->List<i32> {
    var out:Buffer<i32>=Buffer.empty();
    var i:u32=0;
    for v in binary0 {
        let source=nearest.at_or(i,-1);
        if v==0 && source>=0 && -distances.at_or(i,0f64)>radius {
            let p=n.uint32(f64_from_i32(source));
            let stride=w+2*pad;
            let pos=(quot_or(p,stride,0)-pad)*w+rem_or(p,stride,0)-pad;
            out=out.push(n.int32(f64_from_u32(pos)));
        } else { out=out.push(-1); }
        i=i+1;
    }
    return out.freeze();
}
record Copy { dest:u32,src:u32, }
record Patch { copies:List<Copy>,mask:List<u32>,added:List<u32>, }
pub fn repair(start:u32,values:List<u32>,owners:List<i32>)->Patch {
    var copies:Buffer<Copy>=Buffer.empty();
    var mask:Buffer<u32>=Buffer.empty();
    var added:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for v in values {
        let source=owners.at_or(i,-1);
        if source>=0 {
            copies=copies.push(Copy{dest:(start+i)*4,src:n.uint32(f64_from_i32(source))*4});
        }
        mask=mask.push(if source>=0 || v!=0 { 255 } else { 0 });
        added=added.push(if source>=0 { 255 } else { 0 });
        i=i+1;
    }
    return Patch{copies:copies.freeze(),mask:mask.freeze(),added:added.freeze()};
}
