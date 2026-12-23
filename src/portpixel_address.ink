module StudioPortPixelAddress;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "rig.ink" as r;

record Row { x:f64,y:f64,sx:f64,sy:f64,anchor:f64, }
record Change { row:u32,offset:List<f64>,scale:List<f64>, }
fn base()->Row { return Row{x:0f64,y:0f64,sx:1f64,sy:1f64,anchor:0f64}; }
pub fn registers(changes:List<Change>,height:u32)->List<Row> {
    var current:Row=base();
    var next:u32=0;
    var rows:Buffer<Row>=Buffer.empty();
    let ticks:Buffer<u32>=buffer_fill(height,0);
    var y:u32=0;
    for tick in ticks.freeze() {
        let q=changes.at_or(next,Change{row:height,offset:[],scale:[]});
        if q.row==y {
            current=Row{x:q.offset.at_or(0,current.x),y:q.offset.at_or(1,current.y),
                sx:q.scale.at_or(0,current.sx),sy:q.scale.at_or(1,current.sy),
                anchor:if length(q.scale)>0 { f64_from_u32(y) } else { current.anchor }};
            next=next+1;
        }
        rows=rows.push(current);
        y=y+1;
    }
    return rows.freeze();
}
fn wrap(v:f64)->f64 {
    let t=n.remainder(v,1f64);
    return if t<0f64 { t+1f64 } else { t };
}
record Op { kind:String,cx:f64,cy:f64,a:f64,b:f64,c:f64,d:f64,e:f64,f:f64,rows:List<Row>, }
pub fn rotation(cx:f64,cy:f64,turns:f64,rate:f64,time:f64)->Op {
    let theta=wrap(turns+rate*time)*6.283185307179586f64;
    return Op{kind:"rotate",cx:cx,cy:cy,a:m.cos(theta),b:m.sin(theta),c:0f64,d:0f64,e:0f64,f:0f64,rows:[]};
}
pub fn zoom(cx:f64,cy:f64,x:f64,y:f64)->Op {
    return Op{kind:"zoom",cx:cx,cy:cy,a:x,b:y,c:0f64,d:0f64,e:0f64,f:0f64,rows:[]};
}
pub fn rows(table:List<Row>)->Op {
    return Op{kind:"rows",cx:0f64,cy:0f64,a:0f64,b:0f64,c:0f64,d:0f64,e:0f64,f:0f64,rows:table};
}
pub fn tunnel(cx:f64,cy:f64,depth:f64,inner:f64,outer:f64,turns:f64,spin:f64,scroll:f64,travel:f64,clockwise:Bool,time:f64)->Op {
    return Op{kind:"tunnel",cx:cx,cy:cy,a:depth,b:inner,c:outer,d:wrap(turns+spin*time),
        e:scroll+travel*time,f:if clockwise { 1f64 } else { -1f64 },rows:[]};
}
fn step(op:Op,w:f64,h:f64,p:r.Point)->r.Point {
    if p.z==0f64 { return p; }
    if op.kind=="rotate" {
        let aspect=w/h;
        let x=(p.x-op.cx)*aspect;
        let y=p.y-op.cy;
        return r.point(op.cx+(op.a*x+op.b*y)/aspect,op.cy-op.b*x+op.a*y,1f64);
    }
    if op.kind=="zoom" { return r.point(op.cx+(p.x-op.cx)/op.a,op.cy+(p.y-op.cy)/op.b,1f64); }
    if op.kind=="tunnel" {
        let x=(p.x-op.cx)*w/m.min(w,h);
        let y=(p.y-op.cy)*h/m.min(w,h);
        let radius=m.hypot(x,y);
        if radius<op.b || radius>op.c { return r.point(p.x,p.y,0f64); }
        return r.point(wrap(op.f*m.atan2(y,x)/6.283185307179586f64+op.d),op.a/radius+op.e,1f64);
    }
    let x=p.x*w;
    let y=p.y*h;
    let row=op.rows.at_or(n.uint32(m.max(0f64,m.min(h-1f64,floor(y)))),base());
    let u=if row.sx==1f64 { x } else { floor(x/row.sx)*row.sx+0.5f64 };
    let v=if row.sy==1f64 { y } else { row.anchor+floor((y-row.anchor)/row.sy)*row.sy+0.5f64 };
    return r.point((u+row.x)/w,(v+row.y)/h,1f64);
}
pub fn batch(ops:List<Op>,w:u32,h:u32,start:u32,count:u32)->List<f64> {
    let width=f64_from_u32(w);
    let height=f64_from_u32(h);
    var data:Buffer<f64>=Buffer.empty();
    let ticks:Buffer<u32>=buffer_fill(count,0);
    var i:u32=0;
    for tick in ticks.freeze() {
        let u=(f64_from_u32(rem_or(start+i,w,0))+0.5f64)/width;
        let v=(f64_from_u32(quot_or(start+i,w,0))+0.5f64)/height;
        let p=foldl(ops,r.point(u,v,1f64),fn(op)=>fn(q)=>step(op,width,height,q));
        data=data.push(p.x).push(p.y).push(p.z);
        i=i+1;
    }
    return data.freeze();
}
