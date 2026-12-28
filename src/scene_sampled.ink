module Studio.SceneSampled;
import "geometry_sampled.ink" as g;
import "geometry_sampled_trace.ink" as ray;
import "geometry_sampled_tiles.ink" as tiles;
import "geometry_math.ink" as m;
import "rig.ink" as r;

// P.geometry.sampledSDF. The immutable lattice owns its acceleration
// structure. Camera-dependent 8x8 tile bounds are rebuilt per view.
record Field {grid:g.Grid,data:List<f64>,bricks:List<g.Brick>,tree:g.Tree,}
record Hit {distance:f64,point:r.Point,}
fn axis(n:u32,h:f64)->Bool {return n>=2&&n<=513&&h>=1e-6f64&&is_finite(h);}
fn brick(l:g.Layout,data:List<f64>)->g.Brick {
    var values:Buffer<f64>=Buffer.empty();
    for start in l.rows {
        for i in g.seq(l.pitch) {values=values.push(data.at_or(start+i,0f64));}
    }
    return g.Brick{start:l.start,size:l.size,pitch:l.pitch,plane:l.plane,data:values.freeze()};
}
pub fn sampledSDF(origin:r.Point,spacing:r.Point,shape:g.Index,values:List<f64>)->Result<Field,String> {
    if !axis(shape.x,spacing.x)||!axis(shape.y,spacing.y)||!axis(shape.z,spacing.z)||g.volume(shape)>2000000||length(values)!=g.volume(shape) {
        return Err("Sampled SDF needs bounded XYZ axes and one distance per lattice point");
    }
    if !foldl(values,true,fn(v)=>fn(ok)=>ok&&is_finite(f64_from_f32(f32_from_f64(v)))) {
        return Err("Sampled SDF distances must fit the finite float32 range");
    }
    let grid=g.grid(origin,spacing,shape);
    if !grid.valid {return Err("Sampled SDF extent is not representable");}
    let bricks=g.layouts(grid,0,grid.brickCount).map(fn(l)=>brick(l,values));
    let tree=g.tree(grid,g.classifyBricks(bricks));
    return Ok(Field{grid:grid,data:values,bricks:bricks,tree:tree});
}
fn corners(f:Field,p:g.Probe)->g.Cell {return g.corners(f.data,p.start,f.grid.pitch,f.grid.plane);}
pub fn sample(f:Field,at:r.Point)->f64 {
    let p=g.probe(f.grid,at);
    return g.value(corners(f,p),p.t);
}
pub fn differences(f:Field,at:r.Point,e:f64)->r.Point {
    let stencil=g.stencil(f.grid,at,e);
    if length(stencil)==1 {
        let p=stencil.at_or(0,g.Probe{start:0,t:r.zero()});
        return g.gradient(corners(f,p),p.t,f.grid.step,e);
    }
    return g.differences(stencil.map(fn(p)=>g.value(corners(f,p),p.t)));
}
fn advance(f:Field,q:ray.Ray,c:ray.Cursor,any:Bool)->ray.Cursor {
    let blank=g.Brick{start:g.index(0,0,0),size:g.index(0,0,0),pitch:0,plane:0,data:[]};
    return ray.traverse(f.grid,q,c,f.tree.spans.at_or(c.brick,1),f.bricks.at_or(c.brick,blank),any);
}
pub fn trace(f:Field,o:r.Point,d:r.Point,start:f64,end:f64,any:Bool)->f64 {
    let q=ray.ray(f.grid,o,d,start,end);
    let inf=f64_from_bits(9218868437227405312);
    if !q.span.valid||start>end {return inf;}
    let n=f.grid.size;
    let last=repeat_until(n.x+n.y+n.z+1,ray.begin(f.grid,q),fn(c)=>c.done,fn(i)=>fn(c)=>advance(f,q,c,any));
    return if last.hit {last.t} else {inf};
}
pub fn raycast(f:Field,o:r.Point,d:r.Point,limit:f64)->Result<Option<Hit>,String> {
    let axis=ray.direction(d);
    if !axis.valid||!is_finite(o.x)||!is_finite(o.y)||!is_finite(o.z)||!is_finite(limit)||limit<=0f64 {
        return Err("Sampled SDF ray needs finite XYZ, a nonzero direction and a positive distance");
    }
    let t=trace(f,o,axis.axis,0f64,limit,false);
    if !is_finite(t) {return Ok(None);}
    return Ok(Some(Hit{distance:t,point:ray.pointAt(o,axis.axis,t)}));
}
pub fn ranges(f:Field,pose:r.Transform,ortho:Bool,focal:f64,width:u32,height:u32)->Option<tiles.Tiles> {
    let camera=tiles.camera(pose.axes,pose.offset,ortho,focal,f64_from_u32(width),f64_from_u32(height));
    let active=f.bricks.map_indexed(fn(i)=>fn(b)=>if f.tree.spans.at_or(i,0)==1 {[b]} else {[]});
    var visible:Buffer<g.Brick>=Buffer.empty();
    for row in active {for b in row {visible=visible.push(b);}}
    let projection=tiles.project(f.grid,camera,tiles.boxes(visible.freeze(),f.tree.magnitude));
    if !projection.valid {return None;}
    return Some(tiles.ranges(camera.cols,0,camera.rows,projection.rects));
}
