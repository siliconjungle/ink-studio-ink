module Studio.GlyphGridTests;
import "../src/glyph_grid.ink" as g;
import "../src/glyph_rules.ink" as rules;
import "../src/porttype_grid.ink" as k;
import "../src/js_number.ink" as n;

// The original glyph-grid.test.js cases at ee23e527. The initial, fifth
// and noisy states below were also read from KIT.glyphGrid in that tree.
fn yes(value:Result<Bool,String>)->Bool {return value.fold(fn(ok)=>ok,fn(error)=>false);}
fn lit(cells:List<u32>)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for state in cells {
        if state!=0 {out=out.push(i);}
        i=i+1;
    }
    return out.freeze();
}
fn blink()->Result<List<List<u32>>,String> {
    let o=g.Options{..g.options(5,5),rule:rules.life()};
    let grid=g.createWith(o,fn(p)=>choose(p.y==2 && p.x>=1 && p.x<=3,1,0))?;
    let a=g.step(grid,1)?;
    let b=g.step(a,1)?;
    let pinned=g.edit(b,[g.Edit{..g.change(2,1),locked:Some(true)}])?;
    let last=g.step(pinned,1)?;
    let value=g.get(last,2,1,0)?;
    return Ok([lit(a.cells),lit(b.cells),[value],lit(last.cells)]);
}
fn copyRight(boundary:String)->Result<List<u32>,String> {
    let q=g.Options{..g.options(3,1),boundary:boundary,initial:g.Initial.Cells([1,0,1]),
        neighborhood:g.Neighborhood.Offsets([[1f64,0f64]])};
    let start=g.create(q)?;
    let after=g.stepWith(start,1,fn(c)=>c.neighbors.at_or(0,0))?;
    return Ok(after.cells);
}
fn test_synchronous_neighborhood_edges_and_pins()->Bool {
    let trace=blink().fold(fn(rows)=>rows,fn(e)=>[]);
    let wrap=copyRight("wrap").fold(fn(values)=>values,fn(e)=>[]);
    let empty=copyRight("empty").fold(fn(values)=>values,fn(e)=>[]);
    return trace.at_or(0,[])==[7,12,17] && trace.at_or(1,[])==[11,12,13] &&
        trace.at_or(2,[])==[0] && trace.at_or(3,[])==[12,17] && wrap==[0,1,1] && empty==[0,1,0];
}
fn randomNeighbor(c:g.Context)->u32 {
    let j=n.uint32(floor(c.random.value*f64_from_u32(length(c.neighbors))));
    return c.neighbors.at_or(j,0);
}
fn randomSteps(q:g.Grid,count:u32)->Result<g.Grid,String> {
    return g.stepWith(q,count,fn(c)=>randomNeighbor(c));
}
fn branching(q:g.Grid)->Result<Bool,String> {
    let original=g.snapshot(q);
    let bad=g.edit(q,[g.Edit{..g.change(2,1),state:Some(3)},g.Edit{..g.change(8,2),state:Some(1)}]);
    let after=randomSteps(q,5)?;
    let restored=g.restore(after,original)?;
    let again=randomSteps(restored,5)?;
    return Ok(yes(splitReplay(q,after,again)) &&
        bad.fold(fn(t)=>false,fn(e)=>e=="Glyph grid: each edit needs valid coordinates and a state, lock or obstacle") &&
        q.revision==0f64 && q.tick==0f64 && g.snapshot(q)==original &&
        original.cells==[4,4,4,4,1,3,1,4,2,2,2,2,4,2,3,4,3,3,4,0]);
}
fn splitReplay(q:g.Grid,after:g.Grid,again:g.Grid)->Result<Bool,String> {
    let original=g.snapshot(q);
    let first=randomSteps(q,1)?;
    let split=randomSteps(first,4)?;
    let reset=g.reset(again);
    return Ok(first.cells==[4,0,0,0,2,1,4,4,2,4,1,4,2,3,0,2,3,4,0,0] &&
        after.cells==[0,4,0,0,2,0,0,2,0,0,0,2,0,0,0,0,0,0,2,0] && after.tick==5f64 &&
        after.revision==1f64 && again.revision==3f64 && split.revision==2f64 && reset.revision==4f64 &&
        g.snapshot(after)==g.snapshot(again) && g.snapshot(after)==g.snapshot(split) && g.snapshot(reset)==original);
}
fn test_seeded_branch_and_atomic_rejection()->Bool {
    let original=g.Options{..g.options(5,4),states:Some(5),seed:14f64};
    let seed=g.createWith(original,fn(p)=>n.uint32(floor(p.random.value*5f64)));
    let failed=seed.fold(fn(q)=>g.stepWith(q,2,fn(c)=>choose(c.tick==1f64,4,5)),fn(e)=>Err(e));
    return failed.fold(fn(v)=>false,fn(e)=>e=="Glyph grid: a rule must return a valid cell state") &&
        seed.fold(fn(q)=>yes(branching(q)),fn(e)=>false);
}
fn damaged()->Result<g.Grid,String> {
    let a:List<u32>=[1,2,1,2,1,2,1,2,1,2,1,2];
    let b:List<u32>=[3,1,3,1,3,1,3,1,3,1,3,1];
    let q=g.Options{..g.options(6,2),states:Some(4),seed:2f64,initial:g.Initial.Cells(a),
        patterns:[g.pattern(a),k.Pattern{cells:b,weight:0.1f64}]};
    let start=g.create(q)?;
    return g.edit(start,[g.Edit{..g.change(0,0),state:Some(3),locked:Some(true)},
        g.Edit{..g.change(3,1),state:Some(0)},g.Edit{..g.change(4,0),state:Some(0)}]);
}
fn remembered()->Result<g.Frame,String> {
    let first=damaged()?;
    let recovered=g.recall(first,9,0.38f64,0f64)?;
    let again=g.restore(recovered,g.snapshot(first))?;
    let replay=g.recall(again,9,0.38f64,0f64)?;
    if g.snapshot(recovered)!=g.snapshot(replay) {return Err("inconsistent replay");}
    let cleared=g.learn(replay,[])?;
    if g.recall(cleared,1,1f64,0f64).fold(fn(t)=>true,fn(e)=>false) {return Err("accepted empty memory");}
    return Ok(g.snapshot(recovered));
}
fn test_addressed_recall_keeps_locked_evidence()->Bool {
    let frame=remembered();
    let cells=frame.fold(fn(x)=>x.cells,fn(e)=>[]);
    let locked=frame.fold(fn(x)=>x.locked,fn(e)=>[]);
    return cells==[3,2,1,2,1,2,1,2,1,2,1,2] && locked.at_or(0,0)==1 &&
        frame.fold(fn(x)=>x.tick==9f64,fn(e)=>false);
}
fn noisy()->Result<Bool,String> {
    let q=damaged()?;
    let repaired=g.recall(q,9,0.38f64,0f64)?;
    let input=g.edit(repaired,[g.Edit{..g.change(1,0),blocked:Some(true)},g.Edit{..g.change(3,1),locked:Some(true)}])?;
    let a=g.recall(input,1,0.54f64,0.77f64)?;
    let b=g.recall(a,1,0.54f64,0.77f64)?;
    let c=g.recall(b,1,0.54f64,0.77f64)?;
    let batch=g.recall(input,3,0.54f64,0.77f64)?;
    return Ok(a.cells==[3,0,0,2,3,2,1,2,1,2,1,2] && b.cells==[3,0,0,2,3,2,1,0,3,2,1,2] &&
        c.cells==[3,0,1,2,1,2,1,2,3,2,1,2] && g.snapshot(c)==g.snapshot(batch) &&
        c.revision==batch.revision+2f64 && g.snapshot(c).blocked==Some([0,1,0,0,0,0,0,0,0,0,0,0]));
}
fn test_temperature_and_partial_sweeps_exclude_obstacles()->Bool {return yes(noisy());}

fn composed()->Result<Bool,String> {
    let q=g.Options{..g.options(3,1),initial:g.Initial.Cells([1,0,1]),
        boundary:"wrap",neighborhood:g.Neighborhood.Offsets([[1f64,0f64]])};
    let grid=g.create(q)?;
    let first=g.stepWith(grid,1,fn(c)=>c.neighbors.at_or(0,0))?;
    let last=g.stepWith(first,1,fn(c)=>if c.x==0 {1} else {c.neighbors.at_or(0,0)})?;
    return Ok(first.cells==[0,1,1] && last.cells==[1,1,0] && last.tick==2f64 && last.revision==2f64);
}
fn test_two_inline_rules_in_one_function()->Bool {return yes(composed());}
