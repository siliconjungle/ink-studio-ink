module Studio.RenderGrid;

import "portsky_grid.ink" as kernel;
import "portsky_grid_raised.ink" as lattice;

// KIT.renderGrid, render-grid.js. Distances use top-left output pixels.
// Prepared grids can be shared across frames of different sizes.
record Definition {
    mode:String,size:f64,origin:List<f64>,angle:f64,aspect:f64,gap:f64,gapColor:List<u32>,maxPixels:u32,
}
record Plan {settings:Definition,geometry:lattice.Shape_local_0,gapRgb:u32,}
pub fn defaults(mode:String)->Definition {
    return Definition{mode:mode,size:8f64,origin:[0f64,0f64],angle:0f64,aspect:1f64,
        gap:0f64,gapColor:[0,0,0],maxPixels:8388608};
}
fn inside(x:f64,lo:f64,hi:f64)->Bool {return x>=lo && x<=hi;}
fn validOrigin(a:List<f64>)->Bool {
    return length(a)==2 && inside(a.at_or(0,0f64),-32768f64,32768f64) &&
        inside(a.at_or(1,0f64),-32768f64,32768f64);
}
fn color(a:List<u32>)->Result<u32,String> {
    let r=a.at_or(0,256);
    let g=a.at_or(1,256);
    let b=a.at_or(2,256);
    if length(a)!=3 || r>255 || g>255 || b>255 {return Err("Render grid: gapColor needs three RGB bytes");}
    return Ok(r|wrapping_shl(g,8)|wrapping_shl(b,16));
}
fn kind(mode:String)->Result<f64,String> {
    if mode=="hex" {return Ok(0f64);}
    if mode=="triangle" {return Ok(1f64);}
    if mode=="diamond" {return Ok(2f64);}
    return Err("Render grid: unknown mode");
}
pub fn prepare(d:Definition)->Result<Plan,String> {
    let k=kind(d.mode)?;
    if !inside(d.size,2f64,2048f64) {return Err("Render grid: invalid size");}
    if !inside(d.angle,-6.283185307179586f64,6.283185307179586f64) {return Err("Render grid: invalid angle");}
    if !inside(d.aspect,0.25f64,4f64) {return Err("Render grid: invalid aspect");}
    if !inside(d.gap,0f64,0.5f64) {return Err("Render grid: invalid gap");}
    if d.maxPixels==0 || d.maxPixels>67108864 {return Err("Render grid: invalid maxPixels");}
    let rgb=color(d.gapColor)?;
    if !validOrigin(d.origin) {return Err("Render grid: invalid origin");}
    let rot=kernel.rotation(d.angle);
    let g=lattice.Shape_local_0{kind:k,size:d.size,origin:d.origin,cos:rot.cos,sin:rot.sin,aspect:d.aspect,gap:d.gap};
    return Ok(Plan{settings:d,geometry:g,gapRgb:rgb});
}
pub fn dimensions(p:Plan,w:u32,h:u32)->Result<kernel.Dimensions,String> {
    if w==0 || h==0 || w>16384 || h>16384 || w*h>p.settings.maxPixels {
        return Err("Render grid: frame exceeds the pixel budget or dimension limit");
    }
    return Ok(kernel.dimensions(f64_from_u32(w),f64_from_u32(h)));
}

fn unsigned(x:f64)->u32 {return u32_from_f64(x).fold(fn(q)=>q,fn(unit)=>0);}
// Signed integer lattice addresses fit within ten decimal digits over
// the allowed viewport, scale and aspect range. Both zero signs name 0.
fn digits(value:f64)->String {
    var q:u32=unsigned(if value<0f64 {-value} else {value});
    var s:String="";
    while q>0 limit 10 {
        let d=rem_or(q,10,0);
        let part=string_slice("0123456789",d,d+1).fold(fn(v)=>v,fn(unit)=>"");
        s=string_concat(part,s);
        q=quot_or(q,10,0);
    }
    if value==0f64 {return "0";}
    return if value<0f64 {string_concat("-",s)} else {s};
}
fn id(mode:String,a:List<f64>)->String {
    let i=digits(a.at_or(0,0f64));
    let j=digits(a.at_or(1,0f64));
    let suffix=if a.at_or(2,0f64)==0f64 {":0"} else {":1"};
    return string_concat(string_concat(mode,":"),string_concat(i,string_concat(":",string_concat(j,suffix))));
}
record Cell {id:String,address:List<f64>,center:List<f64>,vertices:List<List<f64>>,edge:Option<f64>,}
fn identified(mode:String,c:kernel.Cell,edge:Option<f64>)->Cell {
    return Cell{id:id(mode,c.address),address:c.address,center:c.center,vertices:c.vertices,edge:edge};
}
fn coordinate(x:f64)->Bool {return inside(x,-10000000f64,10000000f64);}
pub fn cellAt(p:Plan,x:f64,y:f64)->Result<Cell,String> {
    if !coordinate(x) || !coordinate(y) {return Err("Render grid: invalid coordinate");}
    let c=kernel.cell(p.geometry,x,y);
    return Ok(identified(p.settings.mode,c,Some(c.edge)));
}
fn collect(out:Buffer<Cell>,mode:String,c:Option<kernel.Cell>)->Buffer<Cell> {
    return match c {Some(row)=>out.push(identified(mode,row,None)),None=>out,};
}
record Bounds {x:f64,y:f64,w:f64,h:f64,}
pub fn cells(p:Plan,b:Bounds,maxCells:u32)->Result<List<Cell>,String> {
    if !coordinate(b.x) || !coordinate(b.y) || !coordinate(b.w) || !coordinate(b.h) ||
            b.w<=0f64 || b.h<=0f64 || maxCells<1 || maxCells>1000000 {
        return Err("Render grid: invalid bounds or cell budget");
    }
    let r=kernel.region(p.geometry,b.x,b.y,b.w,b.h);
    // Include rejected boundary cells in the work budget. Do this in
    // f64 before converting the count to an index or allocating rows.
    if r.count>f64_from_u32(maxCells) {
        return Err("Render grid: cell enumeration exceeds maxCells (including boundary candidates)");
    }
    let start:Buffer<Cell>=Buffer.empty();
    let out=repeat_until(unsigned(r.count),start,fn(s)=>false,
        fn(i)=>fn(s)=>collect(s,p.settings.mode,kernel.candidate(p.geometry,r,f64_from_u32(i))));
    return Ok(out.freeze());
}

// One RGB8 or RGBA8 word per pixel with red in the low byte. The upper
// byte is ignored on RGB frames. Transparent source texels stay transparent
// while gap paint is always opaque. None skips even the frame checks.
record Frame {w:u32,h:u32,pixels:List<u32>,alpha:Bool,}
fn resolve(p:Plan,frame:Frame)->Result<Frame,String> {
    let cost=dimensions(p,frame.w,frame.h)?;
    if f64_from_u32(length(frame.pixels))!=cost.pixels {return Err("Render grid: expected packed pixels");}
    let w=f64_from_u32(frame.w);
    let h=f64_from_u32(frame.h);
    let gap=if frame.alpha {p.gapRgb|4278190080} else {p.gapRgb};
    var out:Buffer<u32>=Buffer.empty();
    var k:f64=0f64;
    for pixel in frame.pixels {
        let j=kernel.source(p.geometry,w,h,k);
        let value=if j<0f64 {gap} else {frame.pixels.at_or(unsigned(j),pixel)};
        out=out.push(value);
        k=k+1f64;
    }
    return Ok(Frame{..frame,pixels:out.freeze()});
}
pub fn apply(frame:Frame,plan:Option<Plan>)->Result<Frame,String> {
    return match plan {Some(p)=>resolve(p,frame),None=>Ok(frame),};
}
