module StudioSceneBlocks;
import "rig.ink" as r;
import "geometry_math.ink" as g;
import "geometry_profile.ink" as profile;
import "geometry_spatial.ink" as s;
import "portscene_raised.ink" as gen;
import "js_math.ink" as m;

record Grid {min:r.Point,dims:r.Point,size:r.Point,origin:r.Point,axes:r.Matrix,gap:f64,closed:Bool,}
record Block {index:r.Point,span:r.Point,label:r.Point,center:r.Point,half:r.Point,}
record Rect {x:u32,y:u32,w:u32,h:u32,}
fn mul(a:r.Point,b:r.Point)->r.Point {return r.point(a.x*b.x,a.y*b.y,a.z*b.z);}
fn axis(p:r.Point,i:u32)->f64 {return if i==0 {p.x} else {if i==1 {p.y} else {p.z}};}
fn turn(i:u32,d:f64,u:f64,v:f64)->r.Point {
    return if i==0 {r.point(d,u,v)} else {if i==1 {r.point(v,d,u)} else {r.point(u,v,d)}};
}
fn xyz(i:u32,d:u32,u:u32,v:u32)->r.Point {return turn(i,f64_from_u32(d),f64_from_u32(u),f64_from_u32(v));}
pub fn cells(d:r.Point)->f64 {return d.x*d.y*d.z;}
fn flat(d:r.Point,v:r.Point)->u32 {return g.unsigned(gen.voxelOffset([v.x,v.y,v.z],[d.x,d.y,d.z]));}
fn unpack(i:u32,w:u32,h:u32)->r.Point {
    let j=quot_or(i,w,0);
    return xyz(0,rem_or(i,w,0),rem_or(j,h,0),quot_or(j,h,0));
}
fn world(grid:Grid,q:r.Point)->r.Point {return r.add(grid.origin,r.apply(grid.axes,mul(r.add(q,grid.min),grid.size)));}
fn block(grid:Grid,q:r.Point,span:r.Point)->Block {
    let gap=r.point(grid.gap,grid.gap,grid.gap);
    return Block{index:q,span:span,label:r.add(q,grid.min),center:world(grid,r.add(q,r.scale(span,0.5f64))),
        half:r.scale(mul(r.sub(span,gap),grid.size),0.5f64)};
}
// Greedy row-major rectangles. Grow to the right first, then accept
// complete rows. Each accepted cell is cleared exactly once. The failed
// row scan is at most the width already consumed by that rectangle.
record Scan {mask:Buffer<u32>,rects:Buffer<Rect>,cursor:u32,width:u32,height:u32,tested:u32,}
fn scan(t:Scan,w:u32,h:u32)->Scan {
    let i=t.cursor;
    if i>=w*h {return t;}
    let x=rem_or(i,w,0);
    let y=quot_or(i,w,0);
    if t.width==0 {
        if t.mask.at_or(i,0)==0 {return Scan{..t,cursor:i+1};}
        return Scan{..t,width:1};
    }
    if t.height==0 {
        if x+t.width<w && t.mask.at_or(i+t.width,0)!=0 {return Scan{..t,width:t.width+1};}
        return Scan{..t,height:1};
    }
    if y+t.height<h && t.mask.at_or(i+t.height*w+t.tested,0)!=0 {
        if t.tested+1==t.width {return Scan{..t,height:t.height+1,tested:0};}
        return Scan{..t,tested:t.tested+1};
    }
    let rect=Rect{x:x,y:y,w:t.width,h:t.height};
    var mask:Buffer<u32>=t.mask;
    for k in profile.indices(t.width*t.height) {
        mask=mask.set(i+rem_or(k,t.width,0)+w*quot_or(k,t.width,0),0);
    }
    return Scan{mask:mask,rects:t.rects.push(rect),cursor:i+t.width,width:0,height:0,tested:0};
}
fn rectangles(mask:List<u32>,w:u32,h:u32)->List<Rect> {
    let init=Scan{mask:buffer(mask),rects:Buffer.empty(),cursor:0,width:0,height:0,tested:0};
    let ids=profile.indices(w*h);
    let result=repeat(4,init,fn(pass)=>fn(state)=>foldl(ids,state,fn(i)=>fn(t)=>scan(t,w,h)));
    return result.rects.freeze();
}
fn dimension(d:r.Point,k:u32)->u32 {return g.unsigned(axis(d,rem_or(k,3,0)));}
fn layer(grid:Grid,mask:List<u32>,k:u32,d:u32,w:u32,h:u32)->List<Rect> {
    let plane=profile.indices(w*h).map(fn(i)=>mask.at_or(flat(grid.dims,xyz(k,d,rem_or(i,w,0),quot_or(i,w,0))),0));
    return rectangles(plane,w,h);
}
record Blocks {items:Buffer<Block>,count:u32,}
fn append(state:Blocks,b:Block,limit:u32)->Blocks {
    if state.count>limit {return state;}
    return Blocks{items:state.items.push(b),count:state.count+1};
}
fn slab(grid:Grid,mask:List<u32>,k:u32,d:u32,w:u32,h:u32,limit:u32,state:Blocks)->Blocks {
    if state.count>limit {return state;}
    let rects=layer(grid,mask,k,d,w,h);
    return foldl(rects,state,fn(q)=>fn(t)=>append(t,block(grid,xyz(k,d,q.x,q.y),xyz(k,1,q.w,q.h)),limit));
}
fn lines(grid:Grid,mask:List<u32>,k:u32,relief:Bool,positive:Bool,thickness:f64,limit:u32,init:Blocks)->Blocks {
    let n=dimension(grid.dims,k);
    let width=dimension(grid.dims,k+1);
    let depth=g.unsigned(m.max(1f64,ceil(thickness/axis(grid.size,k))));
    var result:Blocks=init;
    var start:u32=n;
    var found:Bool=false;
    for i in profile.indices(length(mask)) {
        let lane=quot_or(i,n,0);
        let x=rem_or(lane,width,0);
        let y=quot_or(lane,width,0);
        let offset=rem_or(i,n,0);
        if offset==0 {start=n;found=false;}
        let z=if relief && positive {n-1-offset} else {offset};
        let filled=mask.at_or(flat(grid.dims,xyz(k,z,x,y)),0)!=0;
        if relief {
            if !found && filled {
                let available=if positive {z+1} else {n-z};
                let span=if depth<available {depth} else {available};
                let at=if positive {z+1-span} else {z};
                result=append(result,block(grid,xyz(k,at,x,y),xyz(k,span,1,1)),limit);
                found=true;
            }
        } else {
            if start==n && filled {start=z;}
            if start!=n && (!filled || z+1==n) {
                let end=if filled {z+1} else {z};
                result=append(result,block(grid,xyz(k,start,x,y),xyz(k,end-start,1,1)),limit);
                start=n;
            }
        }
    }
    return result;
}
pub fn blocks(grid:Grid,mask:List<u32>,mode:String,k:u32,positive:Bool,thickness:f64,limit:u32)->List<Block> {
    let init=Blocks{items:Buffer.empty(),count:0};
    if mode=="slabs" {
        let w=dimension(grid.dims,k+1);
        let h=dimension(grid.dims,k+2);
        let rows=foldl(profile.indices(dimension(grid.dims,k)),init,fn(d)=>fn(t)=>slab(grid,mask,k,d,w,h,limit,t));
        return rows.items.freeze();
    }
    if mode=="cubes" {
        var rows:Blocks=init;
        let w=dimension(grid.dims,0);
        let h=dimension(grid.dims,1);
        var i:u32=0;
        for v in mask {
            if v==1 && rows.count<=limit {rows=append(rows,block(grid,unpack(i,w,h),r.point(1f64,1f64,1f64)),limit);}
            i=i+1;
        }
        return rows.items.freeze();
    }
    return lines(grid,mask,k,mode=="relief",positive,thickness,limit,init).items.freeze();
}

// Relief extends from the visible cell into empty space. Rebuild its
// occupancy from the generated spans before testing neighboring faces.
fn fill(grid:Grid,b:Block,occupied:Buffer<u32>)->Buffer<u32> {
    let w=dimension(b.span,0);
    let h=dimension(b.span,1);
    var data:Buffer<u32>=occupied;
    for i in profile.indices(g.unsigned(cells(b.span))) {
        data=data.set(flat(grid.dims,r.add(b.index,unpack(i,w,h))),1);
    }
    return data;
}
fn visible(grid:Grid,occupied:List<u32>,q:r.Point)->u32 {
    if q.x<0f64 || q.y<0f64 || q.z<0f64 || q.x>=grid.dims.x || q.y>=grid.dims.y || q.z>=grid.dims.z {return 1;}
    return 1-occupied.at_or(flat(grid.dims,q),0);
}
fn patches(grid:Grid,occupied:List<u32>,b:Block,k:u32,pos:Bool,w:u32,h:u32)->List<Rect> {
    let whole=Rect{x:0,y:0,w:w,h:h};
    if grid.closed || grid.gap>0f64 {return [whole];}
    let d=if pos {axis(b.span,k)} else {-1f64};
    let start=r.add(b.index,turn(k,d,0f64,0f64));
    if w==1 && h==1 {return if visible(grid,occupied,start)==1 {[whole]} else {[]};}
    let mask=profile.indices(w*h).map(fn(i)=>visible(grid,occupied,r.add(start,xyz(k,0,rem_or(i,w,0),quot_or(i,w,0)))));
    return rectangles(mask,w,h);
}
record Face {block:u32,normal:r.Point,points:List<r.Point>,}
record Faces {items:Buffer<Face>,count:u32,bounds:s.Box,error:u32,}
fn coordinate(p:r.Point)->Bool {return m.abs(p.x)<=1e6f64 && m.abs(p.y)<=1e6f64 && m.abs(p.z)<=1e6f64;}
fn addFace(state:Faces,grid:Grid,b:Block,id:u32,k:u32,pos:Bool,q:Rect,limit:u32)->Faces {
    if state.error!=0 {return state;}
    if state.count>=limit {return Faces{..state,error:1};}
    let inset=grid.gap/2f64;
    let a0=r.add(b.index,turn(k,if pos {axis(b.span,k)-inset} else {inset},f64_from_u32(q.x),f64_from_u32(q.y)));
    let left=if q.x==0 {inset} else {0f64};
    let bottom=if q.y==0 {inset} else {0f64};
    let right=if q.x+q.w==dimension(b.span,k+1) {inset} else {0f64};
    let top=if q.y+q.h==dimension(b.span,k+2) {inset} else {0f64};
    let a=r.add(a0,turn(k,0f64,left,bottom));
    let u=f64_from_u32(q.w)-left-right;
    let v=f64_from_u32(q.h)-bottom-top;
    let c=r.add(a,turn(k,0f64,u,0f64));
    let d=r.add(a,turn(k,0f64,u,v));
    let e=r.add(a,turn(k,0f64,0f64,v));
    let corners=if pos {[a,c,d,e]} else {[a,e,d,c]};
    let points=corners.map(fn(vtx)=>world(grid,vtx));
    if !foldl(points,true,fn(pt)=>fn(ok)=>ok && coordinate(pt)) {return Faces{..state,error:2};}
    let normal=r.apply(grid.axes,turn(k,if pos {1f64} else {-1f64},0f64,0f64));
    let bounds=if state.count==0 {s.boxOf(points)} else {s.include(state.bounds,s.boxOf(points))};
    return Faces{items:state.items.push(Face{block:id,normal:normal,points:points}),count:state.count+1,bounds:bounds,error:0};
}
fn side(grid:Grid,occupied:List<u32>,b:Block,id:u32,index:u32,limit:u32,state:Faces)->Faces {
    if state.error!=0 {return state;}
    let k=quot_or(index,2,0);
    let pos=rem_or(index,2,0)==1;
    let rows=patches(grid,occupied,b,k,pos,dimension(b.span,k+1),dimension(b.span,k+2));
    return foldl(rows,state,fn(q)=>fn(t)=>addFace(t,grid,b,id,k,pos,q,limit));
}
record Surface {faces:List<Face>,bounds:s.Box,error:u32,splats:u32,}
pub fn surface(grid:Grid,blocks:List<Block>,mask:List<u32>,relief:Bool,limit:u32)->Surface {
    let zero:u32=0;
    let occupied=if relief {foldl(blocks,buffer_fill(length(mask),zero),fn(b)=>fn(data)=>fill(grid,b,data)).freeze()} else {mask};
    var state:Faces=Faces{items:Buffer.empty(),count:0,bounds:s.box(r.zero(),r.zero()),error:0};
    var i:u32=0;
    let sides=profile.indices(6);
    for b in blocks {
        let id=i;
        state=foldl(sides,state,fn(k)=>fn(t)=>side(grid,occupied,b,id,k,limit,t));
        i=i+1;
    }
    return Surface{faces:state.items.freeze(),bounds:state.bounds,error:state.error,splats:state.count*2};
}
pub fn nonempty(counts:List<u32>)->List<u32> {
    return profile.indices(length(counts)).filter(fn(i)=>counts.at_or(i,0)>0);
}
pub fn blockIds(counts:List<u32>)->List<u32> {
    var ids:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for n in counts {
        for j in profile.indices(n) {ids=ids.push(i);}
        i=i+1;
    }
    return ids.freeze();
}
pub fn blockPose(rotation:r.Matrix,scale:f64,center:r.Point,translation:r.Point)->List<f64> {
    let a=r.scale(rotation.x,scale);
    let b=r.scale(rotation.y,scale);
    let c=r.scale(rotation.z,scale);
    let q=r.sub(r.add(center,translation),r.apply(r.axes(a,b,c),center));
    return [a.x,a.y,a.z,b.x,b.y,b.z,c.x,c.y,c.z,q.x,q.y,q.z];
}
record Range {first:u32,count:u32,}
pub fn ranges(count:u32,owners:List<u32>,first:u32)->List<Range> {
    var sizes:Buffer<u32>=buffer_fill(count,0);
    for id in owners {
        let n=sizes.at_or(id,0);
        sizes=sizes.set(id,n+2);
    }
    var result:Buffer<Range>=Buffer.empty();
    var start:u32=first;
    for size in sizes.freeze() {
        result=result.push(Range{first:start,count:size});
        start=start+size;
    }
    return result.freeze();
}
pub fn ids(start:u32,count:u32)->List<u32> {return profile.indices(count).map(fn(i)=>start+i);}

record Span {index:r.Point,span:r.Point,valid:Bool,}
record Restored {blocks:List<Block>,occupied:List<u32>,error:u32,}
pub fn restore(grid:Grid,spans:List<Span>)->Restored {
    var occupied:Buffer<u32>=buffer_fill(g.unsigned(cells(grid.dims)),0);
    var output:Buffer<Block>=Buffer.empty();
    var error:u32=0;
    for row in spans {
        if error==0 && !row.valid {error=1;}
        if error==0 {
            let w=dimension(row.span,0);
            let h=dimension(row.span,1);
            for i in profile.indices(g.unsigned(cells(row.span))) {
                let slot=flat(grid.dims,r.add(row.index,unpack(i,w,h)));
                if occupied.at_or(slot,0)!=0 {error=2;}
                occupied=occupied.set(slot,1);
            }
            output=output.push(block(grid,row.index,row.span));
        }
    }
    return Restored{blocks:output.freeze(),occupied:occupied.freeze(),error:error};
}
