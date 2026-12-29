module Studio.GlyphLatticeTests;
import "../src/glyph_grid.ink" as g;
import "../src/glyph_rules.ink" as rules;
import "../src/porttype_grid.ink" as k;
import "../src/rig.ink" as r;

// KIT.glyphGrid.create and KIT.cellular.create are the same function at
// ee23e527. Exercise the shared lattice cases via the glyph-grid API.
fn ok(value:Result<Bool,String>)->Bool {return value.fold(fn(b)=>b,fn(e)=>false);}
fn population(values:List<u32>)->u32 {
    var total:u32=0;
    for n in values {total=total+n;}
    return total;
}
fn centerAfter(code:u32,i:u32)->Result<u32,String> {
    let input=[quot_or(i,4,0),quot_or(i,2,0)&1,i&1];
    let q=g.create(g.Options{..g.line(3,code),initial:g.Initial.Cells(input)})?;
    if q.layout.lattice!="line" {return Err("expected a line");}
    let next=g.step(q,1)?;
    return g.get(next,1,0,0);
}
fn truth(code:u32,values:List<u32>)->Bool {
    var valid:Bool=true;
    for i in 0..8 {
        let center=centerAfter(code,i).fold(fn(v)=>v,fn(e)=>2);
        valid=valid && center==values.at_or(i,0);
    }
    return valid;
}
fn line()->Result<List<u32>,String> {
    let q=g.createWith(g.line(9,90),fn(p)=>choose(p.x==4,1,0))?;
    let next=g.step(q,2)?;
    return Ok(next.cells);
}
fn test_inferred_line_and_elementary_truth_tables()->Bool {
    let cells=line().fold(fn(values)=>values,fn(e)=>[]);
    return cells==[0,0,1,0,0,0,1,0,0] && truth(30,[0,1,1,1,1,0,0,0]) &&
        truth(90,[0,1,0,1,1,0,1,0]) && truth(110,[0,1,1,1,0,1,1,0]);
}
fn brain()->Result<Bool,String> {
    let q=g.Options{..g.options(5,5),rule:rules.brain(2)};
    let start=g.createWith(q,fn(p)=>choose(p.y==2 && (p.x==1 || p.x==3),1,0))?;
    let a=g.step(start,1)?;
    let b=g.step(a,1)?;
    let c=g.step(b,1)?;
    return Ok(start.layout.states==3 && a.cells.at_or(12,0)==1 && b.cells.at_or(12,0)==2 &&
        c.cells.at_or(12,1)==0);
}
fn chargeCycle()->Result<Bool,String> {
    let charge=k.Charge{threshold:2f64,gain:2f64,leak:1f64,refractory:1f64,recovery:1f64};
    let e=g.create(g.Options{..g.options(5,1),lattice:Some("line"),initial:g.Initial.Cells([0,1,2,3,4]),rule:rules.excitable(charge)})?;
    let f=g.step(e,1)?;
    let last=g.step(f,3)?;
    return Ok(e.layout.states==5 && f.cells==[0,2,3,4,0] && last.cells==[4,0,0,0,0]);
}
fn temporary()->Result<Bool,String> {
    let wrap=g.create(g.Options{..g.options(3,1),neighborhood:g.Neighborhood.Named("line"),
        initial:g.Initial.Cells([0,3,0]),rule:rules.cyclic(4,2)})?;
    let advanced=g.step(wrap,1)?;
    let kept=g.stepRule(wrap,1,rules.counts([1],[1]))?;
    return Ok(advanced.cells==[0,0,0] && kept.cells==[1,0,1] &&
        kept.layout.rule==wrap.layout.rule);
}
fn test_cyclic_brain_charge_and_temporary_rule()->Bool {return ok(brain()) && ok(chargeCycle()) && ok(temporary());}
fn spread(q:g.Options)->Result<g.Grid,String> {
    let a=g.createWith(q,fn(p)=>choose(p.x==2 && p.y==2 && (q.depth==1 || p.z==2),1,0))?;
    return spreadOnce(a);
}
fn anyNeighbors(c:g.Context)->u32 {return choose(population(c.neighbors)>0,1,0);}
fn spreadOnce(a:g.Grid)->Result<g.Grid,String> {
    return g.stepWith(a,1,fn(c)=>anyNeighbors(c));
}
fn adjacent(hex:g.Grid,p:Vec2<u32>,center:r.Point)->Result<Bool,String> {
    let q=g.position(hex,p.x,p.y,0)?;
    let state=g.get(hex,p.x,p.y,0)?;
    let distance=r.magnitude(r.sub(center,q));
    return Ok(state==1 && distance>=0.999999999999f64 && distance<=1.000000000001f64);
}
fn selectedNeighbor(grid:g.Grid,i:u32)->Result<g.Grid,String> {
    return g.stepWith(grid,1,fn(c)=>c.neighbors.at_or(i,0));
}
fn axial()->Result<Bool,String> {
    let q=g.options(5,5);
    let square=spread(g.Options{..q,neighborhood:g.Neighborhood.Named("cardinal")})?;
    let hex=spread(g.Options{..q,lattice:Some("hex")})?;
    let center=g.position(hex,2,2,0)?;
    let expected:List<Vec2<u32>>=[vec2(3,2),vec2(3,1),vec2(2,1),vec2(1,2),vec2(1,3),vec2(2,3)];
    var correct:Bool=true;
    for p in expected {
        correct=correct && ok(adjacent(hex,p,center));
    }
    return Ok(correct && population(square.cells)==4 && population(hex.cells)==6 &&
        g.restore(hex,g.snapshot(square)).fold(fn(v)=>false,fn(e)=>true));
}
fn hexSeam()->Result<Bool,String> {
    let seed=g.createWith(g.Options{..g.options(5,4),lattice:Some("hex"),boundary:"wrap"},
        fn(p)=>choose(p.x==0 && p.y==3,1,0))?;
    let wrapped=selectedNeighbor(seed,1)?;
    let value=g.get(wrapped,4,0,0)?;
    return Ok(value==1);
}
fn test_axial_hex_order_cardinal_and_wrapping()->Bool {return ok(axial()) && ok(hexSeam());}
fn voxel(name:String,total:u32)->Result<Bool,String> {
    let o=g.Options{..g.options(5,5),depth:5,neighborhood:g.Neighborhood.Named(name)};
    let q=spread(o)?;
    let face=g.get(q,2,2,3)?;
    let edge=g.get(q,3,3,2)?;
    let corner=g.get(q,3,3,3)?;
    let center=g.get(q,2,2,2)?;
    return Ok(q.layout.lattice=="voxel" && population(q.cells)==total && face==1 && center==0 &&
        edge==choose(total>=18,1,0) && corner==choose(total==26,1,0));
}
fn test_voxel_faces_edges_and_corners()->Bool {
    return ok(voxel("faces",6)) && ok(voxel("edges",18)) && ok(voxel("corners",26));
}
fn volume()->Result<Bool,String> {
    let o=g.Options{..g.options(4,3),depth:5,boundary:"wrap",
        neighborhood:g.Neighborhood.Offsets([[0f64,0f64,-1f64]])};
    let seed=g.createWith(o,fn(p)=>choose(p.z==4,1,0))?;
    let q=selectedNeighbor(seed,0)?;
    let first=g.get(q,0,0,0)?;
    let last=g.get(q,0,0,4)?;
    let pos=g.position(q,2,1,3)?;
    return Ok(first==1 && last==0 && pos==r.point(2f64,1f64,3f64) && population(q.cells)==12);
}
fn test_custom_voxel_offsets_wrap_depth()->Bool {return ok(volume());}
fn small()->Result<Bool,String> {
    let grid=g.createWith(g.Options{..g.options(4,4),boundary:"wrap",rule:rules.rotate(1)},
        fn(p)=>choose(p.x==0 && p.y==0,1,0))?;
    let one=g.step(grid,1)?;
    let two=g.step(one,1)?;
    let back=g.back(two,2)?;
    return Ok(one.cells.at_or(1,0)==1 && two.cells.at_or(13,0)==1 &&
        g.snapshot(back)==g.snapshot(grid) && back.tick==0f64 &&
        g.back(back,1).fold(fn(v)=>false,fn(e)=>true));
}
fn test_odd_and_even_partition_reversal()->Bool {return ok(small());}
fn digest(values:List<u32>)->u32 {
    var h:u32=2166136261;
    for word in values {h=(h ^ word)*16777619;}
    return h;
}
fn gas(boundary:String,expected:u32)->Result<Bool,String> {
    let o=g.Options{..g.options(8,6),boundary:boundary,seed:174f64,rule:rules.gas()};
    let grid=g.createWith(o,fn(p)=>choose(p.random.value<0.45f64,1,0))?;
    let first=g.edit(grid,[g.Edit{..g.change(0,0),locked:Some(true)},g.Edit{..g.change(4,5),locked:Some(true)}])?;
    let future=g.step(first,17)?;
    let past=g.back(future,17)?;
    let restored=g.restore(past,g.snapshot(future))?;
    let again=g.back(restored,17)?;
    return Ok(digest(first.cells)==3883046377 && digest(future.cells)==expected && population(first.cells)==population(future.cells) &&
        g.snapshot(first)==g.snapshot(past) && g.snapshot(again)==g.snapshot(first));
}
fn test_gas_pinned_edges()->Bool {return ok(gas("empty",3252023865));}
fn test_gas_pinned_wrap()->Bool {return ok(gas("wrap",915859931));}
