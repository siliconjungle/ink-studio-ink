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
// Fully occluded lamps produce no rectangle. An enclosed painted patch or
// a lamp whose entire reach is inside its emitting disc needs no ray pass.
fn needsFlux(mask:List<f64>,t:kernel.Tile,s:kernel.Lamp)->Bool {
    if !s.area&&s.reach>s.step&&s.reach>s.radius {return true;}
    var i:u32=0;
    var needed:Bool=false;
    for value in mask {
        if value==0f64&&!needed {
            let x=(t.ox+f64_from_u32(rem_or(i,t.size,0)))*s.step-s.x;
            let z=(t.oz+f64_from_u32(quot_or(i,t.size,0)))*s.step-s.z;
            needed=s.area||math.hypot_all([x,z])<s.reach;
        }
        i=i+1;
    }
    return needed;
}
fn shade(t:kernel.Tile,l:kernel.Layout,s:kernel.Lamp,mask:List<f64>)->List<f64> {
    var emits:Bool=false;
    for v in mask {emits=emits||v>0f64;}
    if !emits {return [];}
    let trace=needsFlux(mask,t,s);
    let field=kernel.Field{mask:mask,incoming:if trace {kernel.solve(mask,t.size)} else {[]},
        distance:if trace&&s.area {kernel.distance(mask,t.size,s.step)} else {[]}};
    let cols=angular.steps(t.width);
    var light:Buffer<f64>=Buffer.empty();
    var lit:Bool=false;
    for row in angular.steps(t.height) {
        for col in cols {
            let value=kernel.intensity(field,l,t,s,col,row);
            light=light.push(value);
            lit=lit||value>0f64;
        }
    }
    return if lit {light.freeze()} else {[]};
}
fn tiles(l:kernel.Layout,job:Projection,walls:List<kernel.Wall>)->List<kernel.Output> {
    if l.xMax-l.a>l.span||l.zMax-l.b>l.span {
        return kernel.project(l,job.lamp,job.terrain,walls);
    }
    let t=kernel.tile(l,l.a,l.b);
    let mask=kernel.raster(t,job.lamp,job.terrain,walls);
    let light=shade(t,l,job.lamp,mask);
    if length(light)==0 {return [];}
    return [kernel.Output{x:t.x,z:t.z,width:t.width,height:t.height,light:light}];
}
fn project(jobs:List<Projection>,walls:List<kernel.Wall>)->Result<List<Rectangle>,String> {
    var out:Buffer<Rectangle>=Buffer.empty();
    var valid:Bool=true;
    for job in jobs {
        let s=job.lamp;
        let layout=kernel.layout(s,job.box);
        valid=valid&&positive(s.reach)&&is_finite(s.y)&&validColour(job.colour)&&validLayout(layout);
        if valid {
            for t in tiles(layout,job,walls) {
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

// Resample once per trace. Neighbouring tiles then read identical edge
// values when the water level changes, without another transport solve.
pub fn resample(b:Bank,n:u32,paint:List<u32>,ground:List<f64>,receiver:u32,level:f64,rise:f64)->Result<List<f64>,String> {
    if n==0||!square(n,length(paint))||length(paint)!=length(ground)||!is_finite(level)||!is_finite(rise)||rise<0f64 {
        return Err("Invalid receiving surface");
    }
    let side=f64_from_u32(n);
    var values:Buffer<f64>=buffer_fill(length(paint),0f64);
    let x0=number.uint32(math.min(side,math.max(0f64,ceil(b.ox))));
    let z0=number.uint32(math.min(side,math.max(0f64,ceil(b.oz))));
    let span=(f64_from_u32(b.size)-1f64)*b.stride;
    let cols=angular.steps(number.uint32(math.max(0f64,math.min(side,ceil(b.ox+span))-f64_from_u32(x0))));
    let rows=angular.steps(number.uint32(math.max(0f64,math.min(side,ceil(b.oz+span))-f64_from_u32(z0))));
    for row in rows {
        let z=z0+row;
        for col in cols {
            let x=x0+col;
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
record Layer {values:List<f64>,gain:f64,}
pub fn intensity(layers:List<Layer>,k:u32)->f64 {
    var light:f64=0f64;
    for layer in layers {light=math.max(light,layer.values.at_or(k,0f64)*layer.gain);}
    return number.round(light/255f64);
}
