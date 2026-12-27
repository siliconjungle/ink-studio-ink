module Studio.RenderLightField;
import "portlens_fieldsolve.ink" as angular;
import "portlens_bake.ink" as kernel;
import "js_math.ink" as math;
import "js_number.ink" as number;

fn positive(x:f64)->Bool {return is_finite(x)&&x>0f64;}
fn safe(x:f64)->Bool {return math.abs(x)<=9007199254740991f64&&floor(x)==x;}
fn square(n:u32,count:u32)->Bool {return f64_from_u32(n)*f64_from_u32(n)==f64_from_u32(count);}

// Row-major mask: -1 occludes, 0 transmits, 1 emits.
pub fn solve(mask:List<f64>,n:u32)->Result<List<f64>,String> {
    if n<2||n>128||!square(n,length(mask)) {return Err("Invalid light grid");}
    if (n & (n-1))!=0 {return Err("Invalid light grid");}
    return Ok(kernel.solve(mask,n));
}
pub fn distances(mask:List<f64>,n:u32,step:f64)->Result<List<f64>,String> {
    if n<2||!square(n,length(mask)) {return Err("Invalid distance grid");}
    if !positive(step) {return Err("Cell spacing must be finite and positive");}
    return Ok(kernel.distance(mask,n,step));
}

// Same field layout as RenderLightMap.Rectangle, in transport cells.
record Rectangle {
    x:f64,z:f64,width:u32,height:u32,y:f64,colour:List<f64>,light:List<f64>,index:Option<u32>,
}
record Source {index:Option<u32>,x:f64,y:f64,z:f64,radius:f64,reach:f64,colour:List<f64>,}
record Wall {x:f64,z:f64,u:f64,v:f64,r:f64,base:f64,top:f64,}
record Material {material:u32,colour:List<f64>,reach:f64,rise:f64,}
record Painted {n:u32,cell:f64,paint:List<u32>,ground:List<f64>,materials:List<Material>,}
record Projection {
    index:Option<u32>,colour:List<f64>,lamp:kernel.Lamp,box:kernel.Box,terrain:kernel.Terrain,
}
fn validColour(colour:List<f64>)->Bool {
    var valid:Bool=length(colour)==3;
    for c in colour {valid=valid&&is_finite(c)&&c>=0f64;}
    return valid;
}
fn empty()->kernel.Terrain {
    return kernel.Terrain{n:0f64,scale:1f64,level:0f64,rise:0f64,ground:[],match:[]};
}
fn wall(w:Wall)->kernel.Wall {
    return kernel.Wall{x:w.x,z:w.z,u:w.u,v:w.v,r:w.r,base:w.base,top:w.top};
}

fn validWall(w:Wall)->Bool {
    let start=is_finite(w.x)&&is_finite(w.z);
    let end=is_finite(w.u)&&is_finite(w.v);
    let height=is_finite(w.base)&&is_finite(w.top)&&w.base<=w.top;
    return start&&end&&height&&is_finite(w.r)&&w.r>=0f64;
}
fn validGrid(p:Painted)->Bool {
    return positive(p.cell)&&rem_or(p.n,2,0)==1&&square(p.n,length(p.paint))&&length(p.paint)==length(p.ground);
}
fn validLayout(l:kernel.Layout)->Bool {
    return !l.invalid&&safe(l.a)&&safe(l.b)&&safe(l.xMax)&&safe(l.zMax);
}
fn validSource(s:Source)->Bool {return is_finite(s.x)&&is_finite(s.z)&&positive(s.radius);}
fn point(s:Source,step:f64)->Projection {
    let lamp=kernel.Lamp{x:s.x,z:s.z,radius:s.radius,y:s.y,reach:s.reach,step:step,area:false};
    return Projection{index:s.index,colour:s.colour,lamp:lamp,box:kernel.center(s.x,s.z,step),terrain:empty()};
}
fn areas(initial:Buffer<Projection>,step:f64,p:Painted)->Buffer<Projection> {
    var jobs:Buffer<Projection>=initial;
    let scale=kernel.scale(p.cell,step);
    for s in p.materials {
        let terrain=kernel.Terrain{n:f64_from_u32(p.n),scale:scale,level:0f64,rise:s.rise,
            match:p.paint.map(fn(v)=>v==s.material),ground:p.ground};
        for pool in kernel.pools(terrain) {
            let lamp=kernel.Lamp{x:0f64,z:0f64,radius:0f64,y:pool.y,reach:s.reach,step:step,area:true};
            jobs=jobs.push(Projection{index:None,colour:s.colour,lamp:lamp,box:pool.box,
                terrain:kernel.Terrain{..terrain,level:pool.level}});
        }
    }
    return jobs;
}
fn project(jobs:List<Projection>,walls:List<kernel.Wall>)->Result<List<Rectangle>,String> {
    var out:Buffer<Rectangle>=Buffer.empty();
    var valid:Bool=true;
    for job in jobs {
        let s=job.lamp;
        let layout=kernel.layout(s,job.box);
        valid=valid&&positive(s.reach)&&is_finite(s.y)&&validColour(job.colour)&&validLayout(layout);
        if valid {
            for t in kernel.project(layout,s,job.terrain,walls) {
                out=out.push(Rectangle{x:t.x,z:t.z,width:t.width,height:t.height,y:s.y,
                    index:job.index,colour:job.colour,light:t.light});
            }
        }
    }
    if !valid {return Err("Invalid light height, colour, reach or grid bounds");}
    return Ok(out.freeze());
}

// Lamps are switchable by index. Painted surfaces follow them in material
// order, then in order of first encounter of each rounded height band.
pub fn bake(step:f64,sources:List<Source>,blockers:List<Wall>,painted:Option<Painted>)->Result<List<Rectangle>,String> {
    if !positive(step) {return Err("Light sampling step must be finite and positive");}
    var wallsOk:Bool=true;
    for w in blockers {wallsOk=wallsOk&&validWall(w);}
    if !wallsOk {return Err("Invalid light blocker");}
    return plan(step,sources,blockers.map(fn(w)=>wall(w)),painted);
}
fn plan(step:f64,sources:List<Source>,walls:List<kernel.Wall>,painted:Option<Painted>)->Result<List<Rectangle>,String> {
    var jobs:Buffer<Projection>=Buffer.empty();
    var pointsOk:Bool=true;
    for s in sources {
        pointsOk=pointsOk&&validSource(s);
        jobs=jobs.push(point(s,step));
    }
    if !pointsOk {return Err("Invalid source position or radius");}
    let p=painted.fold(fn(v)=>v,fn(unit)=>Painted{n:1,cell:step,paint:[0],ground:[0f64],materials:[]});
    if !validGrid(p) {return Err("Painted surfaces need matching odd square grids");}
    if !positive(kernel.scale(p.cell,step)) {return Err("Invalid paint spacing in samples");}
    var riseOk:Bool=true;
    for s in p.materials {riseOk=riseOk&&is_finite(s.rise)&&s.rise>=0f64;}
    if !riseOk {return Err("Invalid surface height tolerance");}
    return project(areas(jobs,step,p).freeze(),walls);
}

// Bank coordinates and capsule endpoints are in terrain cells. Radius,
// step and reach are in world units. Each patch has its own moving level.
record Block {x:f64,z:f64,u:f64,v:f64,radius:f64,}
// SlateBankLight.cell maps a world-space segment to terrain indices.
// The solver converts its physical radius using each patch's own stride.
pub fn bankBlock(n:u32,step:f64,x:f64,z:f64,u:f64,v:f64,radius:f64)->Block {
    let center=(f64_from_u32(n)-1f64)*0.5f64;
    return Block{x:center+x/step,z:center+z/step,u:center+u/step,v:center+v/step,radius:radius};
}
// Editor translation keeps the vector to the far end, including for a
// reversed segment. Point obstacles have a zero vector.
pub fn moveBlock(b:Block,n:u32,step:f64,x:f64,z:f64,radius:f64)->Block {
    let anchor=bankBlock(n,step,x,z,x,z,radius);
    return Block{..anchor,u:anchor.x+(b.u-b.x),v:anchor.z+(b.v-b.z)};
}
record Bank {size:u32,ox:f64,oz:f64,stride:f64,light:List<f64>,}
pub fn bank(n:u32,step:f64,patches:List<List<u32>>,blocks:List<Block>,reach:f64,decay:f64)->Result<List<Bank>,String> {
    if n==0||!positive(step)||!positive(reach)||!is_finite(decay)||decay<0f64 {
        return Err("Invalid bank grid or attenuation");
    }
    if !safe(kernel.reach(reach,step)) {return Err("Bank reach exceeds the sample grid");}
    let side=f64_from_u32(n);
    var valid:Bool=true;
    for patch in patches {
        valid=valid&&length(patch)>0;
        for k in patch {valid=valid&&f64_from_u32(k)<side*side;}
    }
    if !valid {return Err("Empty or out-of-bounds emitting patch");}
    let walls=blocks.map(fn(w)=>kernel.Block{x:w.x,z:w.z,u:w.u,v:w.v,radius:w.radius});
    var result:Buffer<Bank>=Buffer.empty();
    for patch in patches {
        let cells=patch.map(fn(k)=>f64_from_u32(k));
        let b=kernel.bank(cells,side,step,reach,decay,walls);
        result=result.push(Bank{size:b.size,ox:b.ox,oz:b.oz,stride:b.stride,light:b.light});
    }
    return Ok(result.freeze());
}
pub fn shore(n:u32,step:f64,patches:List<List<u32>>,blocks:List<Block>)->Result<List<Bank>,String> {
    return bank(n,step,patches,blocks,6f64,0.43f64);
}

fn lerp(a:f64,b:f64,t:f64)->f64 {return a*(1f64-t)+b*t;}
// Last row and column supply the upper neighbour, never the lower one.
pub fn sample(b:Bank,x:f64,z:f64)->f64 {
    if b.size<2||!positive(b.stride)||!square(b.size,length(b.light)) {return 0f64;}
    let a=(x-b.ox)/b.stride;
    let c=(z-b.oz)/b.stride;
    let end=f64_from_u32(b.size-1);
    if !(a>=0f64&&a<end&&c>=0f64&&c<end) {return 0f64;}
    let i=number.uint32(floor(a)+floor(c)*f64_from_u32(b.size));
    let u=a-floor(a);
    let lo=lerp(b.light.at_or(i,0f64),b.light.at_or(i+1,0f64),u);
    let hi=lerp(b.light.at_or(i+b.size,0f64),b.light.at_or(i+b.size+1,0f64),u);
    return number.round(lerp(lo,hi,c-floor(c)));
}

record Footprint {x0:u32,z0:u32,cols:List<u32>,rows:List<u32>,}
fn footprint(b:Bank,n:u32)->Footprint {
    let side=f64_from_u32(n);
    let x0=number.uint32(math.min(side,math.max(0f64,ceil(b.ox))));
    let z0=number.uint32(math.min(side,math.max(0f64,ceil(b.oz))));
    let span=(f64_from_u32(b.size)-1f64)*b.stride;
    let cols=angular.steps(number.uint32(math.max(0f64,math.min(side,ceil(b.ox+span))-f64_from_u32(x0))));
    let rows=angular.steps(number.uint32(math.max(0f64,math.min(side,ceil(b.oz+span))-f64_from_u32(z0))));
    return Footprint{x0:x0,z0:z0,cols:cols,rows:rows};
}
// Two independently drained pools on a single height band. Pack their
// unscaled samples for a shader that applies gain per vertex at draw time.
// All cells outside the supplied exclusions must be receiving paving.
fn channel(data:Buffer<u32>,n:u32,b:Bank,weight:u32)->Buffer<u32> {
    let region=footprint(b,n);
    var out:Buffer<u32>=data;
    for row in region.rows {
        let z=region.z0+row;
        for col in region.cols {
            let x=region.x0+col;
            let k=z*n+x;
            let value=sample(b,f64_from_u32(x),f64_from_u32(z));
            let prior=out.at_or(k,0);
            out=out.set(k,prior+weight*(number.uint32(value)&255));
        }
    }
    return out;
}
pub fn pavingPair(n:u32,low:Bank,high:Bank,excluded:List<u32>)->List<u32> {
    if n==0||n>65535 {return [];}
    let blank:Buffer<u32>=buffer_fill(n*n,0);
    let first=channel(blank,n,low,1);
    var out:Buffer<u32>=channel(first,n,high,256);
    for k in excluded {
        if k<n*n {out=out.set(k,0);}
    }
    return out.freeze();
}

// Resample once per trace. Neighbouring tiles then read identical edge
// values when the water level changes, without another transport solve.
pub fn resample(b:Bank,n:u32,paint:List<u32>,ground:List<f64>,receiver:u32,level:f64,rise:f64)->Result<List<f64>,String> {
    if n==0||!square(n,length(paint))||length(paint)!=length(ground)||!is_finite(level)||!is_finite(rise)||rise<0f64 {
        return Err("Invalid receiving surface");
    }
    let region=footprint(b,n);
    var values:Buffer<f64>=buffer_fill(length(paint),0f64);
    for row in region.rows {
        let z=region.z0+row;
        for col in region.cols {
            let x=region.x0+col;
            let k=z*n+x;
            if paint.at_or(k,0)==receiver&&math.abs(ground.at_or(k,0f64)-level)<=rise {
                values=values.set(k,sample(b,f64_from_u32(x),f64_from_u32(z)));
            }
        }
    }
    return Ok(values.freeze());
}
pub fn gain(depth:f64,drop:f64)->f64 {
    return if depth>0f64 {number.round(255f64*(1f64-drop/depth))} else {255f64};
}
// Keep the same channel order as pavingPair. Quantize the two gains
// before packing heights for the water mesh, as SlateBankLight does.
pub fn bankGains(lowDepth:f64,lowDrop:f64,highDepth:f64,highDrop:f64)->u32 {
    let lo=number.uint32(gain(lowDepth,lowDrop))&255;
    let hi=number.uint32(gain(highDepth,highDrop))&255;
    return lo+256*hi;
}
record Layer {values:List<f64>,gain:f64,}
pub fn intensity(layers:List<Layer>,k:u32)->f64 {
    var light:f64=0f64;
    for layer in layers {light=math.max(light,layer.values.at_or(k,0f64)*layer.gain);}
    return number.round(light/255f64);
}

// SlateBankLight.install uses the first cell of each connected patch as
// its water level. Keep these bytes through a drain or refill. Only the
// gain changes until a blocker moves.
fn sampled(values:List<f64>)->Result<Layer,String> {
    return Ok(Layer{values:values,gain:255f64});
}
fn invalidLayer(message:String)->Result<Layer,String> {return Err(message);}
pub fn paving(b:Bank,n:u32,paint:List<u32>,ground:List<f64>,receiver:u32,patch:List<u32>)->Result<Layer,String> {
    let first=patch.at_or(0,length(ground));
    if first>=length(ground) {return Err("Missing water level for emitting patch");}
    return resample(b,n,paint,ground,receiver,ground.at_or(first,0f64),1.48f64).fold(
        fn(values)=>sampled(values),fn(e)=>invalidLayer(e));
}
// Surface position word at a paving vertex. A previously illuminated
// vertex must lose its high bits when the last contributing pool drains.
pub fn surfaceWord(previous:f64,layers:List<Layer>,k:u32)->f64 {
    let low=number.remainder(previous,2f64);
    let value=intensity(layers,k);
    return if value>0f64 {low+2f64*(8192f64+value)} else {low};
}

// Two independent bank layers share one word. Match SlateBankLight.update:
// multiply and take the maximum per paving vertex, round to a byte, then
// interpolate along the terrain triangles. Never blend gains across pools.
graphics {
    fn bankBytes(word:u32)->Vec2<f32> {
        return Vec2<f32>(f32(word&255u),f32((word>>8u)&255u));
    }
    fn bankVertex(word:u32,gain:Vec2<f32>)->f32 {
        let v=bankBytes(word)*gain;
        return floor(max(v.x,v.y)/255.0+0.5)/255.0;
    }
    fn bankTriangle(a:u32,b:u32,c:u32,d:u32,gains:u32,t:Vec2<f32>)->f32 {
        let gain=bankBytes(gains);
        let x=bankVertex(b,gain);
        let y=bankVertex(c,gain);
        if t.x+t.y<1.0 {
            let start=bankVertex(a,gain);
            return start+(x-start)*t.x+(y-start)*t.y;
        }
        let last=bankVertex(d,gain);
        return last+(y-last)*(1.0-t.x)+(x-last)*(1.0-t.y);
    }
}
