module Studio.SurfaceNets;
import "rig.ink" as r;
import "std:binary64_decimal" as decimal;
import "geometry_live_surface.ink" as live;
import "geometry_math.ink" as m;
import "geometry_dual.ink" as d;
import "geometry_profile.ink" as poly;
import "geometry_hermite.ink" as h;

record Options {cell:f64,iso:f64,refine:u32,maxCells:u32,maxSamples:u32,topology:Bool,}
pub fn options(cell:f64,refine:u32)->Options {
    return Options{cell:cell,refine:refine,iso:0f64,maxCells:250000,maxSamples:3800000,topology:true};
}
record Surface {
    grid:d.Grid,points:List<r.Point>,normals:List<r.Point>,errors:List<f64>,active:List<d.Site>,
    quads:List<List<u32>>,triangles:List<List<u32>>,samples:u32,
}
// p75-regular-dual-surfaces. A lattice request uses integer coordinates
// instead of world bounds. The halo participates in fitting, even when
// only the interior owns faces. The original Surface stays compact.
record Bounds {min:r.Point,max:r.Point,}
record Request {
    bounds:Bounds,aligned:Bool,ownedEdges:Option<Bounds>,options:Options,
    captureField:Bool,crossingKeys:Bool,dualContour:Bool,
}
record Extraction {
    surface:Surface,fieldSamples:List<f64>,crossings:List<h.Hit>,crossingKeys:List<String>,
}
pub fn request(lo:r.Point,hi:r.Point,o:Options)->Request {
    return Request{bounds:Bounds{min:lo,max:hi},aligned:false,ownedEdges:None,options:o,
        captureField:false,crossingKeys:false,dualContour:false};
}
fn integer(n:f64)->Bool {return m.abs(n)<=9007199254740991f64&&floor(n)==n;}
fn integral(p:r.Point)->Bool {return integer(p.x)&&integer(p.y)&&integer(p.z);}
fn contains(a:Bounds,b:Bounds)->Bool {
    return integral(b.min)&&integral(b.max)&&d.owns(b.min,a.min,b.max)&&
        b.max.x<=a.max.x&&b.max.y<=a.max.y&&b.max.z<=a.max.z;
}
fn extent(x:f64)->Bool {return x>1e-7f64&&x<2e6f64;}
fn valid(size:r.Point,o:Options)->Bool {
    let bounds=extent(size.x)&&extent(size.y)&&extent(size.z);
    let budget=o.maxCells>0&&o.maxCells<=1000000&&o.maxSamples>0&&o.maxSamples<=14000000;
    return bounds&&budget&&is_finite(o.cell)&&o.cell>=1e-6f64&&is_finite(o.iso)&&o.refine<=8;
}
fn lattice(g:d.Grid)->List<r.Point> {
    if !g.valid {return [];}
    return poly.indices(g.samples).map(fn(k)=>d.world(g,d.site(g,k)));
}
fn validValues(values:List<f64>)->Bool {
    var ok:Bool=true;
    for x in values {ok=ok&&is_finite(x);}
    return ok;
}
fn corners(v:List<f64>,k:u32,width:u32,plane:u32)->List<f64> {
    let b=k+width;
    let c=k+plane;
    let e=b+plane;
    return [v.at_or(k,0f64),v.at_or(k+1,0f64),v.at_or(b,0f64),v.at_or(b+1,0f64),
        v.at_or(c,0f64),v.at_or(c+1,0f64),v.at_or(e,0f64),v.at_or(e+1,0f64)];
}
fn active(g:d.Grid,values:List<f64>)->List<d.Active> {
    let edges=h.edges();
    let xs=poly.indices(g.x.n);
    let ys=poly.indices(g.y.n);
    var cells:Buffer<d.Active>=Buffer.empty();
    for z in poly.indices(g.z.n) {
        for y in ys {
            for x in xs {
                let k=x+y*g.width+z*g.plane;
                let a=corners(values,k,g.width,g.plane);
                if d.mixed(a) {
                    let p=d.Site{x:x,y:y,z:z};
                    let hi=d.world(g,d.Site{x:x+1,y:y+1,z:z+1});
                    cells=cells.push(d.Active{site:p,slot:d.slot(g,p),lo:d.world(g,p),hi:hi,edges:d.crossings(g,k,a,edges)});
                }
            }
        }
    }
    return cells.freeze();
}
fn probes(g:d.Grid,p:r.Point)->List<h.Probe> {
    return h.probes(p,r.point(g.x.lo,g.y.lo,g.z.lo),r.point(g.x.hi,g.y.hi,g.z.hi),g.epsilon);
}
fn normal(probes:List<h.Probe>,values:List<f64>,e:d.Crossing)->r.Point {
    let pairs=probes.map_indexed(fn(i)=>fn(p)=>h.Pair{width:p.width,high:values.at_or(2*i,0f64),low:values.at_or(2*i+1,0f64)});
    return h.gradient(pairs,e.axis,e.inside);
}
// Cache both the Hermite hit and its insertion order. The first cell
// touching an edge determines its eventual position in the face stream.
record Cache {lookup:List<u32>,edges:List<d.Crossing>,}
fn unique(g:d.Grid,cells:List<d.Active>)->Cache {
    var lookup:Buffer<u32>=buffer_fill(g.samples*3,0);
    var edges:Buffer<d.Crossing>=Buffer.empty();
    var size:u32=0;
    for c in cells {
        for e in c.edges {
            if lookup.at_or(e.key,0)==0 {
                size=size+1;
                edges=edges.push(e);
                lookup=lookup.set(e.key,size);
            }
        }
    }
    return Cache{lookup:lookup.freeze(),edges:edges.freeze()};
}
record Hits {hits:List<h.Hit>,samples:u32,ok:Bool,}
record Trace {states:List<h.Crossing>,samples:u32,ok:Bool,}
fn refine(t:Trace,values:List<f64>,o:Options)->Trace {
    var count:u32=t.samples;
    var states:Buffer<h.Crossing>=Buffer.empty();
    var ok:Bool=t.ok;
    var i:u32=0;
    for state in t.states {
        if state.again {
            let v=values.at_or(i,0f64);
            count=count+1;
            ok=ok&&is_finite(v)&&count<=o.maxSamples;
            states=states.push(h.refine(state,v));
        } else {states=states.push(state);}
        i=i+1;
    }
    return Trace{states:states.freeze(),samples:count,ok:ok};
}
fn start(edges:List<d.Crossing>,g:d.Grid)->Trace {
    return Trace{states:edges.map(fn(e)=>h.start(e.a,e.b,e.da,e.db)),samples:g.samples,ok:true};
}
fn hit(e:d.Crossing,p:r.Point,g:d.Grid,values:List<f64>)->h.Hit {
    return h.Hit{p:p,n:normal(probes(g,p),values,e)};
}
fn requests(g:d.Grid,p:r.Point)->List<r.Point> {
    var out:Buffer<r.Point>=Buffer.empty();
    for v in probes(g,p) {out=out.push(v.high).push(v.low);}
    return out.freeze();
}
fn point(t:Trace,i:u32)->r.Point {
    return t.states.at_or(i,h.start(r.zero(),r.zero(),1f64,-1f64)).p;
}
fn collect(g:d.Grid,edges:List<d.Crossing>,t:Trace,values:List<List<f64>>)->Hits {
    if length(values)!=length(edges) {return Hits{hits:[],samples:t.samples+6*length(edges),ok:false};}
    var hits:Buffer<h.Hit>=Buffer.empty();
    var ok:Bool=t.ok;
    var i:u32=0;
    for e in edges {
        let v=values.at_or(i,[]);
        ok=ok&&validValues(v);
        hits=hits.push(hit(e,point(t,i),g,v));
        i=i+1;
    }
    return Hits{hits:hits.freeze(),samples:t.samples+6*i,ok:ok};
}
record Fits {fits:List<h.Fit>,slots:List<u32>,keys:List<d.Key>,samples:u32,}
fn fit(g:d.Grid,cells:List<d.Active>,cache:Cache,values:Hits,nets:Bool)->Fits {
    var slots:Buffer<u32>=buffer_fill(g.voxels,0);
    var fits:Buffer<h.Fit>=Buffer.empty();
    var id:u32=0;
    for cell in cells {
        let hits=cell.edges.map(fn(e)=>values.hits.at_or(cache.lookup.at_or(e.key,1)-1,h.Hit{p:r.zero(),n:r.zero()}));
        fits=fits.push(h.fit(hits,cell.lo,cell.hi,nets));
        slots=slots.set(cell.slot,id);
        id=id+1;
    }
    let keys=cache.edges.map(fn(e)=>d.Key{key:e.key,inside:e.inside});
    return Fits{fits:fits.freeze(),slots:slots.freeze(),keys:keys,samples:values.samples};
}
fn signedIndex(x:f64)->String {
    if x==0f64 {return "0";}
    return decimal.finite(x).fold(fn(v)=>v,fn(unit)=>"");
}
fn key(id:List<f64>)->String {
    var text:String=signedIndex(id.at_or(0,0f64));
    for i in 1..4 {text=string_concat(string_concat(text,"/"),signedIndex(id.at_or(i,0f64)));}
    return text;
}
fn topology(points:List<r.Point>,quads:List<List<u32>>)->List<List<u32>> {
    var tris:Buffer<List<u32>>=Buffer.empty();
    for ids in quads {
        let ps=ids.map(fn(i)=>points.at_or(i,r.zero()));
        for tri in h.triangles(ps,[]) {tris=tris.push(tri.map(fn(i)=>ids.at_or(i,0)));}
    }
    return tris.freeze();
}
fn assemble(g:d.Grid,cells:List<d.Active>,f:Fits,q:Request,hits:List<h.Hit>,samples:List<f64>)->Extraction {
    let points=f.fits.map(fn(v)=>v.point);
    let keys=if q.options.topology {f.keys} else {[]};
    let owned=q.ownedEdges.fold(fn(b)=>true,fn(unit)=>false);
    let bounds=q.ownedEdges.fold(fn(b)=>b,fn(unit)=>q.bounds);
    let faces=d.faces(g,keys,owned,bounds.min,bounds.max);
    let quads=faces.map(fn(face)=>face.slots.map(fn(i)=>f.slots.at_or(i,0)));
    let crossings=if owned {faces.map(fn(face)=>hits.at_or(face.index,h.Hit{p:r.zero(),n:r.zero()}))} else {[]};
    let names=if owned&&q.crossingKeys {faces.map(fn(face)=>key(face.id))} else {[]};
    let surface=Surface{grid:g,points:points,normals:f.fits.map(fn(v)=>v.normal),errors:f.fits.map(fn(v)=>v.error),
        active:cells.map(fn(v)=>v.site),quads:quads,triangles:topology(points,quads),samples:f.samples};
    return Extraction{surface:surface,crossings:crossings,crossingKeys:names,
        fieldSamples:if q.captureField {samples} else {[]}};
}
fn supplied(edges:List<d.Crossing>,t:Trace,gradient:fn(r.Point)->r.Point)->Hits {
    if !t.ok {return Hits{hits:[],samples:t.samples,ok:false};}
    var hits:Buffer<h.Hit>=Buffer.empty();
    var ok:Bool=true;
    var i:u32=0;
    for e in edges {
        let p=point(t,i);
        let v=gradient(p);
        ok=ok&&is_finite(v.x)&&is_finite(v.y)&&is_finite(v.z);
        hits=hits.push(h.Hit{p:p,n:h.normal(v,e.axis,e.inside)});
        i=i+1;
    }
    return Hits{hits:hits.freeze(),samples:t.samples,ok:ok};
}
fn prepare(q:Request)->Result<d.Grid,String> {
    let o=q.options;
    let a=q.bounds.min;
    let b=q.bounds.max;
    if q.aligned&&(!integral(a)||!integral(b)) {return Err("An aligned lattice needs integer XYZ bounds");}
    if q.ownedEdges.fold(fn(v)=>!q.aligned||!o.topology||!contains(q.bounds,v),fn(unit)=>false) {
        return Err("Owned dual edges need integer bounds within the extraction lattice");
    }
    let lo=if q.aligned {d.scale(a,o.cell)} else {a};
    let hi=if q.aligned {d.scale(b,o.cell)} else {b};
    if !valid(r.sub(hi,lo),o) {return Err("Invalid signed field bounds or resolution");}
    let g=d.grid(lo,hi,if q.aligned {a} else {r.zero()},if q.aligned {b} else {r.zero()},q.aligned,o.cell,o.maxCells,o.maxSamples);
    if !g.valid {return Err("Dual extraction exceeds its lattice budget");}
    return Ok(g);
}
fn refined(field:fn(r.Point)->f64,g:d.Grid,cache:Cache,o:Options)->Trace {
    let initial=start(cache.edges,g);
    return repeat_until(o.refine,initial,fn(t)=>!t.ok||length(t.states)==0,
        fn(i)=>fn(t)=>refine(t,t.states.map(fn(s)=>if s.again {field(s.p)-o.iso} else {0f64}),o));
}
fn result(v:Result<Extraction,String>)->Result<Surface,String> {
    return v.fold(fn(a)=>Ok(a.surface),fn(e)=>Err(e));
}
record Prepared {grid:d.Grid,error:String,q:Request,}
fn checked(q:Request)->Prepared {
    return prepare(q).fold(fn(g)=>Prepared{q:q,grid:g,error:""},
        fn(e)=>Prepared{q:q,grid:d.grid(r.zero(),r.zero(),r.zero(),r.zero(),true,1f64,0,0),error:e});
}
record Samples {values:List<f64>,cells:List<d.Active>,cache:Cache,error:String,}
fn sampled(a:Prepared,values:List<f64>)->Samples {
    if !a.grid.valid||!validValues(values) {
        let reason=if a.grid.valid {"Dual extraction field must be finite"} else {a.error};
        return Samples{values:[],cells:[],cache:Cache{lookup:[],edges:[]},error:reason};
    }
    let samples=d.normalize(values,a.grid.tolerance);
    let cells=active(a.grid,samples);
    return Samples{values:samples,cells:cells,cache:unique(a.grid,cells),error:""};
}
fn finish(g:d.Grid,q:Request,s:Samples,t:Trace,f:Hits,analytic:Bool)->Result<Extraction,String> {
    if s.error!="" {return Err(s.error);}
    if !t.ok||f.samples>q.options.maxSamples {return Err("Crossing sample budget exceeded");}
    if !f.ok {return Err(if analytic {"Surface normal callback must return a finite vector"} else {"Dual extraction field must be finite"});}
    let fitted=fit(g,s.cells,s.cache,f,!q.dualContour);
    return Ok(assemble(g,s.cells,fitted,q,f.hits,s.values));
}
// A normal callback is evaluated once per unique crossing and does not
// spend any of the signed field sample budget.
pub fn extractWithNormal(field:fn(r.Point)->f64,q:Request,gradient:fn(r.Point)->r.Point)->Result<Extraction,String> {
    let a=checked(q);
    let s=sampled(a,lattice(a.grid).map(fn(p)=>field(p)-q.options.iso));
    let t=refined(field,a.grid,s.cache,q.options);
    let f=supplied(s.cache.edges,t,gradient);
    return finish(a.grid,q,s,t,f,true);
}
fn normalsAt(g:d.Grid,t:Trace,o:Options)->List<List<r.Point>> {
    if !t.ok||t.samples+length(t.states)*6>o.maxSamples {return [];}
    return t.states.map(fn(s)=>requests(g,s.p));
}
fn complete(a:Prepared,s:Samples,t:Trace,reads:List<List<f64>>)->Result<Extraction,String> {
    let f=collect(a.grid,s.cache.edges,t,reads);
    return finish(a.grid,a.q,s,t,f,false);
}
// Keep the callback loops shallow in callers. Ink specializes functions
// that accept a field, including wrappers around these entrypoints.
pub fn extract(field:fn(r.Point)->f64,q:Request)->Result<Extraction,String> {
    let a=checked(q);
    let s=sampled(a,lattice(a.grid).map(fn(p)=>field(p)-q.options.iso));
    let t=refined(field,a.grid,s.cache,q.options);
    let reads=normalsAt(a.grid,t,q.options).map(fn(row)=>row.map(fn(p)=>field(p)-q.options.iso));
    return complete(a,s,t,reads);
}
pub fn surfaceNets(field:fn(r.Point)->f64,lo:r.Point,hi:r.Point,o:Options)->Result<Surface,String> {
    let a=checked(request(lo,hi,o));
    let s=sampled(a,lattice(a.grid).map(fn(p)=>field(p)-o.iso));
    let t=refined(field,a.grid,s.cache,o);
    let reads=normalsAt(a.grid,t,o).map(fn(row)=>row.map(fn(p)=>field(p)-o.iso));
    return result(complete(a,s,t,reads));
}
pub fn dualContour(field:fn(r.Point)->f64,lo:r.Point,hi:r.Point,o:Options)->Result<Surface,String> {
    let a=checked(Request{..request(lo,hi,o),dualContour:true});
    let s=sampled(a,lattice(a.grid).map(fn(p)=>field(p)-o.iso));
    let t=refined(field,a.grid,s.cache,o);
    let reads=normalsAt(a.grid,t,o).map(fn(row)=>row.map(fn(p)=>field(p)-o.iso));
    return result(complete(a,s,t,reads));
}

// The capillary bead renderer projects extracted positions to unit
// radius but preserves the fitted normals of the signed lattice.
pub fn packet(surface:Surface,unitRadius:Bool)->live.Packet {
    var vertices:Buffer<f32>=Buffer.empty();
    var indices:Buffer<u32>=Buffer.empty();
    var count:u32=0;
    for p in surface.points {
        let position=if unitRadius {m.unit(p)} else {p};
        let normal=surface.normals.at_or(count,r.zero());
        vertices=live.append(live.append(vertices,position),normal);
        count=count+1;
    }
    for tri in surface.triangles {
        for i in tri {indices=indices.push(i);}
    }
    let flat=indices.freeze();
    return live.Packet{vertices:vertices.freeze(),indices:flat,count:count,written:length(flat)};
}
