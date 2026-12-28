module StudioRenderGrid;
import "portsky_grid_raised.ink" as g;
import "js_math.ink" as m;
import "js_number.ink" as n;

record Dimensions {pixels:f64,colorBytes:f64,textureReadsPerPixel:f64,}
pub fn dimensions(w:f64,h:f64)->Dimensions {
    return Dimensions{pixels:w*h,colorBytes:w*h*4f64,textureReadsPerPixel:1f64};
}
record Rotation {cos:f64,sin:f64,}
pub fn rotation(angle:f64)->Rotation {return Rotation{cos:m.cos(angle),sin:m.sin(angle)};}
fn worldPlan(p:g.Shape_local_0)->g.Shape_world_0 {
    return g.Shape_world_0{kind:p.kind,size:p.size,origin:p.origin,cos:p.cos,sin:p.sin,aspect:p.aspect,gap:p.gap};
}
fn lattice(p:g.Shape_local_0,x:f64,y:f64)->List<f64> {
    let q=g.local(g.Shape_local_0{kind:p.kind,size:p.size,origin:p.origin,cos:p.cos,sin:p.sin,aspect:p.aspect,gap:p.gap},x,y);
    let a=q.at_or(0,0f64);
    let b=q.at_or(1,0f64);
    if p.kind==2f64 {return [a+2f64*b,-a+2f64*b];}
    return [a-b/sqrt(3f64),2f64*b/sqrt(3f64)];
}
fn vertices(p:g.Shape_local_0,i:f64,j:f64,half:f64)->List<List<f64>> {
    let plan=worldPlan(p);
    let root=sqrt(3f64);
    if p.kind==0f64 {
        let x=i+j/2f64;
        let y=j*root/2f64;
        let h=1f64/(2f64*root);
        let d=1f64/root;
        return [g.world(plan,x+0.5f64,y+h),g.world(plan,x,y+d),g.world(plan,x-0.5f64,y+h),
                g.world(plan,x-0.5f64,y-h),g.world(plan,x,y-d),g.world(plan,x+0.5f64,y-h)];
    }
    if p.kind==1f64 {
        let y=j*root/2f64;
        let top=(j+1f64)*root/2f64;
        let a=g.world(plan,i+1f64+j/2f64,y);
        let b=g.world(plan,i+(j+1f64)/2f64,top);
        if half==1f64 {return [a,g.world(plan,i+1f64+(j+1f64)/2f64,top),b];}
        return [g.world(plan,i+j/2f64,y),a,b];
    }
    let x=(i-j)/2f64;
    let y=(i+j+1f64)/4f64;
    return [g.world(plan,x,y-0.25f64),g.world(plan,x+0.5f64,y),g.world(plan,x,y+0.25f64),g.world(plan,x-0.5f64,y)];
}
record Cell {address:List<f64>,center:List<f64>,vertices:List<List<f64>>,edge:f64,}
pub fn cell(p:g.Shape_local_0,x:f64,y:f64)->Cell {
    let a=g.locate(p,x,y);
    return Cell{address:[a.i,a.j,a.half],center:[a.x,a.y],vertices:vertices(p,a.i,a.j,a.half),edge:a.edge};
}
record Box {x0:f64,x1:f64,y0:f64,y1:f64,cx:f64,cy:f64,}
fn box(points:List<List<f64>>)->Box {
    var x0:f64=1e30f64;
    var y0:f64=1e30f64;
    var x1:f64=-1e30f64;
    var y1:f64=-1e30f64;
    var sx:f64=0f64;
    var sy:f64=0f64;
    for q in points {
        let x=q.at_or(0,0f64);
        let y=q.at_or(1,0f64);
        x0=m.min(x0,x);
        y0=m.min(y0,y);
        x1=m.max(x1,x);
        y1=m.max(y1,y);
        sx=sx+x;
        sy=sy+y;
    }
    let count=f64_from_u32(length(points));
    return Box{x0:x0,x1:x1,y0:y0,y1:y1,cx:sx/count,cy:sy/count};
}
record Region {x:f64,y:f64,right:f64,bottom:f64,i:f64,j:f64,rows:f64,halves:f64,count:f64,}
pub fn region(p:g.Shape_local_0,x:f64,y:f64,w:f64,h:f64)->Region {
    let b=box([lattice(p,x,y),lattice(p,x+w,y),lattice(p,x+w,y+h),lattice(p,x,y+h)]);
    let i=floor(b.x0)-2f64;
    let j=floor(b.y0)-2f64;
    let rows=ceil(b.y1)+2f64-j+1f64;
    let halves=if p.kind==1f64 {2f64} else {1f64};
    return Region{x:x,y:y,right:x+w,bottom:y+h,i:i,j:j,rows:rows,halves:halves,count:(ceil(b.x1)+2f64-i+1f64)*rows*halves};
}
pub fn candidate(p:g.Shape_local_0,b:Region,k:f64)->Option<Cell> {
    let row=floor(k/b.halves);
    let column=floor(row/b.rows);
    let i=b.i+column;
    let j=b.j+(row-column*b.rows);
    let half=k-row*b.halves;
    let polygon=vertices(p,i,j,half);
    let bounds=box(polygon);
    if bounds.x1<b.x||bounds.x0>b.right||bounds.y1<b.y||bounds.y0>b.bottom {return None;}
    return Some(Cell{address:[i,j,half],center:[bounds.cx,bounds.cy],vertices:polygon,edge:0f64});
}
fn append(out:Buffer<Cell>,item:Option<Cell>)->Buffer<Cell> {
    return match item {Some(c)=>out.push(c),None=>out,};
}
pub fn enumerate(p:g.Shape_local_0,b:Region,first:f64,count:u32)->List<Cell> {
    let start:Buffer<Cell>=Buffer.empty();
    let out=repeat_until(count,start,fn(s)=>false,fn(i)=>fn(s)=>append(s,candidate(p,b,first+f64_from_u32(i))));
    return out.freeze();
}
pub fn source(p:g.Shape_local_0,w:f64,h:f64,k:f64)->f64 {
    let y=floor(k/w);
    let a=g.locate(p,k-y*w+0.5f64,y+0.5f64);
    if a.edge<p.gap {return -1f64;}
    return m.max(0f64,m.min(h-1f64,floor(a.y)))*w+m.max(0f64,m.min(w-1f64,floor(a.x)));
}
pub fn sources(p:g.Shape_local_0,w:f64,h:f64,first:f64,count:u32)->List<f64> {
    let start:Buffer<f64>=Buffer.empty();
    let out=repeat_until(count,start,fn(s)=>false,fn(i)=>fn(s)=>s.push(source(p,w,h,first+f64_from_u32(i))));
    return out.freeze();
}
