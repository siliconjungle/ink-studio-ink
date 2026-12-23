module StudioGeometryVoxels;
import "geometry_math.ink" as m;
import "geometry_profile.ink" as p;
import "rig.ink" as r;
import "js_math.ink" as math;
import "js_number.ink" as number;

record Layer {rows:List<List<u32>>,copies:u32,}
record Size {nx:u32,ny:u32,nz:u32,}
record Grid {size:Size,values:List<u32>,error:u32,}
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
                let n=lengthOf(length(row),mirror);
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
    let size=lengthOf(length(row),mirror);
    var values:Buffer<u32>=prior.values;
    var error:u32=prior.error;
    for x in p.indices(size) {
        let i=if x<length(row) {x} else {size-1-x};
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
    let t=m.abs(x);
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
    let distance=if best>1e8f64 {2f64*s.small} else {sqrt(best)};
    let signed=if me>0 {-distance} else {math.max(distance,w.outside)};
    return Hit{distance:signed-s.rounding,key:if me>0 {me} else {key},penalty:0.3f64*s.small};
}
pub fn ask(body:Body,q:r.Point)->Hit {
    let w=window(body.model,q);
    return evaluate(body.model,w,w.cells.map(fn(v)=>body.grid.at_or(v.index,0)));
}
pub fn distance(hit:Hit,id:u32)->f64 {
    return if hit.key==id||hit.key==0 {hit.distance} else {hit.distance+hit.penalty};
}
