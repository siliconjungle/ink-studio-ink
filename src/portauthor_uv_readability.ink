module Studio.AuthorUVReadability;
import "portauthor_uv.ink" as u;
import "portauthor_uv_model.ink" as model;
import "portauthor_uv_solve.ink" as s;
import "portauthor_topology.ink" as t;
import "portmesh_core.ink" as k;
import "portsky_order.ink" as order;
import "geometry_profile.ink" as p;
import "geometry_math.ink" as g;
import "rig.ink" as r;

// Unlike an atlas pick, density uses texel cell widths, not the distance
// between first and last centers. Neighbors may cross a triangle diagonal
// only while the native source face remains the same.
record Size {width:u32,height:u32,}
record Feature {id:String,faces:List<String>,minPixels:Option<Size>,minTexelsPerPixel:Option<f64>,}
record Bounds {x:u32,y:u32,width:u32,height:u32,}
record Summary {feature:Feature,pixels:u32,bounds:Option<Bounds>,samples:u32,p10:Option<f64>,p50:Option<f64>,ready:Bool,}
record Report {grid:Size,atlas:Size,features:List<Summary>,}
record Source {face:String,uv:List<k.UV>,}
record Pixel {face:String,point:k.UV,}
fn empty()->Pixel {return Pixel{face:"",point:s.zero()};}
fn sample(source:Source,w:r.Point,size:Size)->Pixel {
    let x=f64_from_u32(size.width);
    let y=f64_from_u32(size.height);
    let a=s.mul(k.uvAt(source.uv,0),w.x);
    let b=s.mul(k.uvAt(source.uv,1),w.y);
    let c=s.mul(k.uvAt(source.uv,2),w.z);
    return Pixel{face:source.face,point:s.xy(a.x*x+b.x*x+c.x*x,a.y*y+b.y*y+c.y*y)};
}
fn source(layout:u.Layout,tri:u.Triangle,ids:List<String>)->Source {
    return Source{face:tri.face,uv:s.row(layout,ids,[],tri).uv};
}
fn pixels(a:model.Model,f:model.Frame,size:Size)->List<Pixel> {
    let ids=a.layout.corners.map(fn(c)=>c.id);
    let rows=a.triangles.map(fn(tri)=>source(a.layout,tri,ids));
    let missing=Source{face:"",uv:[]};
    return p.indices(length(f.surface)).map(fn(i)=>model.lookup(a,f,i).fold(
        fn(j)=>sample(rows.at_or(j,missing),f.weights.at_or(i,r.zero()),size),fn(n)=>empty()));
}
fn adjacent(ps:List<Pixel>,i:u32,coord:u32,limit:u32,step:u32)->Option<k.UV> {
    let q=ps.at_or(i,empty());
    if coord+1<limit&&ps.at_or(i+step,empty()).face==q.face {return Some(s.sub(ps.at_or(i+step,empty()).point,q.point));}
    if coord>0&&ps.at_or(i-step,empty()).face==q.face {return Some(s.sub(ps.at_or(i-step,empty()).point,q.point));}
    return None;
}
fn minimum(x:k.UV,y:k.UV)->f64 {
    let det=x.x*y.y-x.y*y.x;
    let trace=x.x*x.x+x.y*x.y+y.x*y.x+y.y*y.y;
    let larger=(trace+sqrt(r.max(0f64,trace*trace-4f64*det*det)))/2f64;
    return if larger==0f64 {0f64} else {g.abs(det)/sqrt(larger)};
}
fn weight(ps:List<Pixel>,i:u32,size:Size)->Option<f64> {
    let dx=adjacent(ps,i,rem_or(i,size.width,0),size.width,1);
    let dy=adjacent(ps,i,quot_or(i,size.width,0),size.height,size.width);
    return dx.fold(fn(x)=>dy.map(fn(y)=>minimum(x,y)),fn(n)=>None);
}
fn quantile(values:List<f64>,indices:List<u32>,scale:f64)->Option<f64> {
    if length(values)==0 {return None;}
    let i=g.unsigned(floor(f64_from_u32(length(values)-1)*scale));
    return Some(values.at_or(indices.at_or(i,0),0f64));
}
fn summarize(feature:Feature,n:u32,b:Bounds,values:List<f64>)->Summary {
    let indices=order.sortedIndices(values,p.indices(length(values)));
    let p10=quantile(values,indices,0.1f64);
    let p50=quantile(values,indices,0.5f64);
    let large=feature.minPixels.fold(fn(z)=>b.width>=z.width&&b.height>=z.height,fn(none)=>true);
    let dense=feature.minTexelsPerPixel.fold(fn(x)=>p10.fold(fn(v)=>v>=x,fn(z)=>false),fn(z)=>true);
    return Summary{feature:feature,pixels:n,bounds:if n==0 {None} else {Some(b)},samples:length(values),p10:p10,p50:p50,ready:n>0&&large&&dense};
}
fn extent(indices:List<u32>,grid:Size)->Bounds {
    if length(indices)==0 {return Bounds{x:0,y:0,width:0,height:0};}
    var left:u32=grid.width;
    var top:u32=grid.height;
    var right:u32=0;
    var bottom:u32=0;
    for i in indices {
        let x=rem_or(i,grid.width,0);
        let y=quot_or(i,grid.width,0);
        if x<left {left=x;}
        if x>=right {right=x+1;}
        if y<top {top=y;}
        if y>=bottom {bottom=y+1;}
    }
    return Bounds{x:left,y:top,width:right-left,height:bottom-top};
}
fn measure(ps:List<Pixel>,grid:Size,feature:Feature,indices:List<u32>)->Summary {
    var values:Buffer<f64>=Buffer.empty();
    for i in indices {
        let density=weight(ps,i,grid);
        if density!=None {values=values.push(density.fold(fn(v)=>v,fn(z)=>0f64));}
    }
    return summarize(feature,length(indices),extent(indices,grid),values.freeze());
}
fn evaluate(ps:List<Pixel>,grid:Size,features:List<Feature>)->Result<List<Summary>,String> {
    var out:Buffer<Summary>=Buffer.empty();
    var work:u32=0;
    let indices=p.indices(length(ps));
    for q in features {
        if work<=16000000 {
            let ids=indices.filter(fn(i)=>t.contains(q.faces,ps.at_or(i,empty()).face));
            work=work+length(ids);
            if work<=16000000 {out=out.push(measure(ps,grid,Feature{..q,faces:u.unique(q.faces)},ids));}
        }
    }
    if work>16000000 {return Err("Readability crosses too many overlapping feature groups");}
    return Ok(out.freeze());
}
fn valid(q:Feature,faces:List<String>)->Bool {
    return length(q.faces)>0&&foldl(q.faces,true,fn(id)=>fn(ok)=>ok&&t.contains(faces,id))&&
        q.minPixels.fold(fn(z)=>z.width>0&&z.height>0,fn(n)=>true)&&q.minTexelsPerPixel.fold(fn(x)=>x>0f64&&is_finite(x),fn(n)=>true);
}
pub fn readability(a:model.Model,f:model.Frame,atlas:Size,features:List<Feature>)->Result<Report,String> {
    if !model.valid(f,true)||length(f.surface)==0||length(f.surface)>1048576||length(features)==0||length(features)>128||
        atlas.width<8||atlas.height<8||atlas.width>4096||atlas.height>4096 {return Err("Invalid native frame, feature count or atlas");}
    if !t.unique(features.map(fn(q)=>q.id))||!foldl(features,true,fn(q)=>fn(ok)=>ok&&valid(q,a.layout.keys.faces)) {
        return Err("Expected distinct named features and existing faces");
    }
    let grid=Size{width:f.width,height:f.height};
    let ps=pixels(a,f,atlas);
    let rows=evaluate(ps,grid,features)?;
    return Ok(Report{grid:grid,atlas:atlas,features:rows});
}
