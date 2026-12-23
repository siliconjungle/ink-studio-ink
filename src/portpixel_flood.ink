module StudioPortPixelFlood;

record Grid { w:u32,h:u32, }
record Query { grid:Grid,flags:List<u32>,colors:List<i32>,diagonal:Bool,noise:Bool, }
record Region { seen:Buffer<u32>,queue:Buffer<u32>,cursor:u32,edge:Bool, }
fn add(q:Query,old:Region,pos:u32,valid:Bool,color:i32)->Region {
    if !valid || q.flags.at_or(pos,0)==0 || old.seen.at_or(pos,0)!=0 || q.colors.at_or(pos,0)!=color { return old; }
    return Region{..old,seen:old.seen.set(pos,1),queue:old.queue.push(pos)};
}
fn expand(q:Query,old:Region)->Region {
    let pos=old.queue.at_or(old.cursor,0);
    let w=q.grid.w;
    let x=rem_or(pos,w,0);
    let y=quot_or(pos,w,0);
    let color=q.colors.at_or(pos,0);
    let left=x>0;
    let right=x+1<w;
    let top=y>0;
    let bottom=y+1<q.grid.h;
    let base=Region{..old,cursor:old.cursor+1,edge:old.edge || !(left && right && top && bottom)};
    if q.noise { return noise_neighbors(q,base,pos,color,left,right,top,bottom); }
    let a=add(q,base,if left { pos-1 } else { 0 },left,color);
    let b=add(q,a,pos+1,right,color);
    let c=add(q,b,if top { pos-w } else { 0 },top,color);
    let d=add(q,c,pos+w,bottom,color);
    if !q.diagonal { return d; }
    return diagonals(q,d,pos,color,left,right,top,bottom);
}
// The noise scan stops once a fifth site is queued. Studio visits the
// positive directions first, which affects which sites the next seed sees.
fn noise_neighbors(q:Query,old:Region,pos:u32,color:i32,left:Bool,right:Bool,top:Bool,bottom:Bool)->Region {
    let a=add(q,old,pos+1,right,color);
    let b=add(q,a,if left { pos-1 } else { 0 },left,color);
    let c=add(q,b,pos+q.grid.w,bottom,color);
    return add(q,c,if top { pos-q.grid.w } else { 0 },top,color);
}
fn diagonals(q:Query,old:Region,pos:u32,color:i32,left:Bool,right:Bool,top:Bool,bottom:Bool)->Region {
    let w=q.grid.w;
    let a=add(q,old,if top && left { pos-w-1 } else { 0 },top && left,color);
    let b=add(q,a,if top { pos-w+1 } else { 0 },top && right,color);
    let c=add(q,b,pos+w-1,bottom && left,color);
    return add(q,c,pos+w+1,bottom && right,color);
}
fn visit(q:Query,seen:Buffer<u32>,pos:u32)->Region {
    let seed=Region{seen:seen.set(pos,1),queue:buffer([pos]),cursor:0,edge:false};
    return repeat_until(length(q.flags),seed,fn(s)=>s.cursor>=s.queue.len() || (q.noise && s.queue.len()>4),fn(i)=>fn(s)=>expand(q,s));
}
record Marked { mask:List<u32>,count:u32, }
fn keep(kind:String,edge:Bool,size:u32,limit:f64)->Bool {
    if kind=="background" { return edge; }
    if kind=="pocket" { return !edge && f64_from_u32(size)<=limit; }
    if kind=="noise" { return size<=3; }
    return size>=6;
}
pub fn connected(g:Grid,flags:List<u32>,colors:List<i32>,kind:String,limit:f64)->Marked {
    let q=Query{grid:g,flags:flags,colors:colors,diagonal:kind=="pocket" || kind=="line",noise:kind=="noise"};
    var seen:Buffer<u32>=buffer_fill(g.w*g.h,0);
    var out:Buffer<u32>=buffer_fill(g.w*g.h,0);
    var count:u32=0;
    var pos:u32=0;
    for flag in flags {
        if flag>0 && seen.at_or(pos,1)==0 {
            let group=visit(q,seen,pos);
            seen=group.seen;
            let size=group.queue.len();
            if keep(kind,group.edge,size,limit) {
                count=count+size;
                for p in group.queue.freeze() { out=out.set(p,1); }
            }
        }
        pos=pos+1;
    }
    return Marked{mask:out.freeze(),count:count};
}
fn xy(p:u32,w:u32)->List<u32> { return [rem_or(p,w,0),quot_or(p,w,0)]; }
fn runs(pixels:List<u32>,w:u32)->List<List<u32>> {
    var rows:Buffer<List<u32>>=Buffer.empty();
    var y:u32=0;
    var x:u32=0;
    var size:u32=0;
    for p in pixels {
        let v=quot_or(p,w,0);
        let u=rem_or(p,w,0);
        if size!=0 && (y!=v || x+size!=u) {
            rows=rows.push([y,x,size]);
            size=0;
        }
        if size==0 { y=v; x=u; }
        size=size+1;
    }
    if size!=0 { rows=rows.push([y,x,size]); }
    return rows.freeze();
}
record Finding { seed:List<u32>,at:List<u32>,bounds:List<u32>,pixelCount:u32,protectedCount:u32,
    layers:List<u32>,runs:List<List<u32>>,editableRuns:List<List<u32>>, }
record Inputs { width:u32,locks:List<u32>,owners:List<u32>, }
fn finding(s:Inputs,pixels:List<u32>,seed:u32)->Finding {
    let w=s.width;
    let top=quot_or(seed,w,0);
    var bottom:u32=top;
    var left:u32=w;
    var right:u32=0;
    var owners:Map<u32,Bool>=Map.empty();
    var layers:Buffer<u32>=Buffer.empty();
    for p in pixels {
        let x=rem_or(p,w,0);
        let y=quot_or(p,w,0);
        if x<left { left=x; }
        if x>right { right=x; }
        if y>bottom { bottom=y; }
        let owner=s.owners.at_or(p,4294967295);
        if !owners.get_or(owner,false) { layers=layers.push(owner); owners=owners.set(owner,true); }
    }
    let sorted=pixels.sort();
    let editable=sorted.filter(fn(p)=>s.locks.at_or(p,0)==0);
    return Finding{seed:xy(seed,w),at:xy(editable.at_or(0,seed),w),bounds:[left,top,right-left+1,bottom-top+1],
        pixelCount:length(sorted),protectedCount:length(sorted)-length(editable),layers:layers.freeze(),runs:runs(sorted,w),
        editableRuns:if length(sorted)==length(editable) { [] } else { runs(editable,w) }};
}
pub fn regions(g:Grid,flags:List<u32>,locks:List<u32>,owners:List<u32>,seeds:List<u32>,custom:Bool)->List<Finding> {
    let q=Query{grid:g,flags:flags,colors:[],diagonal:true,noise:false};
    let s=Inputs{width:g.w,locks:locks,owners:owners};
    var seen:Buffer<u32>=buffer_fill(g.w*g.h,0);
    var result:Buffer<Finding>=Buffer.empty();
    var i:u32=0;
    let sequence=if custom { seeds } else { flags };
    for item in sequence {
        let pos=if custom { item } else { i };
        if flags.at_or(pos,0)>0 && seen.at_or(pos,1)==0 {
            let group=visit(q,seen,pos);
            seen=group.seen;
            result=result.push(finding(s,group.queue.freeze(),pos));
        }
        i=i+1;
    }
    return result.freeze();
}
