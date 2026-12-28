module StudioGeometryVoxels;
import "geometry_math.ink" as m;
import "geometry_profile.ink" as p;
import "rig.ink" as r;
import "js_math.ink" as math;
import "js_number.ink" as number;

record Layer {rows:List<List<u32>>,copies:u32,}
record Size {nx:u32,ny:u32,nz:u32,}
record Grid {size:Size,values:List<u32>,error:u32,}
// JS trims the end of each authored row before mirroring. Leading
// whitespace still moves the first occupied cell.
fn whitespace(c:u32)->Bool {
    return (c>=9&&c<=13)||c==32||c==160||c==5760||(c>=8192&&c<=8202)||
        c==8232||c==8233||c==8239||c==8287||c==12288||c==65279;
}
fn widthOf(row:List<u32>)->u32 {
    var n:u32=0;
    var i:u32=0;
    for c in row {i=i+1;if !whitespace(c) {n=i;}}
    return n;
}
fn lengthOf(n:u32,mirror:u32)->u32 {
    if mirror==0||n==0 {return n;}
    return if mirror==1 {n*2} else {n*2-1};
}
fn extent(layers:List<Layer>,front:Bool,mirror:u32)->Size {
    var width:u32=0;
    var height:u32=0;
    var depth:u32=0;
    for layer in layers {
        if layer.copies>0 {
            depth=depth+layer.copies;
            if length(layer.rows)>height {height=length(layer.rows);}
            for row in layer.rows {
                let n=lengthOf(widthOf(row),mirror);
                if n>width {width=n;}
            }
        }
    }
    return Size{nx:width,ny:if front {height} else {depth},nz:if front {depth} else {height}};
}
fn index(s:Size,x:u32,y:u32,z:u32)->u32 {return (x*s.ny+y)*s.nz+z;}
fn total(s:Size)->u32 {return s.nx*s.ny*s.nz;}
record Parse {values:Buffer<u32>,keys:Map<u32,u32>,error:u32,}
fn letters(keys:List<u32>,s:Size)->Parse {
    var table:Map<u32,u32>=Map.empty();
    var i:u32=0;
    for ch in keys {i=i+1;table=table.set(ch,i);}
    return Parse{values:buffer_fill(total(s),0),keys:table,error:0};
}
fn fill(row:List<u32>,mirror:u32,s:Size,y:u32,z:u32,prior:Parse)->Parse {
    let width=widthOf(row);
    let size=lengthOf(width,mirror);
    var values:Buffer<u32>=prior.values;
    var error:u32=prior.error;
    for x in p.indices(size) {
        let i=if x<width {x} else {size-1-x};
        let code=row.at_or(i,32);
        if error==0&&code!=32&&code!=46 {
            let key=prior.keys.get_or(code,0);
            if key==0 {error=code+1;}
            values=values.set(index(s,x,y,z),key&255);
        }
    }
    return Parse{values:values,keys:prior.keys,error:error};
}
fn plane(layer:Layer,id:u32,front:Bool,mirror:u32,s:Size,prior:Parse)->Parse {
    var result:Parse=prior;
    var i:u32=0;
    for row in layer.rows {
        let y=if front {s.ny-1-i} else {id};
        let z=if front {s.nz-1-id} else {i};
        result=fill(row,mirror,s,y,z,result);
        i=i+1;
    }
    return result;
}
pub fn parse(layers:List<Layer>,keys:List<u32>,front:Bool,mirror:u32)->Grid {
    let s=extent(layers,front,mirror);
    var state:Parse=letters(keys,s);
    var i:u32=0;
    for layer in layers {
        for j in p.indices(layer.copies) {
            if state.error==0 {state=plane(layer,i,front,mirror,s,state);}
            i=i+1;
        }
    }
    return Grid{size:s,values:state.values.freeze(),error:state.error};
}

record Model {size:Size,cell:r.Point,half:r.Point,small:f64,rounding:f64,hard:Bool,}
record Placement {model:Model,center:r.Point,axes:r.Matrix,radius:f64,res:f64,reach:f64,}
record Options {cell:r.Point,hard:Bool,rounding:f64,yaw:f64,up:r.Point,frame:Bool,origin:r.Point,res:f64,}
record Body {model:Model,grid:List<u32>,}
pub fn dimensions(s:Size,c:r.Point)->r.Point {
    return r.point(f64_from_u32(s.nx)*c.x,f64_from_u32(s.ny)*c.y,f64_from_u32(s.nz)*c.z);
}
// Parse errors use the offending code unit plus one, just as in Grid.
pub fn size(grid:Grid,cell:Option<r.Point>,override:Option<r.Point>)->Result<r.Point,u32> {
    if grid.error!=0 {return Err(grid.error);}
    let base=cell.fold(fn(c)=>c,fn(u)=>r.point(0.1f64,0.1f64,0.1f64));
    return Ok(dimensions(grid.size,override.fold(fn(c)=>c,fn(u)=>base)));
}
pub fn place(s:Size,o:Options)->Placement {
    let cell=o.cell;
    let cm=math.min(cell.x,math.min(cell.y,cell.z));
    let radius=if o.hard {math.max(0f64,math.min(0.45f64,o.rounding))*cm} else {0f64};
    let half=r.scale(dimensions(s,cell),0.5f64);
    let model=Model{size:s,cell:cell,half:half,small:cm,rounding:radius,hard:o.hard};
    let sine=math.sin(o.yaw);
    let cosine=math.cos(o.yaw);
    let basis=r.axes(r.point(cosine,0f64,-sine),r.point(0f64,1f64,0f64),r.point(sine,0f64,cosine));
    let center=m.mad(o.origin,if o.frame {o.up} else {basis.y},half.y);
    return Placement{model:model,center:center,axes:basis,radius:m.len(half)+radius,
        res:math.max(0.02f64,math.min(o.res,cm*0.7f64)),reach:0.45f64*cm};
}
pub fn ids(values:List<u32>)->List<u32> {
    var keys:Map<u32,Bool>=Map.empty();
    for id in values {if id>0 {keys=keys.set(id,true);}}
    return keys.keys().sort();
}

record Neighbor {index:u32,weight:f64,}
record Window {cells:List<Neighbor>,outside:f64,far:Bool,}
record Hit {distance:f64,key:u32,penalty:f64,}
fn address(s:Size,x:f64,y:f64,z:f64)->u32 {
    if x<0f64||y<0f64||z<0f64||x>=f64_from_u32(s.nx)||y>=f64_from_u32(s.ny)||z>=f64_from_u32(s.nz) {
        return total(s);
    }
    return index(s,m.unsigned(x),m.unsigned(y),m.unsigned(z));
}
fn bell(x:f64)->f64 {
    let t=if x<0f64 {-x} else {x};
    if t<0.5f64 {return 0.75f64-t*t;}
    if t<1.5f64 {return 0.5f64*(1.5f64-t)*(1.5f64-t);}
    return 0f64;
}
fn softLine(s:Size,x:f64,y:f64,fz:f64,b:f64,prior:Buffer<Neighbor>)->Buffer<Neighbor> {
    let iz=number.round(fz);
    var cells:Buffer<Neighbor>=prior;
    for k in 0..3 {
        let z=iz-1f64+f64_from_u32(k);
        cells=cells.push(Neighbor{index:address(s,x,y,z),weight:b*bell(fz-z)});
    }
    return cells;
}
fn soft(s:Size,f:r.Point)->List<Neighbor> {
    let ix=number.round(f.x);
    let iy=number.round(f.y);
    var cells:Buffer<Neighbor>=Buffer.empty();
    for i in 0..3 {
        let x=ix-1f64+f64_from_u32(i);
        let a=bell(f.x-x);
        if a>0f64 {
            for j in 0..3 {
                let y=iy-1f64+f64_from_u32(j);
                let b=a*bell(f.y-y);
                if b>0f64 {cells=softLine(s,x,y,f.z,b,cells);}
            }
        }
    }
    return cells.freeze();
}
fn gap(i:f64,x:f64,cell:f64)->f64 {return math.max(i-x,math.max(0f64,x-i-1f64))*cell;}
fn hardLine(s:Size,x:f64,y:f64,fz:f64,cell:f64,xy:f64,prior:Buffer<Neighbor>)->Buffer<Neighbor> {
    let iz=floor(fz);
    var cells:Buffer<Neighbor>=prior;
    for k in 0..5 {
        let z=iz-2f64+f64_from_u32(k);
        let dz=gap(z,fz,cell);
        cells=cells.push(Neighbor{index:address(s,x,y,z),weight:xy+dz*dz});
    }
    return cells;
}
fn hard(s:Size,f:r.Point,c:r.Point)->List<Neighbor> {
    let ix=floor(f.x);
    let iy=floor(f.y);
    var cells:Buffer<Neighbor>=Buffer.empty();
    for i in 0..5 {
        let x=ix-2f64+f64_from_u32(i);
        let dx=gap(x,f.x,c.x);
        for j in 0..5 {
            let y=iy-2f64+f64_from_u32(j);
            let dy=gap(y,f.y,c.y);
            cells=hardLine(s,x,y,f.z,c.z,dx*dx+dy*dy,cells);
        }
    }
    return cells.freeze();
}
fn outside(x:f64,h:f64)->f64 {return math.max(m.abs(x)-h,0f64);}
pub fn window(s:Model,q:r.Point)->Window {
    let h=s.half;
    let d=m.len(r.point(outside(q.x,h.x),outside(q.y,h.y),outside(q.z,h.z)));
    let radius=if s.hard {2f64} else {1.5f64};
    if d>radius*s.small {return Window{cells:[],outside:d,far:true};}
    let v=r.add(q,h);
    let c=s.cell;
    let f=r.point(v.x/c.x,v.y/c.y,v.z/c.z);
    let cells=if s.hard {hard(s.size,f,c)} else {soft(s.size,r.sub(f,r.point(0.5f64,0.5f64,0.5f64)))};
    return Window{cells:cells,outside:d,far:false};
}
fn density(w:Window,values:List<u32>,cm:f64)->Hit {
    var sum:f64=0f64;
    var largest:f64=0f64;
    var key:u32=0;
    var i:u32=0;
    for cell in w.cells {
        let k=values.at_or(i,0);
        if k>0 {
            sum=sum+cell.weight;
            if cell.weight>largest {largest=cell.weight;key=k;}
        }
        i=i+1;
    }
    return Hit{distance:(0.4f64-sum)*2f64*cm,key:key,penalty:0.3f64*cm};
}
pub fn evaluate(s:Model,w:Window,values:List<u32>)->Hit {
    if w.far {
        let bias=if s.hard {s.rounding} else {0.7f64*s.small};
        return Hit{distance:w.outside-bias,key:0,penalty:0f64};
    }
    if !s.hard {return density(w,values,s.small);}
    // In the 5x5x5 neighbourhood the center voxel is always slot 62.
    let me=values.at_or(62,0);
    var best:f64=1e9f64;
    var key:u32=0;
    var i:u32=0;
    for cell in w.cells {
        let k=values.at_or(i,0);
        if (me>0)!=(k>0) && cell.weight<best {best=cell.weight;key=k;}
        i=i+1;
    }
    return hardHit(s,me,best,key,w.outside);
}
fn hardHit(s:Model,me:u32,best:f64,key:u32,outside:f64)->Hit {
    let distance=if best>1e8f64 {2f64*s.small} else {sqrt(best)};
    let signed=if me>0 {-distance} else {r.max(distance,outside)};
    return Hit{distance:signed-s.rounding,key:if me>0 {me} else {key},penalty:0.3f64*s.small};
}
// The full window API above supports streamed grids. For direct sculpt
// queries visit only cells that could contribute, in the same x,y,z order.
// An inside hard query needs at most one empty layer beyond each grid face.
record Axis {lo:f64,n:u32,}
fn span(x:f64,n:u32,radius:f64,pad:f64)->Axis {
    let lo=r.max(-pad,floor(x)-radius);
    let end=r.min(f64_from_u32(n)+pad,floor(x)+radius+1f64);
    return Axis{lo:lo,n:m.unsigned(r.max(0f64,end-lo))};
}
pub fn ask(body:Body,q:r.Point)->Hit {
    let s=body.model;
    let d=r.sub(r.point(r.max(q.x,-q.x),r.max(q.y,-q.y),r.max(q.z,-q.z)),s.half);
    let edge=r.point(r.max(d.x,0f64),r.max(d.y,0f64),r.max(d.z,0f64));
    let outside=sqrt(edge.x*edge.x+edge.y*edge.y+edge.z*edge.z);
    if outside>(if s.hard {2f64} else {1.5f64})*s.small {
        return Hit{distance:outside-(if s.hard {s.rounding} else {0.7f64*s.small}),key:0,penalty:0f64};
    }
    let v=r.add(q,s.half);
    let f=r.point(v.x/s.cell.x,v.y/s.cell.y,v.z/s.cell.z);
    let me=if s.hard {body.grid.at_or(address(s.size,floor(f.x),floor(f.y),floor(f.z)),0)} else {0};
    return nearest(body,f,me,outside);
}
fn nearest(body:Body,f:r.Point,me:u32,outside:f64)->Hit {
    let s=body.model;
    let radius=if s.hard {2f64} else {1f64};
    let pad=if me>0 {1f64} else {0f64};
    let x=span(f.x,s.size.nx,radius,pad);
    let y=span(f.y,s.size.ny,radius,pad);
    let z=span(f.z,s.size.nz,radius,pad);
    var sum:f64=0f64;
    var best:f64=if s.hard {1e9f64} else {0f64};
    var key:u32=0;
    for i in p.indices(x.n*y.n*z.n) {
        let row=quot_or(i,z.n,0);
        let a=x.lo+f64_from_u32(quot_or(row,y.n,0));
        let b=y.lo+f64_from_u32(rem_or(row,y.n,0));
        let c=z.lo+f64_from_u32(rem_or(i,z.n,0));
        let id=body.grid.at_or(address(s.size,a,b,c),0);
        if (id>0)!=(me>0) {
            if s.hard {
                let dx=gap(a,f.x,s.cell.x);
                let dy=gap(b,f.y,s.cell.y);
                let dz=gap(c,f.z,s.cell.z);
                let d=dx*dx+dy*dy+dz*dz;
                if d<best {best=d;key=id;}
            } else {
                let weight=bell(f.x-0.5f64-a)*bell(f.y-0.5f64-b)*bell(f.z-0.5f64-c);
                sum=sum+weight;
                if weight>best {best=weight;key=id;}
            }
        }
    }
    if !s.hard {return Hit{distance:(0.4f64-sum)*2f64*s.small,key:key,penalty:0.3f64*s.small};}
    return hardHit(s,me,best,key,outside);
}
pub fn distance(hit:Hit,id:u32)->f64 {
    return if hit.key==id||hit.key==0 {hit.distance} else {hit.distance+hit.penalty};
}
