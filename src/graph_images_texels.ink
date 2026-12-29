module Studio.GraphImageTexels;
import "graph_images.ink" as g;
import "graph_images_color.ink" as pix;
import "graph_images_swatches.ink" as swatch;
import "portimages_core.ink" as k;
import "portimages_patterns.ink" as p;
import "rig.ink" as r;

// Material colors are display sRGB. The optional fourth component is
// straight coverage and never travels through a color transfer curve.
enum Pigment {Swatch(swatch.Swatch),RGBA(pix.Pixel),}
pub fn hex(text:String)->Pigment {return Pigment.Swatch(swatch.Swatch.Hex(text));}
pub fn rgba(red:f64,green:f64,blue:f64,a:f64)->Pigment {return Pigment.RGBA(pix.pixel(r.point(red,green,blue),a));}
fn swatchColor(value:swatch.Swatch)->Result<pix.Pixel,String> {
    let v=swatch.resolve(value,"srgb",false)?;
    return Ok(pix.pixel(v,1f64));
}
fn solid(value:Pigment)->Result<pix.Pixel,String> {
    let raw=match value {Pigment.Swatch(s)=>swatchColor(s),Pigment.RGBA(v)=>Ok(v),};
    let color=raw?;
    let rgb=color.rgb;
    if !g.unit(rgb.x) || !g.unit(rgb.y) || !g.unit(rgb.z) || !g.unit(color.a) {
        return Err("Material colors need a normalized RGB or RGBA tuple");
    }
    return Ok(color);
}
fn linear(value:Pigment)->Result<pix.Pixel,String> {
    let color=solid(value)?;
    let converted=pix.apply(pix.prepare("srgb","srgb-linear"),color.rgb);
    return Ok(pix.pixel(converted,color.a));
}

record Entry {grid:k.Grid,linear:Bool,colored:Bool,start:u32,}
record Reader {entry:Entry,values:List<pix.Pixel>,}
record Atlas {entries:List<Entry>,values:List<pix.Pixel>,}
fn black()->pix.Pixel {return pix.pixel(r.zero(),0f64);}
fn white()->pix.Pixel {return pix.pixel(pix.triple(1f64),1f64);}
fn validFilter(name:String)->Bool {return name=="image" || g.sampling(name);}
fn number(n:f64,cap:Bool)->f64 {return if cap {k.unit(n)} else {n};}
fn numeric(image:g.Image,cap:Bool)->List<pix.Pixel> {
    let r0=image.raster;
    let divisor=g.scale(image.descriptor);
    let data=buffer(r0.data);
    var out:Buffer<pix.Pixel>=Buffer.empty();
    for i in k.seq(r0.width*r0.height) {
        let index=i*r0.channels;
        let x=number(data.at_or(index,0f64)/divisor,cap);
        let y=if r0.channels==2 {number(data.at_or(index+1,0f64)/divisor,cap)} else {x};
        out=out.push(pix.pixel(r.point(x,y,x),1f64));
    }
    return out.freeze();
}
// Callers check their own accepted channel layouts first. Sampling policy
// is inherited per texture, with independent axis overrides.
fn prepare(image:g.Image,filter:String,border:g.Border,cap:Bool)->Result<Reader,String> {
    let d=image.descriptor;
    let edges=g.borders(border,d.tiling)?;
    let grid=g.grid(image.raster.width,image.raster.height,1,edges);
    let linear=(if filter=="image" {d.sampling} else {filter})=="linear";
    let colored=d.intent=="color";
    let entry=Entry{grid:grid,linear:linear,colored:colored,start:0};
    let data=if colored {pix.colors(image,"srgb-linear",1f64,if cap {"clamp"} else {"preserve"})} else {Ok(numeric(image,cap))};
    let values=data?;
    return Ok(Reader{entry:entry,values:values});
}
fn combine(readers:List<Reader>)->Atlas {
    var entries:Buffer<Entry>=Buffer.empty();
    var pixels:Buffer<pix.Pixel>=Buffer.empty();
    var offset:u32=0;
    for reader in readers {
        entries=entries.push(Entry{..reader.entry,start:offset});
        for value in reader.values {pixels=pixels.push(value);}
        offset=offset+length(reader.values);
    }
    return Atlas{entries:entries.freeze(),values:pixels.freeze()};
}
fn empty()->Entry {
    return Entry{grid:g.grid(0,0,1,g.edges("clamp","clamp")),linear:false,colored:false,start:0};
}
fn resolve(rgb:r.Point,a:f64,colored:Bool)->pix.Pixel {
    if !colored {return pix.pixel(rgb,1f64);}
    if a==0f64 {return black();}
    return pix.pixel(r.point(rgb.x/a,rgb.y/a,rgb.z/a),a);
}
// Ordinary integer taps fit in the shared grid address kernel. Reduce very
// large periodic texel indices before the product in that kernel loses bits.
fn address(x:f64,size:u32,mode:u32)->f64 {
    if mode<2 || (x>= -9007199254740991f64 && x<=9007199254740991f64) {return x;}
    let span=if mode==2 {size} else {2*size};
    return p.periodic(x,f64_from_u32(span));
}
fn offset(grid:k.Grid,t:k.Tap)->u32 {
    let x=address(t.x,grid.width,grid.u);
    let y=address(t.y,grid.height,grid.v);
    if !is_finite(x) || !is_finite(y) {return grid.width*grid.height;}
    return k.pixelIndex(grid,x,y,0);
}
fn sample(atlas:Atlas,points:List<p.Sample>)->List<pix.Pixel> {
    if length(atlas.entries)==0 {return buffer_fill(length(points),white()).freeze();}
    let pixels=buffer(atlas.values);
    let entries=buffer(atlas.entries);
    var out:Buffer<pix.Pixel>=Buffer.empty();
    for q in points {
        if q.weight==0f64 {out=out.push(black());}
        else {
            let tile=entries.at_or(q.index,empty());
            let grid=tile.grid;
            let taps=k.textureFootprint(grid.width,grid.height,q.u,q.v,tile.linear,1f64);
            var sum:r.Point=r.zero();
            var total:f64=0f64;
            for t in taps {
                if t.w>0f64 {
                    let i=offset(grid,t);
                    if i<grid.width*grid.height {
                        let v=pixels.at_or(tile.start+i,black());
                        let a=v.a*t.w;
                        if a!=0f64 {sum=r.add(sum,r.scale(v.rgb,a));total=total+a;}
                    }
                }
            }
            out=out.push(resolve(sum,total,tile.colored));
        }
    }
    return out.freeze();
}
