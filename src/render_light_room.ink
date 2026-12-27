module Studio.RenderLightRoom;
import "render_light_field.ink" as field;
import "render_light_map.ink" as colour;
import "js_math.ink" as math;

// One immutable snapshot of the last accepted job. Pass that snapshot
// again if a newer job was cancelled. A hidden emitter can own no tiles
// and still owns a switch. Paint is always projected after the switches.
record Keeper {
    step:f64,sources:List<field.Source>,walls:List<field.Wall>,tiles:List<field.Rectangle>,
}
pub fn empty()->Keeper {return Keeper{step:0f64,sources:[],walls:[],tiles:[]};}

// SlateRoomLight.near, including grazing contact in both height bands.
// The loose blocker may be removed, moved or restored in this update.
pub fn near(b:field.Wall,s:field.Source)->Bool {
    let pad=b.r+s.reach;
    let across=s.x>=math.min(b.x,b.u)-pad&&s.x<=math.max(b.x,b.u)+pad;
    let along=s.z>=math.min(b.z,b.v)-pad&&s.z<=math.max(b.z,b.v)+pad;
    return across&&along&&b.base<=s.y+0.42f64&&b.top>=s.y-0.72f64;
}
// Painted emitters can occupy any cell. For isolated point sources,
// retain a capsule if either end or the span overlaps any source band.
pub fn occluders(walls:List<field.Wall>,sources:List<field.Source>,painted:Bool)->List<field.Wall> {
    if painted {return walls;}
    var out:Buffer<field.Wall>=Buffer.empty();
    for b in walls {
        var hit:Bool=false;
        for s in sources {hit=hit || near(b,s);}
        if hit {out=out.push(b);}
    }
    return out.freeze();
}
fn missing(a:List<field.Wall>,b:List<field.Wall>)->List<field.Wall> {
    var lost:Buffer<field.Wall>=Buffer.empty();
    for wall in a {
        var present:Bool=false;
        for other in b {present=present||other==wall;}
        if !present {lost=lost.push(wall);}
    }
    return lost.freeze();
}
fn valid(points:List<field.Source>)->Bool {
    var ok:Bool=true;
    for s in points {
        let count=length(points.filter(fn(p)=>p.index==s.index));
        ok=ok&&count==1&&s.index.fold(fn(i)=>true,fn(unit)=>false);
    }
    return ok;
}
fn affected(prior:Keeper,s:field.Source,moved:List<field.Wall>)->Bool {
    var found:Bool=false;
    for p in prior.sources {found=found||s==p;}
    if !found {return true;}
    var hit:Bool=false;
    for b in moved {hit=hit||near(b,s);}
    return hit;
}
fn changed(prior:Keeper,step:f64,points:List<field.Source>,walls:List<field.Wall>)->List<field.Source> {
    if step!=prior.step {return points;}
    let moves:List<field.Wall>=if walls==prior.walls {[]} else {missing(walls,prior.walls).concat(missing(prior.walls,walls))};
    return points.filter(fn(s)=>affected(prior,s,moves));
}
fn replaced(s:field.Source,subset:List<field.Source>)->Bool {
    var fresh:Bool=false;
    for p in subset {fresh=fresh||p.index==s.index;}
    return fresh;
}
// Reassemble in source order for colour saturation and equal brightness
// ties. A retraced source with no returned tiles erases its old image.
fn accept(next:Keeper,subset:List<field.Source>,fresh:List<field.Rectangle>)->Result<Keeper,String> {
    var tiles:Buffer<field.Rectangle>=Buffer.empty();
    for s in next.sources {
        let pool=if replaced(s,subset) {fresh} else {next.tiles};
        for b in pool {
            if b.index==s.index {tiles=tiles.push(b);}
        }
    }
    for b in fresh {
        if b.index.fold(fn(i)=>false,fn(unit)=>true) {tiles=tiles.push(b);}
    }
    return Ok(Keeper{..next,tiles:tiles.freeze()});
}
fn failure(message:String)->Result<Keeper,String> {return Err(message);}
// Invoke on geometry edits. Lighting switches alone use colour.mix.
pub fn update(prior:Keeper,step:f64,points:List<field.Source>,walls:List<field.Wall>,painted:Option<field.Painted>)->Result<Keeper,String> {
    if !valid(points) {return Err("Room lamps require unique switch indices");}
    let subset=changed(prior,step,points,walls);
    let next=Keeper{step:step,sources:points,walls:walls,tiles:prior.tiles};
    return field.bake(step,subset,walls,painted).fold(fn(bs)=>accept(next,subset,bs),fn(e)=>failure(e));
}
pub fn rectangle(b:field.Rectangle)->colour.Rectangle {
    return colour.Rectangle{x:b.x,z:b.z,y:b.y,width:b.width,height:b.height,colour:b.colour,light:b.light,index:b.index};
}
pub fn install(map:colour.LightMap,room:Keeper)->Result<colour.LightMap,String> {
    if map.step!=room.step {return Err("Room and light map steps differ");}
    return colour.install(map,room.tiles.map(fn(b)=>rectangle(b)));
}

// A view can skip lamps across a portal, but local switches must remain
// dense, even when a selected lamp is completely covered by a blocker.
pub fn visible(map:colour.LightMap,room:Keeper,points:List<field.Source>)->Result<colour.LightMap,String> {
    if map.step!=room.step {return Err("Room and light map steps differ");}
    var tiles:Buffer<colour.Rectangle>=Buffer.empty();
    var i:u32=0;
    for s in points {
        for b in room.tiles {
            if b.index==s.index {tiles=tiles.push(colour.Rectangle{..rectangle(b),index:Some(i)});}
        }
        i=i+1;
    }
    for b in room.tiles {
        if b.index.fold(fn(k)=>false,fn(unit)=>true) {tiles=tiles.push(rectangle(b));}
    }
    return colour.install(map,tiles.freeze());
}
pub fn unseen(prior:Keeper,points:List<field.Source>)->List<field.Source> {
    let none:List<field.Wall>=[];
    return points.filter(fn(s)=>affected(prior,s,none));
}
// Point-only pages accumulate visited lamps while the occluders stay
// fixed. On a geometry change, defer work on out-of-view lights until
// they return. update still retains unaffected visible rectangles.
pub fn visit(prior:Keeper,step:f64,points:List<field.Source>,walls:List<field.Wall>)->Result<Keeper,String> {
    if prior.step!=step||prior.walls!=walls {return update(prior,step,points,walls,None);}
    let extra=unseen(prior,points);
    if length(extra)==0 {return Ok(prior);}
    let kept=prior.sources.filter(fn(s)=>!replaced(s,extra));
    return update(prior,step,kept.concat(extra),walls,None);
}
