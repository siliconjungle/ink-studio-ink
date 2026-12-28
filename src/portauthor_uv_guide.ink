module Studio.AuthorUVGuide;
import "portauthor_uv.ink" as u;
import "portauthor_topology.ink" as t;
import "portauthor_document.ink" as d;
import "portmesh_core.ink" as k;
import "pixel_mask.ink" as m;
import "geometry_profile.ink" as profile;
import "rig.ink" as r;
import "portauthor_records.ink" as bytes;
import "std:json" as j;

// A crop never changes the atlas origin of the checker or the error
// accumulator of a line. Clip after stepping, including both endpoints.
record Swatch {name:String,color:String,}
record Palette {outline:Swatch,solid:Swatch,light:Swatch,dark:Swatch,}
pub fn stock()->Palette {
    return Palette{outline:Swatch{name:"uv-ink",color:"#f4dbac"},solid:Swatch{name:"uv-paint",color:"#456878"},
        light:Swatch{name:"uv-check-light",color:"#618e92"},dark:Swatch{name:"uv-check-dark",color:"#31535d"}};
}
record Options {palette:Palette,atlas:Option<u.Atlas>,crop:Option<m.Rect>,material:String,outline:String,fill:String,size:u32,}
record Guide {mesh:String,revision:String,set:u32,options:Options,document:j.Json,atlas:u.Atlas,crop:m.Rect,faces:List<String>,islands:List<String>,materials:List<String>,
    segments:u32,scanlines:u32,fillPixels:u32,outlinePixels:u32,}
pub fn defaults()->Options {return Options{palette:stock(),atlas:None,crop:None,material:"",outline:"charts",fill:"",size:8};}
record Raster {sites:List<u32>,count:u32,}
fn empty()->Result<Raster,String> {return Ok(Raster{sites:[],count:0});}
fn at(q:k.UV,a:u.Atlas)->m.Position {
    let p=u.texel(q,a);
    return m.Position{x:floor(p.x+0.5f64),y:floor(p.y+0.5f64)};
}
fn index(a:u.Atlas,q:m.Position)->u32 {return m.exact(q.y)*a.width+m.exact(q.x);}
fn visible(e:m.Edge,c:m.Rect)->Bool {
    return r.max(e.a.x,e.b.x)>=f64_from_u32(c.x)&&r.max(e.a.y,e.b.y)>=f64_from_u32(c.y)&&
        r.min(e.a.x,e.b.x)<f64_from_u32(c.x+c.w)&&r.min(e.a.y,e.b.y)<f64_from_u32(c.y+c.h);
}
fn sides(edges:List<u.Edge>,faces:List<String>,mode:String)->List<u.Side> {
    var out:Buffer<u.Side>=Buffer.empty();
    for edge in edges {
        let rows=edge.sides.filter(fn(s)=>t.contains(faces,s.face));
        if mode=="faces"||edge.kind!="continuous"||length(rows)!=length(edge.sides) {
            for row in rows {out=out.push(row);}
        }
    }
    return out.freeze();
}
fn region(words:List<u32>,a:u.Atlas,c:m.Rect)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    for i in profile.indices(c.w*c.h) {
        let p=(quot_or(i,c.w,0)+c.y)*a.width+rem_or(i,c.w,0)+c.x;
        if m.selected(words,p) {out=out.push(i);}
    }
    return out.freeze();
}
fn trace(rows:List<u.Side>,a:u.Atlas,c:m.Rect)->Result<Raster,String> {
    let grid=m.Grid{width:a.width,height:a.height};
    var mask:Buffer<u32>=m.blank(grid);
    var seen:Map<u32,List<u32>>=Map.empty();
    var count:u32=0;
    var work:u32=0;
    for row in rows {
        let x=at(k.uvAt(row.uv,0),a);
        let y=at(k.uvAt(row.uv,1),a);
        let e=if index(a,x)>index(a,y) {m.Edge{a:y,b:x}} else {m.Edge{a:x,b:y}};
        let key=index(a,e.a);
        let last=index(a,e.b);
        let prior=seen.get_or(key,[]);
        if work<=4000000&&visible(e,c)&&!foldl(prior,false,fn(n)=>fn(yes)=>yes||n==last) {
            work=work+1+m.exact(r.max(m.abs(x.x-y.x),m.abs(x.y-y.y)));
            count=count+1;
            seen=seen.set(key,prior.concat([last]));
            mask=m.trace(grid,mask,e);
        }
    }
    if work>4000000 {return Err("UV guide outline budget exceeded");}
    return Ok(Raster{sites:region(mask.freeze(),a,c),count:count});
}
fn triangle(row:u.Triangle,keys:List<String>,points:List<k.UV>)->k.Tri {
    let p=row.corners.map(fn(id)=>k.uvAt(points,t.slot(keys,id)));
    return k.Tri{a:k.uvAt(p,0),b:k.uvAt(p,1),c:k.uvAt(p,2)};
}
fn scan(rows:List<k.Tri>,c:m.Rect)->Result<Raster,String> {
    let bounds=k.Box{l:0f64,t:0f64,h:f64_from_u32(c.w),b:f64_from_u32(c.h)};
    var mask:Buffer<u32>=m.blank(m.Grid{width:c.w,height:c.h});
    var count:u32=0;
    for tri in rows {
        let extent=k.box(tri);
        let first=m.exact(r.max(0f64,ceil(extent.t-1e-8f64)));
        let end=m.exact(r.max(0f64,r.min(bounds.b,floor(extent.b+1e-8f64)+1f64)));
        if end>first&&count<=4000000 {
            count=count+(end-first);
            for offset in profile.indices(end-first) {
                let y=offset+first;
                let s=k.scan(tri,f64_from_u32(y),bounds,false);
                if s.lo<=s.hi {mask=m.fill(mask,y*c.w+m.exact(s.lo),y*c.w+m.exact(s.hi));}
            }
        }
    }
    if count>4000000 {return Err("UV guide fill budget exceeded");}
    return Ok(Raster{sites:m.indices(mask.freeze()),count:count});
}
fn fill(layout:u.Layout,faces:List<String>,a:u.Atlas,c:m.Rect)->Result<Raster,String> {
    let rows=u.triangles(layout.mesh)?;
    let keys=layout.corners.map(fn(q)=>q.id);
    let points=layout.corners.map(fn(q)=>u.texel(q.uv,a)).map(fn(p)=>k.UV{x:p.x-f64_from_u32(c.x),y:p.y-f64_from_u32(c.y)});
    return scan(rows.filter(fn(row)=>t.contains(faces,row.face)).map(fn(row)=>triangle(row,keys,points)),c);
}

fn number(n:u32)->j.Json {return j.number(d.token(f64_from_u32(n)));}
fn run(first:u32,n:u32,width:u32)->j.Json {
    return j.array([number(quot_or(first,width,0)),number(rem_or(first,width,0)),number(n)]);
}
fn mark(id:String,sites:List<u32>,width:u32)->j.Json {
    var runs:Buffer<j.Json>=Buffer.empty();
    var first:u32=0;
    var n:u32=0;
    for i in sites {
        if n>0&&(i!=first+n||rem_or(i,width,0)==0) {
            runs=runs.push(run(first,n,width));
            n=0;
        }
        if n==0 {first=i;}
        n=n+1;
    }
    if n>0 {runs=runs.push(run(first,n,width));}
    return j.object([d.member("swatch",j.text(id)),d.member("runs",j.array(runs.freeze()))]);
}
fn dark(i:u32,c:m.Rect,size:u32)->Bool {
    let x=rem_or(i,c.w,0)+c.x;
    let y=quot_or(i,c.w,0)+c.y;
    return rem_or(quot_or(x,size,0)+quot_or(y,size,0),2,0)==1;
}
fn marks(sites:List<u32>,c:m.Rect,o:Options,id:String)->List<j.Json> {
    if length(sites)==0 {return [];}
    if id!="" {return [mark(id,sites,c.w)];}
    let size=o.size;
    let first=dark(sites.at_or(0,0),c,size);
    let a=sites.filter(fn(i)=>dark(i,c,size)==first);
    let b=sites.filter(fn(i)=>dark(i,c,size)!=first);
    let start=mark(if first {o.palette.dark.name} else {o.palette.light.name},a,c.w);
    if length(b)==0 {return [start];}
    return [start,mark(if first {o.palette.light.name} else {o.palette.dark.name},b,c.w)];
}
fn layer(id:String,label:String)->j.Json {
    return j.object([d.member("id",j.text(id)),d.member("label",j.text(label))]);
}
fn cel(id:String,paint:List<j.Json>)->j.Member {
    return d.member(id,j.object([d.member("marks",j.array(paint))]));
}
fn validSwatch(q:Swatch)->Bool {
    let n=string_byte_len(q.name);
    if n<1||n>64||string_byte_len(q.color)!=7||bytes.byteAt(q.color,0)!=35 {return false;}
    var ok:Bool=true;
    for i in profile.indices(n) {
        let c=bytes.byteAt(q.name,i);
        ok=ok&&((c>=97&&c<=122)||(i>0&&(c==45||(c>=48&&c<=57))));
    }
    for i in profile.indices(6) {
        let b=bytes.byteAt(q.color,i+1);
        ok=ok&&((b>=48&&b<=57)||(b>=65&&b<=70)||(b>=97&&b<=102));
    }
    return ok;
}
fn paints(o:Options)->List<Swatch> {
    let ink=o.palette;
    let fill:List<Swatch>=if o.fill=="checker" {[ink.light,ink.dark]} else {if o.fill=="solid" {[ink.solid]} else {[]}};
    return if o.outline!="" {fill.concat([ink.outline])} else {fill};
}
fn colors(o:Options)->List<j.Member> {
    var entries:List<j.Member>=[];
    for q in paints(o) {
        if !t.contains(entries.map(fn(e)=>e.key),q.name) {entries=entries.concat([d.member(q.name,j.text(q.color))]);}
    }
    return entries;
}
fn paletteValid(o:Options)->Bool {
    let rows=paints(o);
    if o.fill=="checker"&&o.palette.light.name==o.palette.dark.name {return false;}
    return foldl(rows,true,fn(q)=>fn(ok)=>ok&&validSwatch(q)&&length(rows.filter(fn(v)=>v.name==q.name&&v.color!=q.color))==0);
}
fn document(o:Options,c:m.Rect,paint:Raster,ink:Raster)->j.Json {
    let palette=colors(o);
    var layers:List<j.Json>=[];
    var cels:List<j.Member>=[];
    if o.fill!="" {
        layers=[layer("uv-fill","UV chart fill")];
        cels=[cel("uv-fill",marks(paint.sites,c,o,if o.fill=="checker" {""} else {o.palette.solid.name}))];
    }
    if o.outline!="" {
        layers=layers.concat([layer("uv-outline","UV outlines")]);
        cels=cels.concat([cel("uv-outline",marks(ink.sites,c,o,o.palette.outline.name))]);
    }
    let frame=j.object([d.member("id",j.text("guide")),d.member("durationMs",number(100)),d.member("cels",j.object(cels))]);
    return j.object([d.member("format",j.text("ink-studio/pixel-art")),d.member("version",number(2)),d.member("width",number(c.w)),
        d.member("height",number(c.h)),d.member("pixelAspect",j.array([number(1),number(1)])),d.member("palette",j.object(palette)),
        d.member("layers",j.array(layers)),d.member("frames",j.array([frame]))]);
}
fn sheet(faces:List<u.Face>,overrideSize:Option<u.Atlas>)->Result<u.Atlas,String> {
    let sizes=faces.map(fn(f)=>f.atlas.fold(fn(a)=>u.atlas(a.width,a.height),fn(n)=>u.atlas(0,0)));
    let a=overrideSize.fold(fn(x)=>x,fn(n)=>sizes.at_or(0,u.atlas(0,0)));
    if a.width<1||a.width>4096||a.height<1||a.height>4096||
        (overrideSize==None&&length(sizes.filter(fn(x)=>x!=a))!=0) {return Err("Expected matching atlas dimensions");}
    return Ok(a);
}
fn validate(a:u.Atlas,o:Options)->Result<m.Rect,String> {
    let c=o.crop.fold(fn(x)=>x,fn(n)=>m.Rect{x:0,y:0,w:a.width,h:a.height});
    if c.w<1||c.h<1||c.w>512||c.h>512||c.x>4096||c.y>4096||c.x+c.w>a.width||c.y+c.h>a.height {return Err("Invalid atlas crop");}
    if (o.outline==""&&o.fill=="")||!t.contains(["","charts","faces"],o.outline)||!t.contains(["","solid","checker"],o.fill)||
        (o.fill=="checker"&&(o.size<1||o.size>512)) {return Err("Invalid UV guide style");}
    if !paletteValid(o) {return Err("Invalid or conflicting guide swatches");}
    return Ok(c);
}
pub fn guide(layout:u.Layout,selection:u.Selection,o:Options)->Result<Guide,String> {
    let selected=u.restore(layout,selection)?;
    if selected.domain!="faces"&&selected.domain!="islands" {return Err("Select faces or islands for the UV guide");}
    let faces=layout.faces.filter(fn(f)=>t.contains(selected.faces,f.id)&&(o.material==""||f.material==o.material));
    if length(faces)==0 {return Err("Expected a selected face on this material");}
    let ids=t.ordered(faces.map(fn(f)=>f.id));
    let a=sheet(faces,o.atlas)?;
    let c=validate(a,o)?;
    let paint=(if o.fill=="" {empty()} else {fill(layout,ids,a,c)})?;
    let ink=(if o.outline=="" {empty()} else {trace(sides(layout.edges,ids,o.outline),a,c)})?;
    return Ok(Guide{mesh:layout.mesh.id,revision:layout.revision,set:layout.set,options:o,document:document(o,c,paint,ink),atlas:a,crop:c,faces:ids,islands:u.unique(faces.map(fn(f)=>f.island)),
        materials:u.unique(faces.map(fn(f)=>f.material)),segments:ink.count,scanlines:paint.count,
        fillPixels:length(paint.sites),outlinePixels:length(ink.sites)});
}
