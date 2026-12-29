module StudioGlyphGrid;
import "noise.ink" as dice;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "rig.ink" as r;

pub fn scope(bytes:List<f64>,seed:f64)->f64 {
    var h:f64=n.unsigned_right(seed,0f64);
    for c in bytes {h=m.imul(n.bit_xor(h,c),16777619f64);}
    return n.unsigned_right(h,0f64);
}
pub fn seed(scopeValue:f64,index:f64)->f64 {return n.bit_xor(scopeValue,m.imul(index+1f64,2654435761f64));}
pub fn coords(i:f64,width:f64,height:f64)->r.Point {
    return r.point(n.remainder(i,width),n.remainder(floor(i/width),height),floor(i/(width*height)));
}
pub fn hex(x:f64,y:f64)->r.Point {return r.point(x+0.5f64*y,sqrt(3f64)/2f64*y,0f64);}
fn wrap(x:f64,width:f64)->f64 {return n.remainder(n.remainder(x,width)+width,width);}
pub fn neighbor(x:f64,y:f64,z:f64,w:f64,h:f64,d:f64,periodic:Bool)->f64 {
    if periodic {return wrap(z,d)*w*h+wrap(y,h)*w+wrap(x,w);}
    if x<0f64 || x>=w || y<0f64 || y>=h || z<0f64 || z>=d {return -1f64;}
    return z*w*h+y*w+x;
}
pub fn links(size:u32,offsets:List<r.Point>,w:f64,h:f64,d:f64,periodic:Bool)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    var index:f64=0f64;
    for unused in buffer_fill(size,0).freeze() {
        let p=coords(index,w,h);
        for offset in offsets {
            let q=r.add(p,offset);
            out=out.push(neighbor(q.x,q.y,q.z,w,h,d,periodic));
        }
        index=index+1f64;
    }
    return out.freeze();
}
pub fn rotate(value:f64,turns:f64)->f64 {
    return n.bit_and(n.bit_or(n.left(value,turns),n.right(value,4f64-turns)),15f64);
}
pub fn gas(value:f64)->f64 {
    if value==5f64 || value==10f64 {return n.bit_xor(value,15f64);}
    let x=n.bit_xor(value,n.right(value,2f64));
    if n.bit_and(n.bit_xor(x,n.right(x,1f64)),1f64)==1f64 {return rotate(value,2f64);}
    return value;
}
pub fn inverse(table:List<f64>)->List<f64> {
    var out:Buffer<f64>=buffer_fill(16,-1f64);
    var i:f64=0f64;
    for value in table {out=out.set(n.uint32(value),i);i=i+1f64;}
    return out.freeze();
}
fn bit(value:f64,shift:f64)->f64 {return n.bit_and(n.right(value,shift),1f64);}
fn get(values:List<f64>,i:f64)->f64 {return values.at_or(n.uint32(i),0f64);}
pub fn elementary(code:f64,state:f64,left:f64,right:f64)->f64 {
    return bit(code,4f64*left+2f64*state+right);
}
pub fn life(state:f64,neighbors:List<f64>,birth:List<f64>,survive:List<f64>)->f64 {
    var live:f64=0f64;
    for v in neighbors {if v!=0f64 {live=live+1f64;}}
    let allowed=if state!=0f64 {survive} else {birth};
    var result:f64=0f64;
    for v in allowed {if v==live {result=1f64;}}
    return result;
}
pub fn successor(state:f64,states:f64)->f64 {return n.remainder(state+1f64,states);}
pub fn tally(neighbors:List<f64>,value:f64)->f64 {
    var result:f64=0f64;
    for v in neighbors {if v==value {result=result+1f64;}}
    return result;
}
pub fn cyclic(state:f64,neighbors:List<f64>,states:f64,threshold:f64)->f64 {
    let next=successor(state,states);
    return if tally(neighbors,next)>=threshold {next} else {state};
}
pub fn brain(state:f64,neighbors:List<f64>,birth:f64)->f64 {
    if state==1f64 {return 2f64;}
    if state==2f64 {return 0f64;}
    return if tally(neighbors,1f64)==birth {1f64} else {0f64};
}
record Charge {threshold:f64,gain:f64,leak:f64,refractory:f64,recovery:f64,}
pub fn alphabet(p:Charge)->f64 {return p.threshold+p.refractory+p.recovery+1f64;}
pub fn required(p:Charge,state:f64)->f64 {
    return p.threshold+ceil(p.threshold*(alphabet(p)-state)/(p.recovery+1f64));
}
pub fn excite(p:Charge,state:f64,neighbors:List<f64>)->f64 {
    let next=successor(state,alphabet(p));
    if state>=p.threshold && state<p.threshold+p.refractory+1f64 {return next;}
    let drive=floor(p.gain*tally(neighbors,p.threshold));
    if state<p.threshold {
        if drive!=0f64 {return m.min(p.threshold,state+drive);}
        return m.max(0f64,state-p.leak);
    }
    return if drive>=required(p,state) {p.threshold} else {next};
}
record Grid {w:f64,h:f64,phase:f64,periodic:Bool,}
fn corner(g:Grid,x:f64,y:f64)->f64 {return neighbor(x,y,0f64,g.w,g.h,1f64,g.periodic);}
fn blockValue(cells:List<f64>,locked:List<f64>,blocked:List<f64>,table:List<f64>,g:Grid,i:f64)->f64 {
    let p=coords(i,g.w,g.h);
    let dx=n.remainder(p.x+g.phase,2f64);
    let dy=n.remainder(p.y+g.phase,2f64);
    let x=p.x-dx;
    let y=p.y-dy;
    let corners=[corner(g,x,y),corner(g,x+1f64,y),corner(g,x+1f64,y+1f64),corner(g,x,y+1f64)];
    var skip:Bool=false;
    var bits:f64=0f64;
    var place:f64=1f64;
    for j in corners {
        if j<0f64 || get(locked,j)!=0f64 || get(blocked,j)!=0f64 {skip=true;}
        bits=bits+get(cells,j)*place;
        place=place*2f64;
    }
    if skip {return get(cells,i);}
    return bit(get(table,bits),if dy==0f64 {dx} else {3f64-dx});
}
pub fn block(cells:List<f64>,locked:List<f64>,blocked:List<f64>,table:List<f64>,g:Grid)->List<f64> {
    return cells.map_indexed(fn(i)=>fn(v)=>blockValue(cells,locked,blocked,table,g,f64_from_u32(i)));
}
pub fn pick(random:f64,i:f64)->f64 {return floor(random*(i+1f64));}
pub fn score(weight:f64,overlap:f64,same:Bool,active:f64,states:f64,patterns:f64)->f64 {
    let matching=if same {overlap-1f64} else {overlap};
    return weight*(matching-(active-1f64)/states)/m.max(1f64,(active-1f64)*patterns);
}
pub fn best(scores:List<f64>,previous:f64,temperature:f64,noise:List<f64>)->f64 {
    let perturb=buffer(noise);
    var index:u32=0;
    var choice:f64=previous;
    var highest:f64=get(scores,previous)+(perturb.at_or(n.uint32(previous),0f64)-0.5f64)*temperature;
    for score in scores {
        let value=score+(perturb.at_or(index,0f64)-0.5f64)*temperature;
        if value>highest {choice=f64_from_u32(index);highest=value;}
        index=index+1;
    }
    return choice;
}
pub fn paintPosition(origin:r.Point,across:r.Point,down:r.Point,x:f64,y:f64)->r.Point {
    return r.add(r.add(origin,r.scale(across,x+0.5f64)),r.scale(down,y+0.5f64));
}
// KIT.V.len uses Math.hypot. Scale before squaring so a short, valid
// axis retains its width even if the other axis is very long.
fn magnitude(v:r.Point)->f64 {return m.hypot_all([v.x,v.y,v.z]);}
pub fn width(across:r.Point,down:r.Point)->f64 {return 0.43f64*m.min(magnitude(across),magnitude(down));}
pub fn area(across:r.Point,down:r.Point)->f64 {return magnitude(r.cross(across,down));}
pub fn color(red:f64,green:f64,blue:f64)->r.Point {return r.point(red/255f64,green/255f64,blue/255f64);}
pub fn opacity(density:f64,alpha:f64)->f64 {return density*(alpha/255f64);}

record Local {kind:u32,parameter:f64,states:f64,charge:Charge,birth:List<f64>,survive:List<f64>,}
fn evolve(rule:Local,state:f64,neighbors:List<f64>)->f64 {
    if rule.kind==0 {return elementary(rule.parameter,state,get(neighbors,0f64),get(neighbors,1f64));}
    if rule.kind==1 {return cyclic(state,neighbors,rule.states,rule.parameter);}
    if rule.kind==2 {return brain(state,neighbors,rule.parameter);}
    if rule.kind==3 {return excite(rule.charge,state,neighbors);}
    return life(state,neighbors,rule.birth,rule.survive);
}
// Each row of links addresses the same previous generation. Read the
// retained arrays through buffers so the evaluator does not repeatedly
// copy a whole grid for one neighbor. A -1 link reads the empty state.
pub fn step(cells:List<f64>,locked:List<f64>,blocked:List<f64>,links:List<f64>,arity:u32,rule:Local)->List<f64> {
    let values=buffer(cells);
    let pins=buffer(locked);
    let obstacles=buffer(blocked);
    let lookup=buffer(links);
    let offsets=buffer_fill(arity,0).freeze();
    var out:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for state in cells {
        if pins.at_or(i,0f64)!=0f64 || obstacles.at_or(i,0f64)!=0f64 {
            out=out.push(state);
        } else {
            var neighbors:Buffer<f64>=Buffer.empty();
            var j:u32=i*arity;
            for unused in offsets {
                let other=n.uint32(lookup.at_or(j,-1f64));
                neighbors=neighbors.push(values.at_or(other,0f64));
                j=j+1;
            }
            out=out.push(evolve(rule,state,neighbors.freeze()));
        }
        i=i+1;
    }
    return out.freeze();
}
pub fn palettePixels(bits:List<f64>,background:Bool,fg:Bool,bg:Bool)->List<u32> {
    var result:Buffer<u32>=Buffer.empty();
    var index:u32=0;
    for value in bits {
        if value!=0f64 && fg {result=result.push(index);}
        if value==0f64 && background && bg {result=result.push(index+48);}
        index=index+1;
    }
    return result.freeze();
}
pub fn mapPixel(cell:f64,width:f64,cellW:f64,cellH:f64,code:f64)->r.Point {
    let id=n.remainder(code,48f64);
    let x=n.remainder(cell,width)*cellW+n.remainder(id,cellW);
    let y=floor(cell/width)*cellH+floor(id/cellW);
    return r.point(x,y,if code>=48f64 {1f64} else {0f64});
}
pub fn rasterOffsets(x:f64,y:f64,width:f64,scale:u32)->List<u32> {
    let size=f64_from_u32(scale);
    let start=(y*size*width+x*size)*4f64;
    return buffer_fill(scale*scale,0).freeze().map_indexed(fn(i)=>fn(v)=>n.uint32(start+
        (floor(f64_from_u32(i)/size)*width+f64_from_u32(rem_or(i,scale,0)))*4f64));
}

record Pattern {cells:List<u32>,weight:f64,}
record Sequence {order:List<u32>,state:u32,active:f64,}
record Decision {choice:u32,state:u32,}
record Recall {states:u32,temperature:f64,fraction:f64,seed:f64,}
fn shuffled(locked:List<u32>,blocked:List<u32>,seed:f64)->Sequence {
    var values:Buffer<u32>=Buffer.empty();
    var active:f64=0f64;
    var count:u32=0;
    var index:u32=0;
    let pins=buffer(locked);
    for bit in blocked {
        if bit==0 {
            active=active+1f64;
            if pins.at_or(index,0)==0 {values=values.push(index);count=count+1;}
        }
        index=index+1;
    }
    var state:u32=if seed==0f64 {1} else {n.uint32(seed)};
    var remaining:u32=count;
    for unused in buffer_fill(count,0).freeze() {
        if remaining>1 {
            let roll=dice.range(dice.mulberry32(state),0f64,1f64);
            state=roll.next.state;
            remaining=remaining-1;
            let j=n.uint32(pick(roll.value,f64_from_u32(remaining)));
            let end=values.at_or(remaining,0);
            let other=values.at_or(j,0);
            values=values.set(remaining,other);
            values=values.set(j,end);
        }
    }
    return Sequence{order:values.freeze(),state:state,active:active};
}
fn overlap(pattern:Pattern,cells:List<u32>,blocked:List<u32>)->f64 {
    var value:f64=0f64;
    var i:u32=0;
    let mask=buffer(blocked);
    let target=buffer(pattern.cells);
    for state in cells {
        if mask.at_or(i,0)==0 && state==target.at_or(i,0) {value=value+1f64;}
        i=i+1;
    }
    return value;
}
// Each sweep compares many sites against the same memories. Address the
// packed states once. Only the target state of each memory at this site
// is needed to update both its score and its running overlap.
fn targets(patterns:List<Pattern>)->Buffer<u32> {
    var data:Buffer<u32>=Buffer.empty();
    for pattern in patterns {
        for value in pattern.cells {data=data.push(value);}
    }
    return data;
}
fn scores(p:Recall,weights:List<f64>,row:List<u32>,matches:List<f64>,active:f64,previous:u32)->List<f64> {
    var sums:Buffer<f64>=buffer_fill(p.states,0f64);
    let count=f64_from_u32(length(weights));
    let w=buffer(weights);
    let overlap=buffer(matches);
    var j:u32=0;
    for to in row {
        let add=score(w.at_or(j,0f64),overlap.at_or(j,0f64),previous==to,active,f64_from_u32(p.states),count);
        let next=sums.at_or(to,0f64)+add;
        sums=sums.set(to,next);
        j=j+1;
    }
    return sums.freeze();
}
fn decide(values:List<f64>,previous:u32,temperature:f64,seed:u32)->Decision {
    var state:u32=seed;
    var noise:Buffer<f64>=Buffer.empty();
    if temperature!=0f64 {
        for unused in values {
            let roll=dice.range(dice.mulberry32(state),0f64,1f64);
            noise=noise.push(roll.value);
            state=roll.next.state;
        }
    }
    let choice=best(values,f64_from_u32(previous),temperature,noise.freeze());
    return Decision{choice:n.uint32(choice),state:state};
}
fn revise(row:List<u32>,matches:List<f64>,previous:u32,choice:u32)->List<f64> {
    let overlap=buffer(matches);
    var out:Buffer<f64>=Buffer.empty();
    var j:u32=0;
    for target in row {
        let change=if choice==target {1f64} else {if previous==target {-1f64} else {0f64}};
        out=out.push(overlap.at_or(j,0f64)+change);
        j=j+1;
    }
    return out.freeze();
}
pub fn recall(cells:List<u32>,locked:List<u32>,blocked:List<u32>,patterns:List<Pattern>,p:Recall)->List<u32> {
    let sequence=shuffled(locked,blocked,p.seed);
    let limit=n.uint32(ceil(f64_from_u32(length(sequence.order))*p.fraction));
    if limit==0 {return cells;}
    let weights=patterns.map(fn(pattern)=>pattern.weight);
    let matches=patterns.map(fn(pattern)=>overlap(pattern,cells,blocked));
    return sweep(cells,sequence.order.take(limit),sequence.active,sequence.state,p,targets(patterns),weights,matches);
}
fn sweep(cells:List<u32>,order:List<u32>,active:f64,seed:u32,p:Recall,data:Buffer<u32>,weights:List<f64>,initial:List<f64>)->List<u32> {
    let stride=length(cells);
    var state:u32=seed;
    var matches:List<f64>=initial;
    var result:Buffer<u32>=Buffer.empty();
    for v in cells {result=result.push(v);}
    for i in order {
        let previous=result.at_or(i,0);
        var row:Buffer<u32>=Buffer.empty();
        var offset:u32=i;
        for unused in weights {
            row=row.push(data.at_or(offset,0));
            offset=offset+stride;
        }
        let at=row.freeze();
        let values=scores(p,weights,at,matches,active,previous);
        let selected=decide(values,previous,p.temperature,state);
        state=selected.state;
        if selected.choice!=previous {
            matches=revise(at,matches,previous,selected.choice);
            result=result.set(i,selected.choice);
        }
    }
    return result.freeze();
}
