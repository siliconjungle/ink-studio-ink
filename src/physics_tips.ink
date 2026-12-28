module StudioPhysicsTips;
import "physics_stamps.ink" as coat;
import "pixel_brush.ink" as pixel;
import "geometry_math.ink" as g;

// Rasterize on adoption. Cloth and mechanics sample the same discrete
// footprint without running the pixel editor for each contact or point.
fn unsigned(n:i32)->u32 {return g.unsigned(f64_from_i32(n));}
fn palette(b:pixel.Brush)->List<pixel.Swatch> {
    return b.settings.tint.fold(fn(t)=>b.palette.map(fn(entry)=>t),fn(unit)=>b.palette);
}
fn valid(b:pixel.Brush)->Bool {
    let target=b.settings.size;
    if target.x==0 || target.y==0 || target.x>128 || target.y>128 {return false;}
    if b.width==0 || b.height==0 || b.width>512 || b.height>512 {return false;}
    if !is_finite(b.settings.angle) || g.abs(b.settings.angle)>360000f64 {return false;}
    if length(b.slots)!=b.width*b.height || b.anchor.x>=b.width || b.anchor.y>=b.height {return false;}
    let n=length(b.palette);
    return n>0 && n<=255 && foldl(b.slots,true,fn(slot)=>fn(ok)=>ok && slot>= -1 && f64_from_i32(slot)<f64_from_u32(n)) &&
        foldl(palette(b),true,fn(entry)=>fn(ok)=>ok && entry.color<=16777215);
}
fn bounds(cells:List<pixel.Dab>)->pixel.Bounds {
    let first=cells.at_or(0,pixel.Dab{x:0,y:0,slot:0});
    var left:i32=first.x;
    var right:i32=first.x;
    var top:i32=first.y;
    var bottom:i32=first.y;
    for cell in cells {
        if cell.x<left {left=cell.x;}
        if cell.x>right {right=cell.x;}
        if cell.y<top {top=cell.y;}
        if cell.y>bottom {bottom=cell.y;}
    }
    return pixel.Bounds{left:left,right:right,top:top,bottom:bottom};
}
pub fn retained(b:pixel.Brush)->Result<coat.Tip,String> {
    if !valid(b) {return Err("Invalid retained pixel brush");}
    let target=b.settings.size;
    let raster=pixel.raster_tip(b,pixel.tip(b,target));
    if length(raster.cells)==0 {return Err("The retained brush tip has no painted pixels");}
    let box=bounds(raster.cells);
    let width=unsigned(box.right-box.left+1);
    let height=unsigned(box.bottom-box.top+1);
    var slots:Buffer<i32>=buffer_fill(width*height,-1);
    for cell in raster.cells {
        let i=unsigned(cell.y-box.top)*width+unsigned(cell.x-box.left);
        slots=slots.set(i,cell.slot);
    }
    let area=target.x*target.y;
    let cost=if length(b.slots)>area {length(b.slots)} else {area};
    return Ok(coat.Tip{left:box.left,top:box.top,width:width,height:height,cost:cost,
        slots:slots.freeze(),ids:palette(b).map(fn(q)=>q.id),palette:palette(b).map(fn(q)=>coat.rgb(q.color))});
}
