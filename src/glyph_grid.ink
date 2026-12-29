module Studio.GlyphGrid;
import "rig.ink" as r;
import "porttype_grid.ink" as k;
import "noise.ink" as noise;
import "portcurve_cells.ink" as blockKernel;
import "glyph_rules.ink" as rules;
import "js_number.ink" as n;

// p85-glyph-grid.js. Cell, lock and obstacle lists use packed Z/Y/X
// order. Advance, edit and restore return a new value only on success.
enum Neighborhood {Default,Named(String),Offsets(List<List<f64>>),}
enum Initial {Fill(u32),Cells(List<u32>),}
record Options {
    width:u32,height:Option<u32>,depth:u32,lattice:Option<String>,states:Option<u32>,
    neighborhood:Neighborhood,boundary:String,seed:f64,initial:Initial,
    rule:rules.Rule,patterns:List<k.Pattern>,
}
record Layout {
    width:u32,height:u32,depth:u32,lattice:String,states:u32,
    periodic:Bool,offsets:List<r.Point>,seed:f64,rule:rules.Rule,
}
record Grid {
    layout:Layout,initial:List<u32>,cells:List<u32>,locked:List<u32>,blocked:List<u32>,
    tick:f64,revision:f64,patterns:List<k.Pattern>,links:List<f64>,
}
record Frame {
    width:u32,height:u32,states:u32,lattice:String,depth:u32,tick:f64,
    cells:List<u32>,locked:List<u32>,blocked:Option<List<u32>>,
}
record Edit {x:u32,y:u32,z:Option<u32>,state:Option<u32>,locked:Option<Bool>,blocked:Option<Bool>,}
record Roll {value:f64,state:u32,}
record Site {x:u32,y:u32,z:u32,random:Roll,}
record Context {x:u32,y:u32,z:u32,state:u32,neighbors:List<u32>,tick:f64,random:Roll,}

pub fn options(width:u32,height:u32)->Options {
    return Options{width:width,height:Some(height),depth:1,lattice:None,states:None,
        neighborhood:Neighborhood.Default,boundary:"empty",seed:0f64,initial:Initial.Fill(0),
        rule:rules.Rule.NoneSet,patterns:[]};
}
pub fn line(width:u32,code:u32)->Options {
    return Options{..options(width,1),height:None,rule:rules.elementary(code)};
}
pub fn pattern(values:List<u32>)->k.Pattern {return k.Pattern{cells:values,weight:1f64};}
pub fn change(x:u32,y:u32)->Edit {
    return Edit{x:x,y:y,z:None,state:None,locked:None,blocked:None};
}
fn zeroes(count:u32)->List<u32> {
    let out:Buffer<u32>=buffer_fill(count,0);
    return out.freeze();
}
fn bounded(x:f64)->Bool {
    return x>= -9007199254740991f64 && x<=9007199254740991f64 && floor(x)==x;
}
pub fn dimensions(w:u32,h:u32,d:u32,states:u32)->Bool {
    return w>0 && w<=1024 && h>0 && h<=1024 && d>0 && d<=1024 &&
        w*h*d<=65536 && states>=2 && states<=256;
}
pub fn packed(cells:List<u32>,size:u32,states:u32)->Bool {
    if length(cells)!=size {return false;}
    return fold_until(cells,true,fn(value)=>fn(valid)=>!valid,fn(value)=>fn(valid)=>valid && value<states);
}
fn size(l:Layout)->u32 {return l.width*l.height*l.depth;}
fn axis(x:f64,y:f64)->r.Point {return r.point(x,y,0f64);}
fn lineOffsets()->List<r.Point> {return [axis(-1f64,0f64),axis(1f64,0f64)];}
fn cube(rank:u32)->List<r.Point> {
    var offsets:Buffer<r.Point>=Buffer.empty();
    for z in 0..3 {
        for y in 0..3 {
            for x in 0..3 {
                let d:u32=choose(x==1,0,1)+choose(y==1,0,1)+choose(z==1,0,1);
                if d>0 && d<=rank {
                    offsets=offsets.push(r.point(f64_from_u32(x)-1f64,f64_from_u32(y)-1f64,f64_from_u32(z)-1f64));
                }
            }
        }
    }
    return offsets.freeze();
}
fn named(lattice:String,name:String)->List<r.Point> {
    if lattice=="voxel" {
        if name=="faces" {return cube(1);}
        if name=="edges" {return cube(2);}
        if name=="corners" {return cube(3);}
        return [];
    }
    if name=="line" {return lineOffsets();}
    if name=="cardinal" {return [axis(0f64,-1f64),axis(1f64,0f64),axis(0f64,1f64),axis(-1f64,0f64)];}
    if name=="hex" {
        return [axis(1f64,0f64),axis(1f64,-1f64),axis(0f64,-1f64),
            axis(-1f64,0f64),axis(-1f64,1f64),axis(0f64,1f64)];
    }
    if name=="moore" {
        return [axis(-1f64,-1f64),axis(0f64,-1f64),axis(1f64,-1f64),axis(-1f64,0f64),
            axis(1f64,0f64),axis(-1f64,1f64),axis(0f64,1f64),axis(1f64,1f64)];
    }
    return [];
}
fn custom(rows:List<List<f64>>,volume:Bool)->List<r.Point> {
    if length(rows)>32 {return [];}
    var out:List<r.Point>=[];
    var valid:Bool=true;
    for row in rows {
        valid=valid && length(row)==choose(volume,3,2);
        if valid {
            for v in row {valid=valid && v>= -16f64 && v<=16f64 && floor(v)==v;}
            let p=r.point(row.at_or(0,0f64),row.at_or(1,0f64),row.at_or(2,0f64));
            valid=valid && p!=r.zero();
            for previous in out {valid=valid && previous!=p;}
            out=out.concat([p]);
        }
    }
    return if valid {out} else {[]};
}
fn offsets(mode:Neighborhood,lattice:String)->List<r.Point> {
    let normal=if lattice=="voxel" {"corners"} else {if lattice=="square" {"moore"} else {lattice}};
    return match mode {
        Neighborhood.Default=>named(lattice,normal),
        Neighborhood.Named(name)=>named(lattice,name),
        Neighborhood.Offsets(rows)=>custom(rows,lattice=="voxel"),
    };
}
fn checkRule(l:Layout,rule:rules.Rule)->Result<Bool,String> {
    if rule==rules.Rule.NoneSet {return Err("Glyph grid: step needs a synchronous neighborhood or reversible block rule");}
    if !rules.valid(rule) {return Err("Glyph grid: invalid rule parameters or block permutation");}
    if !rules.accepts(rule,l.states) {return Err("Glyph grid: rule alphabet must match grid states");}
    if rules.line(rule) && (l.lattice=="voxel" || l.height!=1 || l.offsets!=lineOffsets()) {
        return Err("Glyph grid: elementary rules need one row with left and right neighbors in order");
    }
    if rules.block(rule) && (l.lattice!="square" || l.width<2 || l.height<2 ||
        rem_or(l.width,2,0)!=0 || rem_or(l.height,2,0)!=0) {
        return Err("Glyph grid: reversible blocks need an even square-lattice grid");
    }
    return Ok(true);
}
fn layout(o:Options)->Result<Layout,String> {
    let automatic=if o.depth>1 {"voxel"} else {if rules.line(o.rule) {"line"} else {"square"}};
    let lattice=o.lattice.fold(fn(s)=>s,fn(u)=>automatic);
    let h=o.height.fold(fn(v)=>v,fn(u)=>choose(lattice=="line",1,0));
    let states=o.states.fold(fn(v)=>v,fn(u)=>rules.states(o.rule));
    if !dimensions(o.width,h,o.depth,states) {return Err("Glyph grid: expected bounded dimensions and 2–256 states");}
    if (lattice!="square" && lattice!="hex" && lattice!="voxel" && lattice!="line") ||
        (lattice!="voxel" && o.depth!=1) || (lattice=="line" && h!=1) {
        return Err("Glyph grid: expected valid line, square, hex or voxel dimensions");
    }
    if !bounded(o.seed) || (o.boundary!="wrap" && o.boundary!="empty") {
        return Err("Glyph grid: expected a seed and valid boundary");
    }
    let directions=offsets(o.neighborhood,lattice);
    if length(directions)==0 {return Err("Glyph grid: expected distinct nonzero neighborhood offsets for the lattice");}
    let l=Layout{width:o.width,height:h,depth:o.depth,lattice:lattice,states:states,seed:o.seed,
        periodic:o.boundary=="wrap",offsets:directions,rule:o.rule};
    if o.rule!=rules.Rule.NoneSet {let valid=checkRule(l,o.rule)?;}
    return Ok(l);
}
fn remember(l:Layout,patterns:List<k.Pattern>)->Result<List<k.Pattern>,String> {
    if length(patterns)>32 || length(patterns)*size(l)>1048576 {
        return Err("Glyph grid: pattern memory exceeds its budget");
    }
    var issue:String="";
    for p in patterns {
        if issue=="" {
            if !(p.weight>=0f64 && p.weight<=1f64) {issue="Glyph grid: pattern weight must be in [0, 1]";}
            if issue=="" && length(p.cells)!=size(l) {issue="Glyph grid: expected one state per cell";}
            if issue=="" && !packed(p.cells,size(l),l.states) {issue="Glyph grid: cell state is outside the alphabet";}
        }
    }
    if issue!="" {return Err(issue);}
    return Ok(patterns);
}
fn initialized(l:Layout,cells:List<u32>,patterns:List<k.Pattern>)->Result<Grid,String> {
    if length(cells)!=size(l) {return Err("Glyph grid: expected one state per cell");}
    if !packed(cells,size(l),l.states) {return Err("Glyph grid: cell state is outside the alphabet");}
    let memories=remember(l,patterns)?;
    let empty=zeroes(size(l));
    return Ok(Grid{layout:l,initial:cells,cells:cells,locked:empty,blocked:empty,tick:0f64,revision:0f64,
        patterns:memories,links:[]});
}
pub fn create(o:Options)->Result<Grid,String> {
    let l=layout(o)?;
    let invalid=match o.initial {Initial.Fill(v)=>v>=l.states,Initial.Cells(list)=>false,};
    if invalid {return Err("Glyph grid: initial state is outside the alphabet");}
    let cells=match o.initial {
        Initial.Fill(v)=>buffer_fill(size(l),v).freeze(),
        Initial.Cells(values)=>values,
    };
    return initialized(l,cells,o.patterns);
}

// Hash the ASCII scope and the exact decimal tick separately. A tick can
// exceed 32 bits even though the generator has a 32-bit state.
fn scopeName(name:String,seed:f64)->u32 {
    var h:u32=n.uint32(seed);
    var i:u32=0;
    for unused in zeroes(string_byte_len(name)) {
        let c=string_byte_at(name,i).fold(fn(v)=>v,fn(u)=>0);
        h=(h ^ c)*16777619;
        i=i+1;
    }
    return h;
}
fn atTick(name:String,seed:f64,tick:f64)->f64 {
    var h:u32=scopeName(name,seed);
    var place:f64=1f64;
    while place*10f64<=tick limit 16 {place=place*10f64;}
    var rest:f64=tick;
    while place>=1f64 limit 16 {
        let digit=floor(rest/place);
        h=(h ^ (48+n.uint32(digit)))*16777619;
        rest=rest-place*digit;
        place=place/10f64;
    }
    return f64_from_u32(h);
}
fn roll(seed:u32)->Roll {
    let q=noise.range(noise.mulberry32(seed),0f64,1f64);
    return Roll{state:q.next.state,value:q.value};
}
pub fn next(draw:Roll)->Roll {return roll(draw.state);}
fn site(l:Layout,scope:u32,i:u32)->Site {
    let seed=scope ^ ((i+1)*2654435761);
    let y=quot_or(i,l.width,0);
    return Site{x:rem_or(i,l.width,0),y:rem_or(y,l.height,0),z:quot_or(y,l.height,0),
        random:roll(choose(seed==0,1,seed))};
}
pub fn createWith(o:Options,initial:fn(Site)->u32)->Result<Grid,String> {
    let l=layout(o)?;
    let scope=scopeName("glyph-grid/initial",o.seed);
    let values=zeroes(size(l)).map_indexed(fn(i)=>fn(v)=>initial(site(l,scope,i)));
    return initialized(l,values,o.patterns);
}
pub fn learn(g:Grid,patterns:List<k.Pattern>)->Result<Grid,String> {
    let memories=remember(g.layout,patterns)?;
    return Ok(Grid{..g,patterns:memories,revision:g.revision+1f64});
}
fn inside(l:Layout,x:u32,y:u32,z:u32)->Bool {return x<l.width && y<l.height && z<l.depth;}
fn index(l:Layout,x:u32,y:u32,z:u32)->u32 {return x+l.width*(y+l.height*z);}
pub fn get(g:Grid,x:u32,y:u32,z:u32)->Result<u32,String> {
    if !inside(g.layout,x,y,z) {return Err("Glyph grid: cell coordinates are out of bounds");}
    return Ok(g.cells.at_or(index(g.layout,x,y,z),0));
}
pub fn position(g:Grid,x:u32,y:u32,z:u32)->Result<r.Point,String> {
    if !inside(g.layout,x,y,z) {return Err("Glyph grid: cell coordinates are out of bounds");}
    if g.layout.lattice=="hex" {return Ok(k.hex(f64_from_u32(x),f64_from_u32(y)));}
    return Ok(r.point(f64_from_u32(x),f64_from_u32(y),f64_from_u32(z)));
}
fn writable(values:List<u32>)->Buffer<u32> {
    var copy:Buffer<u32>=Buffer.empty();
    for v in values {copy=copy.push(v);}
    return copy;
}
pub fn edit(g:Grid,changes:List<Edit>)->Result<Grid,String> {
    if length(changes)>65536 {return Err("Glyph grid: expected a bounded edit list");}
    if length(changes)==0 {return Ok(g);}
    let l=g.layout;
    var cells:Buffer<u32>=writable(g.cells);
    var locked:Buffer<u32>=writable(g.locked);
    var blocked:Buffer<u32>=writable(g.blocked);
    var valid:Bool=true;
    for v in changes {
        let z:u32=match v.z {Some(c)=>c,None=>0,};
        if !inside(l,v.x,v.y,z) || (v.z!=None && l.lattice!="voxel") ||
            (v.state==None && v.locked==None && v.blocked==None) ||
            v.state.fold(fn(c)=>c>=l.states,fn(u)=>false) {
            valid=false;
        }
        if valid {
            let i=index(l,v.x,v.y,z);
            let block:u32=match v.blocked {Some(b)=>choose(b,1,0),None=>blocked.at_or(i,0),};
            let pin:u32=match v.locked {Some(b)=>choose(b,1,0),None=>locked.at_or(i,0),};
            let state=match v.state {Some(c)=>c,None=>cells.at_or(i,0),};
            blocked=blocked.set(i,block);
            locked=locked.set(i,pin);
            cells=cells.set(i,choose(block==1,0,state));
        }
    }
    if !valid {return Err("Glyph grid: each edit needs valid coordinates and a state, lock or obstacle");}
    return Ok(Grid{..g,cells:cells.freeze(),locked:locked.freeze(),blocked:blocked.freeze(),revision:g.revision+1f64});
}
fn obstacles(bits:List<u32>)->Option<List<u32>> {
    let any=fold_until(bits,false,fn(bit)=>fn(found)=>found,fn(bit)=>fn(found)=>found || bit!=0);
    return if any {Some(bits)} else {None};
}
pub fn snapshot(g:Grid)->Frame {
    let l=g.layout;
    return Frame{width:l.width,height:l.height,depth:l.depth,lattice:l.lattice,states:l.states,tick:g.tick,
        cells:g.cells,locked:g.locked,blocked:obstacles(g.blocked)};
}
pub fn slice(g:Grid,z:u32)->Result<Frame,String> {
    let l=g.layout;
    if z>=l.depth {return Err("Glyph grid: slice coordinate is out of bounds");}
    let plane=l.width*l.height;
    let start=z*plane;
    return Ok(Frame{width:l.width,height:l.height,depth:1,lattice:"square",states:l.states,tick:g.tick,
        cells:g.cells.drop(start).take(plane),locked:g.locked.drop(start).take(plane),
        blocked:obstacles(g.blocked.drop(start).take(plane))});
}
pub fn restore(g:Grid,f:Frame)->Result<Grid,String> {
    let l=g.layout;
    if f.width!=l.width || f.height!=l.height || f.depth!=l.depth || f.states!=l.states ||
        f.lattice!=l.lattice || !bounded(f.tick) || f.tick<0f64 {
        return Err("Glyph grid: snapshot is incompatible");
    }
    let blocked=f.blocked.fold(fn(v)=>v,fn(u)=>zeroes(size(l)));
    if length(f.cells)!=size(l) || length(f.locked)!=size(l) || length(blocked)!=size(l) {
        return Err("Glyph grid: expected one state per cell");
    }
    if !packed(f.cells,size(l),l.states) || !packed(f.locked,size(l),2) || !packed(blocked,size(l),2) {
        return Err("Glyph grid: cell state is outside the alphabet");
    }
    var i:u32=0;
    let mask=buffer(blocked);
    var conflict:Bool=false;
    for value in f.cells {
        if value!=0 && mask.at_or(i,0)!=0 {conflict=true;}
        i=i+1;
    }
    if conflict {return Err("Glyph grid: snapshot has state in a blocked cell");}
    return Ok(Grid{..g,cells:f.cells,locked:f.locked,blocked:blocked,tick:f.tick,revision:g.revision+1f64});
}
pub fn reset(g:Grid)->Grid {
    let bits=zeroes(size(g.layout));
    return Grid{..g,cells:g.initial,locked:bits,blocked:bits,tick:0f64,revision:g.revision+1f64};
}

// Validate a complete batch before allocating a lookup or visiting a
// cell. Division avoids overflowing a u32 when steps * work is too large.
fn endTick(g:Grid,count:u32,work:u32,reverse:Bool)->Result<f64,String> {
    if count<1 || count>10000 || count>quot_or(32000000,work,0) {
        return Err("Glyph grid: updates exceed the step budget");
    }
    let steps=f64_from_u32(count);
    let end=if reverse {g.tick-steps} else {g.tick+steps};
    if end<0f64 || !bounded(end) {
        return Err("Glyph grid: updates would rewind before tick zero or exceed the tick range");
    }
    return Ok(end);
}
fn connected(g:Grid)->Grid {
    if length(g.links)>0 {return g;}
    let l=g.layout;
    let links=k.links(size(l),l.offsets,f64_from_u32(l.width),f64_from_u32(l.height),f64_from_u32(l.depth),l.periodic);
    return Grid{..g,links:links};
}
fn complete(g:Grid,cells:List<u32>,end:f64)->Grid {
    return Grid{..g,cells:cells,tick:end,revision:g.revision+1f64};
}
fn numbers(values:List<u32>)->List<f64> {return values.map(fn(v)=>f64_from_u32(v));}
fn words(values:List<f64>)->List<u32> {return values.map(fn(v)=>n.uint32(v));}
fn localBatch(g:Grid,count:u32,rule:k.Local)->Result<Grid,String> {
    let degree=length(g.layout.offsets);
    let end=endTick(g,count,size(g.layout)*(degree+1),false)?;
    let ready=connected(g);
    let locks=numbers(g.locked);
    let obstacles=numbers(g.blocked);
    var cells:List<f64>=numbers(g.cells);
    for unused in zeroes(count) {
        cells=k.step(cells,locks,obstacles,ready.links,degree,rule);
    }
    return Ok(complete(ready,words(cells),end));
}
fn blockBatch(g:Grid,count:u32,table:List<f64>,reverse:Bool)->Result<Grid,String> {
    let l=g.layout;
    let end=endTick(g,count,size(l),reverse)?;
    let values=words(table);
    let map=if reverse {blockKernel.inverse(values)} else {values};
    // Invert exactly the partition just applied, including on odd ticks.
    let phase=n.uint32(if reverse {g.tick-1f64} else {g.tick}) & 1;
    let config=blockKernel.Grid{w:l.width,h:l.height,d:l.depth};
    let result=blockKernel.blockRun(config,l.periodic,phase,count,map,g.cells,g.locked,g.blocked);
    return Ok(complete(g,result,end));
}
pub fn stepRule(g:Grid,count:u32,update:rules.Rule)->Result<Grid,String> {
    let valid=checkRule(g.layout,update)?;
    return match update {
        rules.Rule.Local(local)=>localBatch(g,count,local),
        rules.Rule.Block(table)=>blockBatch(g,count,table,false),
        rules.Rule.NoneSet=>Err("Glyph grid: missing rule"),
    };
}
pub fn step(g:Grid,count:u32)->Result<Grid,String> {return stepRule(g,count,g.layout.rule);}
pub fn backRule(g:Grid,count:u32,update:rules.Rule)->Result<Grid,String> {
    let valid=checkRule(g.layout,update)?;
    return match update {
        rules.Rule.Block(table)=>blockBatch(g,count,table,true),
        rules.Rule.Local(local)=>Err("Glyph grid: rewind needs a reversible block rule"),
        rules.Rule.NoneSet=>Err("Glyph grid: missing rule"),
    };
}
pub fn back(g:Grid,count:u32)->Result<Grid,String> {return backRule(g,count,g.layout.rule);}

// Build the previous generation once. An empty neighbor row marks a
// locked or blocked cell. All active neighborhoods have positive arity.
fn contexts(g:Grid,cells:List<u32>,generation:u32)->List<Context> {
    let tick=g.tick+f64_from_u32(generation)+1f64;
    let l=g.layout;
    let scope=n.uint32(atTick("glyph-grid/rule/",l.seed,tick));
    let degree=length(l.offsets);
    let locks=buffer(g.locked);
    let blocks=buffer(g.blocked);
    let links=buffer(g.links);
    let values=buffer(cells);
    var out:Buffer<Context>=Buffer.empty();
    var i:u32=0;
    for state in cells {
        var row:Buffer<u32>=Buffer.empty();
        if locks.at_or(i,0)==0 && blocks.at_or(i,0)==0 {
            var j:u32=i*degree;
            for offset in l.offsets {
                let other=u32_from_f64(links.at_or(j,-1f64)).fold(fn(q)=>q,fn(u)=>4294967295);
                row=row.push(values.at_or(other,0));
                j=j+1;
            }
        }
        let p=site(l,scope,i);
        out=out.push(Context{x:p.x,y:p.y,z:p.z,tick:tick,random:p.random,
            state:state,neighbors:row.freeze()});
        i=i+1;
    }
    return out.freeze();
}
record Batch {valid:Bool,values:Buffer<u32>,}
fn appendState(out:Batch,value:u32,states:u32)->Batch {
    return Batch{valid:value<states,values:out.values.push(value)};
}
fn validated(out:Batch)->List<u32> {
    return if out.valid {out.values.freeze()} else {[]};
}
// Validate once before planning any work. Keep the callback in a single
// higher-order function so two stepWith calls compose on the pinned compiler.
record Schedule {ready:Grid,end:f64,}
fn schedule(g:Grid,count:u32)->Result<Schedule,String> {
    let end=endTick(g,count,size(g.layout)*(length(g.layout.offsets)+1),false)?;
    return Ok(Schedule{ready:connected(g),end:end});
}
fn finishSteps(plan:Schedule,cells:List<u32>)->Result<Grid,String> {
    if length(cells)==0 {return Err("Glyph grid: a rule must return a valid cell state");}
    return Ok(complete(plan.ready,cells,plan.end));
}
pub fn stepWith(g:Grid,count:u32,update:fn(Context)->u32)->Result<Grid,String> {
    let plan=schedule(g,count)?;
    // A valid generation always has cells. The first invalid state
    // terminates this generation and prevents subsequent rule calls.
    let cells=repeat_until(count,g.cells,fn(values)=>length(values)==0,
        fn(i)=>fn(values)=>validated(fold_until(
            contexts(plan.ready,values,i),Batch{valid:true,values:Buffer.empty()},
            fn(c)=>fn(out)=>!out.valid,
            fn(c)=>fn(out)=>if out.valid {
                appendState(out,if length(c.neighbors)>0 {update(c)} else {c.state},g.layout.states)
            } else {out})));
    return finishSteps(plan,cells);
}
pub fn recall(g:Grid,count:u32,fraction:f64,temperature:f64)->Result<Grid,String> {
    if length(g.patterns)==0 || !(fraction>0f64 && fraction<=1f64 && temperature>=0f64 && temperature<=1f64) {
        return Err("Glyph grid: recall needs learned patterns, a positive fraction and temperature in [0, 1]");
    }
    let nCells=size(g.layout);
    let nPatterns=length(g.patterns);
    let work=nCells*(nPatterns+1)+n.uint32(ceil(f64_from_u32(nCells)*fraction))*(g.layout.states+nPatterns);
    let end=endTick(g,count,work,false)?;
    var cells:List<u32>=g.cells;
    var tick:f64=g.tick;
    for unused in zeroes(count) {
        tick=tick+1f64;
        let p=k.Recall{states:g.layout.states,temperature:temperature,fraction:fraction,
            seed:atTick("glyph-grid/recall/",g.layout.seed,tick)};
        cells=k.recall(cells,g.locked,g.blocked,g.patterns,p);
    }
    return Ok(complete(g,cells,end));
}
