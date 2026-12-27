module Studio.SurfaceNets;
import "rig.ink" as r;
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
fn extent(x:f64)->Bool {return x>1e-7f64&&x<2e6f64;}
fn valid(size:r.Point,o:Options)->Bool {
    let bounds=extent(size.x)&&extent(size.y)&&extent(size.z);
    let budget=o.maxCells>0&&o.maxCells<=1000000&&o.maxSamples>0&&o.maxSamples<=14000000;
    return bounds&&budget&&is_finite(o.cell)&&o.cell>=1e-6f64&&is_finite(o.iso)&&o.refine<=8;
}
fn lattice(g:d.Grid)->List<r.Point> {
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
fn fit(g:d.Grid,cells:List<d.Active>,cache:Cache,values:Hits)->Fits {
    var slots:Buffer<u32>=buffer_fill(g.voxels,0);
    var fits:Buffer<h.Fit>=Buffer.empty();
    var id:u32=0;
    for cell in cells {
        let hits=cell.edges.map(fn(e)=>values.hits.at_or(cache.lookup.at_or(e.key,1)-1,h.Hit{p:r.zero(),n:r.zero()}));
        fits=fits.push(h.fit(hits,cell.lo,cell.hi,true));
        slots=slots.set(cell.slot,id);
        id=id+1;
    }
    let keys=cache.edges.map(fn(e)=>d.Key{key:e.key,inside:e.inside});
    return Fits{fits:fits.freeze(),slots:slots.freeze(),keys:keys,samples:values.samples};
}
fn assemble(g:d.Grid,cells:List<d.Active>,f:Fits,topology:Bool)->Surface {
    let points=f.fits.map(fn(v)=>v.point);
    let keys=if topology {f.keys} else {[]};
    var quads:Buffer<List<u32>>=Buffer.empty();
    var tris:Buffer<List<u32>>=Buffer.empty();
    for face in d.faces(g,keys,false,r.zero(),r.zero()) {
        let ids=face.slots.map(fn(i)=>f.slots.at_or(i,0));
        quads=quads.push(ids);
        let ps=ids.map(fn(i)=>points.at_or(i,r.zero()));
        for tri in h.triangles(ps,[]) {tris=tris.push(tri.map(fn(i)=>ids.at_or(i,0)));}
    }
    return Surface{grid:g,points:points,normals:f.fits.map(fn(v)=>v.normal),errors:f.fits.map(fn(v)=>v.error),
        active:cells.map(fn(v)=>v.site),quads:quads.freeze(),triangles:tris.freeze(),samples:f.samples};
}
pub fn surfaceNets(field:fn(r.Point)->f64,lo:r.Point,hi:r.Point,o:Options)->Result<Surface,String> {
    if !valid(r.sub(hi,lo),o) {return Err("Invalid signed field bounds or resolution");}
    let g=d.grid(lo,hi,r.zero(),r.zero(),false,o.cell,o.maxCells,o.maxSamples);
    if !g.valid {return Err("Dual extraction exceeds its lattice budget");}
    let values=lattice(g).map(fn(p)=>field(p)-o.iso);
    if !validValues(values) {return Err("Dual extraction field must be finite");}
    let cells=active(g,d.normalize(values,g.tolerance));
    let cache=unique(g,cells);
    var work:Trace=start(cache.edges,g);
    for j in poly.indices(o.refine) {
        let prior=work;
        let valuesAt=prior.states.map(fn(s)=>if s.again {field(s.p)-o.iso} else {0f64});
        work=refine(prior,valuesAt,o);
    }
    let t=work;
    if !t.ok||t.samples+length(cache.edges)*6>o.maxSamples {return Err("Crossing sample budget exceeded");}
    let reads=t.states.map(fn(s)=>requests(g,s.p).map(fn(p)=>field(p)-o.iso));
    let f=collect(g,cache.edges,t,reads);
    if !f.ok {return Err("Invalid or over-budget crossing sample");}
    return Ok(assemble(g,cells,fit(g,cells,cache,f),o.topology));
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
