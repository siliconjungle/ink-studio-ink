module Studio.GraphImageResample;
import "graph_images.ink" as g;
import "graph_images_maps.ink" as maps;
import "graph_images_mips.ink" as mip;
import "graph_images_samples.ink" as samples;
import "graph_images_filters.ink" as filters;
import "portimages_core.ink" as k;
import "js_math.ink" as m;

enum Mip {Off,Fixed(f64),Auto(String),}
record Output {width:Option<u32>,height:Option<u32>,filter:Option<String>,border:g.Border,mip:Mip,mipBias:f64,}
pub fn output()->Output {return Output{width:None,height:None,filter:None,border:g.inherit(),mip:Mip.Off,mipBias:0f64};}
pub fn size(w:u32,h:u32)->Output {return Output{..output(),width:Some(w),height:Some(h)};}
record Policy {automatic:Bool,nearest:Bool,level:f64,bias:f64,linear:Bool,}
record Surface {extent:g.Extent,pivot:Option<g.Pair>,target:g.Descriptor,}
record Frame {source:g.Image,surface:Surface,policy:Policy,border:g.Border,schedule:List<k.MipSize>,}
fn unsigned(x:f64)->u32 {return u32_from_f64(x).fold(fn(v)=>v,fn(u)=>0);}
fn natural(span:f64)->u32 {return unsigned(m.max(1f64,k.quantize(span,1f64)));}
fn surface(source:g.Image,b:maps.Bounds,o:Output)->Result<Surface,String> {
    let r=source.raster;
    let d=source.descriptor;
    let w=f64_from_u32(r.width)*b.span.x;
    let h=f64_from_u32(r.height)*b.span.y;
    let width=o.width.fold(fn(v)=>v,fn(u)=>natural(w));
    let height=o.height.fold(fn(v)=>v,fn(u)=>natural(h));
    if !g.dimensions(width,height) {return Err("Image transform extent exceeds the raster budget");}
    let sx=w/f64_from_u32(width);
    let sy=h/f64_from_u32(height);
    let pivot:Option<g.Pair>=r.pivot.fold(fn(p)=>Some(g.pair(k.cropPivot(p.x,b.origin.x,f64_from_u32(r.width),sx),
        k.cropPivot(p.y,b.origin.y,f64_from_u32(r.height),sy))),fn(u)=>None);
    if sx<=0f64 || sy<=0f64 || pivot.fold(fn(p)=>!g.finitePair(p),fn(u)=>false) {
        return Err("Image crop grid is degenerate");
    }
    let pitch:Option<g.Pair>=d.pixelPitchMm.fold(fn(p)=>Some(g.pair(p.x*sx,p.y*sy)),fn(u)=>None);
    let target=g.descriptor(r,g.Settings{..g.exact(d),pixelPitchMm:pitch})?;
    return Ok(Surface{extent:g.Extent{width:width,height:height},pivot:pivot,target:target});
}
fn policy(source:g.Image,o:Output)->Result<Policy,String> {
    let filter=g.get(o.filter,source.descriptor.sampling);
    let auto=match o.mip {Mip.Auto(name)=>true,Mip.Fixed(n)=>false,Mip.Off=>false,};
    let mode=match o.mip {Mip.Auto(name)=>name,Mip.Fixed(n)=>"linear",Mip.Off=>"linear",};
    let fixed=match o.mip {Mip.Fixed(n)=>n,Mip.Auto(name)=>0f64,Mip.Off=>0f64,};
    if !g.sampling(filter) || !g.sampling(mode) || !is_finite(fixed) || fixed<0f64 ||
        !is_finite(o.mipBias) || m.abs(o.mipBias)>16f64 || (!auto && o.mipBias!=0f64) {
        return Err("Invalid image filter or mip policy");
    }
    let top=f64_from_u32(k.topMip(source.raster.width,source.raster.height));
    return Ok(Policy{automatic:auto,nearest:mode=="nearest",level:if auto {top} else {m.min(top,fixed)},
        bias:o.mipBias,linear:filter=="linear"});
}
fn frame(source:g.Image,b:maps.Bounds,o:Output)->Result<Frame,String> {
    let dst=surface(source,b,o)?;
    let choice=policy(source,o)?;
    let levels=mip.schedule(source.raster,0,unsigned(ceil(choice.level)));
    let channels=source.raster.channels;
    let bytes=dst.extent.width*dst.extent.height*channels*filters.bytes(dst.target.precision);
    if !mip.fits(bytes,mip.bytes(levels,channels)) {return Err("Image transform exceeds its working memory budget");}
    return Ok(Frame{source:source,surface:dst,policy:choice,border:o.border,schedule:levels});
}
record Texture {spec:k.Working,data:List<f64>,}
record Reader {
    source:g.Image,mode:samples.Codec,levels:List<Texture>,policy:Policy,
    extent:g.Extent,dimensions:g.Pair,geometry:maps.Geometry,
}
fn texture(level:mip.Level,edges:g.Tiling)->Texture {
    let grid=g.grid(level.width,level.height,level.channels,edges);
    return Texture{spec:k.Working{grid:grid,alpha:false,associated:true},data:level.data};
}
fn textures(frame:Frame,edges:g.Tiling,copy:Bool)->Result<List<Texture>,String> {
    let source=frame.source;
    let r=source.raster;
    if copy {
        let grid=g.grid(r.width,r.height,r.channels,edges);
        return Ok([Texture{spec:k.Working{grid:grid,alpha:false,associated:false},data:[]}]);
    }
    let w=samples.working(source,edges)?;
    let base=Texture{spec:w.spec,data:w.values};
    let origin=mip.level(r.width,r.height,r.channels,w.spec.alpha && !w.spec.associated,w.values);
    let rest=mip.build(origin,frame.schedule).map(fn(level)=>texture(level,edges));
    return Ok([base].concat(rest));
}
fn reader(frame:Frame,geometry:maps.Geometry)->Result<Reader,String> {
    let source=frame.source;
    let tiling=source.descriptor.tiling;
    let inherited=if geometry.angular {g.edges("wrap",tiling.v)} else {tiling};
    let edges=g.borders(frame.border,inherited)?;
    let copy=length(geometry.paths)==1 && !frame.policy.linear && frame.policy.level==0f64;
    let levels=textures(frame,edges,copy)?;
    return Ok(Reader{source:source,mode:samples.codec(source.descriptor),levels:levels,policy:frame.policy,
        extent:frame.surface.extent,dimensions:maps.dimension(source.raster.width,source.raster.height),geometry:geometry});
}

// The address walker carries only small grid records. All sample arrays
// share one indexed buffer, starting with a verbatim native copy for
// level-zero nearest reads.
record Level {grid:k.Grid,offset:u32,straight:Bool,}
record Layout {levels:List<Level>,policy:Policy,extent:g.Extent,dimensions:g.Pair,geometry:maps.Geometry,}
record Bank {layout:Layout,data:List<f64>,}
fn bank(reader:Reader)->Bank {
    var data:Buffer<f64>=buffer(reader.source.raster.data);
    var levels:Buffer<Level>=Buffer.empty();
    var offset:u32=length(reader.source.raster.data);
    for tex in reader.levels {
        levels=levels.push(Level{grid:tex.spec.grid,offset:offset,straight:tex.spec.alpha && !tex.spec.associated});
        for x in tex.data {data=data.push(x);}
        offset=offset+length(tex.data);
    }
    let layout=Layout{levels:levels.freeze(),policy:reader.policy,extent:reader.extent,
        dimensions:reader.dimensions,geometry:reader.geometry};
    return Bank{layout:layout,data:data.freeze()};
}

// For a local minification estimate, keep the larger one-sided derivative
// along each output axis. Shortest-turn deltas cross polar U seams.
fn delta(a:k.UV,b:k.UV,source:g.Pair,angular:Bool)->k.UV {
    if !maps.valid(a) || !maps.valid(b) {return k.uv(0f64,0f64);}
    return k.uv(k.stepUV(b.x-a.x,source.x,angular),(b.y-a.y)*source.y);
}
fn derivative(reader:Layout,path:maps.Path,point:k.UV,center:k.UV,du:f64,dv:f64)->k.UV {
    let before=maps.mapped(path,point.x-du,point.y-dv,false);
    let after=maps.mapped(path,point.x+du,point.y+dv,false);
    if (!maps.valid(before) || !maps.valid(after)) && maps.strict(path) {return k.uv(m.infinity(),m.infinity());}
    let a=delta(before,center,reader.dimensions,reader.geometry.angular);
    let b=delta(center,after,reader.dimensions,reader.geometry.angular);
    return if k.longer(a.x,a.y,b.x,b.y) {a} else {b};
}
fn levelAt(reader:Layout,path:maps.Path,point:k.UV,center:k.UV)->f64 {
    let policy=reader.policy;
    if !policy.automatic || policy.level==0f64 {return policy.level;}
    let dx=derivative(reader,path,point,center,1f64/f64_from_u32(reader.extent.width),0f64);
    let dy=derivative(reader,path,point,center,0f64,1f64/f64_from_u32(reader.extent.height));
    if !is_finite(dx.x) || !is_finite(dy.x) {return -1f64;}
    return k.lod(k.footprint(dx.x,dx.y,dy.x,dy.y),policy.bias,policy.level);
}
record Address {offset:u32,weight:f64,straight:Bool,}
record Read {failed:Bool,native:Bool,taps:List<Address>,}
fn level(layout:Layout,index:u32)->Level {
    let grid=g.grid(0,0,0,g.edges("clamp","clamp"));
    return layout.levels.at_or(index,Level{grid:grid,offset:0,straight:false});
}
fn addresses(tex:Level,linear:Bool,uv:k.UV,weight:f64,native:Bool)->List<Address> {
    let grid=tex.grid;
    let taps=k.textureFootprint(grid.width,grid.height,uv.x,uv.y,linear,weight);
    var sites:Buffer<Address>=Buffer.empty();
    for tap in taps {
        let index=k.pixelIndex(grid,tap.x,tap.y,0);
        if tap.w>0f64 && index<grid.width*grid.height*grid.channels {
            let base=if native {index} else {tex.offset+index};
            sites=sites.push(Address{offset:base,weight:tap.w,straight:tex.straight && !native});
        }
    }
    return sites.freeze();
}
fn sample(layout:Layout,path:maps.Path,point:k.UV,single:Bool)->Read {
    let uv=maps.mapped(path,point.x,point.y,true);
    if !maps.valid(uv) {return Read{failed:maps.strict(path),native:true,taps:[]};}
    let lod=levelAt(layout,path,point,uv);
    if lod<0f64 {return Read{failed:true,native:false,taps:[]};}
    let base=unsigned(if layout.policy.nearest {k.quantize(lod,1f64)} else {floor(lod)});
    let frac=if layout.policy.nearest {0f64} else {lod-f64_from_u32(base)};
    let native=single && !layout.policy.linear && base==0 && frac==0f64;
    let first=addresses(level(layout,base),layout.policy.linear,uv,1f64-frac,native);
    if frac==0f64 {return Read{failed:false,native:native,taps:first};}
    let other=addresses(level(layout,base+1),layout.policy.linear,uv,frac,false);
    return Read{failed:false,native:false,taps:first.concat(other)};
}
fn pointAt(extent:g.Extent,p:u32)->k.UV {
    let w=extent.width;
    let x=k.center(f64_from_u32(rem_or(p,w,0)),f64_from_u32(w));
    let y=k.center(f64_from_u32(quot_or(p,w,0)),f64_from_u32(extent.height));
    return k.uv(x,y);
}
fn requests(layout:Layout,p:u32)->List<Read> {
    let point=pointAt(layout.extent,p);
    return layout.geometry.paths.map(fn(path)=>sample(layout,path,point,length(layout.geometry.paths)==1));
}
record Tap {values:List<f64>,weight:f64,straight:Bool,}
record Fragment {failed:Bool,native:Bool,taps:List<Tap>,}
fn weighted(taps:List<Tap>,c:u32,last:u32)->f64 {
    var value:f64=0f64;
    for tap in taps {
        let alpha=if tap.straight && c<last {tap.values.at_or(last,0f64)} else {1f64};
        value=value+tap.weight*alpha*tap.values.at_or(c,0f64);
    }
    return value;
}
fn merge(paths:List<Fragment>,c:u32,last:u32,mode:u32)->f64 {
    let count=f64_from_u32(length(paths));
    var value:f64=if mode==1 {m.infinity()} else {if mode==2 {-m.infinity()} else {0f64}};
    for path in paths {value=k.merge(value,weighted(path.taps,c,last),count,mode);}
    return value;
}
record Pixel {native:Bool,values:List<f64>,}
fn resolve(mode:samples.Codec,paths:List<Fragment>,combine:u32)->Pixel {
    let last=length(mode.lanes)-1;
    if length(paths)==1 {
        let path=paths.at_or(0,Fragment{failed:false,native:true,taps:[]});
        if path.native {
            let empty=buffer_fill(last+1,0f64).freeze();
            return Pixel{native:true,values:path.taps.at_or(0,Tap{values:empty,weight:0f64,straight:false}).values};
        }
        return Pixel{native:false,values:mode.lanes.map(fn(c)=>weighted(path.taps,c,last))};
    }
    return Pixel{native:false,values:mode.lanes.map(fn(c)=>merge(paths,c,last,combine))};
}
fn codes(mode:samples.Codec,paths:List<Fragment>,combine:u32)->Result<List<f64>,String> {
    if length(paths.filter(fn(p)=>p.failed))>0 {return Err("Displaced image address exceeds its coordinate range");}
    let pixel=resolve(mode,paths,combine);
    return if pixel.native {Ok(pixel.values)} else {samples.write(mode,pixel.values)};
}
// Region charts supply one precomputed UV per output texel. They share
// the normal gather, association and native-copy paths at level zero.
fn direct(layout:Layout,uv:k.UV)->List<Read> {
    if !maps.valid(uv) {return [Read{failed:false,native:true,taps:[]}];}
    let linear=layout.policy.linear;
    return [Read{failed:false,native:!linear,taps:addresses(level(layout,0),linear,uv,1f64,!linear)}];
}
fn stream(layout:Layout,mode:samples.Codec,raw:List<f64>,lookup:List<k.UV>)->Result<List<f64>,String> {
    let points=buffer(lookup);
    let data=buffer(raw);
    let count=layout.extent.width*layout.extent.height;
    let lanes=mode.lanes;
    var out:Buffer<f64>=Buffer.empty();
    var issue:String="";
    for p in k.seq(count) {
        if issue=="" {
            let paths=if length(lookup)==0 {requests(layout,p)} else {direct(layout,points.at_or(p,maps.outside()))};
            let hits=paths.map(fn(q)=>Fragment{failed:q.failed,native:q.native,taps:q.taps.map(fn(t)=>Tap{
                weight:t.weight,straight:t.straight,values:lanes.map(fn(c)=>data.at_or(t.offset+c,0f64))})});
            let result=codes(mode,hits,layout.geometry.combine);
            issue=result.fold(fn(xs)=>"",fn(e)=>e);
            let values:List<f64>=result.fold(fn(xs)=>xs,fn(e)=>[]);
            for x in values {out=out.push(x);}
        }
    }
    if issue!="" {return Err(issue);}
    return Ok(out.freeze());
}
fn render(reader:Reader,points:List<k.UV>)->Result<List<f64>,String> {
    let atlas=bank(reader);
    return stream(atlas.layout,reader.mode,atlas.data,points);
}
fn finish(frame:Frame,data:List<f64>)->Result<g.Image,String> {
    let dst=frame.surface;
    let r=g.Raster{..frame.source.raster,width:dst.extent.width,height:dst.extent.height,pivot:dst.pivot,data:data};
    return Ok(g.wrap(r,dst.target));
}
fn resample(frame:Frame,geometry:maps.Geometry)->Result<g.Image,String> {
    let input=reader(frame,geometry)?;
    let data=render(input,[])?;
    return finish(frame,data);
}
fn atPoints(frame:Frame,points:List<k.UV>)->Result<g.Image,String> {
    let input=reader(frame,maps.one(maps.Path.Project(maps.unchanged())))?;
    let data=render(input,points)?;
    return finish(frame,data);
}
