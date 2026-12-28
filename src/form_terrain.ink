module StudioFormTerrain;
import "rig.ink" as r;
import "geometry_math.ink" as g;
import "geometry_profile.ink" as poly;
import "geometry_curve.ink" as curve;
import "geometry_sdf.ink" as sdf;
import "sculpt.ink" as sculpt;
import "js_math.ink" as m;
import "form_stone.ink" as s;
import "portcurve_shared.ink" as fields;

record Mud {scale:f64,crack:f64,curl:f64,depth:f64,seed:f64,}
record Clay {height:f64,crack:f64,}
pub fn clay()->Mud {return Mud{scale:0.7f64,crack:0.05f64,curl:0.05f64,depth:0.08f64,seed:3f64};}
fn jitter(x:f64,z:f64,k:f64,seed:f64)->f64 {
    let a=m.sin(x*127.1f64+z*311.7f64+k*74.7f64+seed*19.19f64)*43758.5453f64;
    return a-floor(a);
}
// kw-erode.edge2 measures distance to the bisector, not F2 minus F1.
fn edge(p:r.Point,seed:f64)->f64 {
    var a:r.Point=r.zero();
    var b:r.Point=r.zero();
    var first:f64=9f64;
    var second:f64=9f64;
    for j in 0..3 {
        let z=floor(p.z)+f64_from_u32(j)-1f64;
        for i in 0..3 {
            let x=floor(p.x)+f64_from_u32(i)-1f64;
            let q=r.point(x+jitter(x,z,1f64,seed),0f64,z+jitter(x,z,2f64,seed));
            let d=r.dot(r.sub(q,p),r.sub(q,p));
            if d<first {b=a;second=first;a=q;first=d;}
            else {if d<second {b=q;second=d;}}
        }
    }
    return m.abs(r.dot(r.sub(p,g.lerp(a,b,0.5f64)),g.norm(r.sub(b,a),r.zero())));
}
pub fn mud(o:Mud,x:f64,z:f64)->Clay {
    let e=edge(r.scale(r.point(x,0f64,z),1f64/o.scale),o.seed)*o.scale;
    let t=r.sat(e/(1.4f64*o.crack));
    let h=if e<o.crack {o.depth*(e/o.crack-1f64)} else {o.curl*(m.exp((o.crack-e)/0.08f64)-0.3f64)};
    return Clay{height:h,crack:1f64-t*t*(3f64-2f64*t)};
}
record Stairs {at:r.Point,dir:r.Point,count:u32,rise:f64,run:f64,width:f64,jitter:f64,wear:f64,round:f64,seed:f64,}
pub fn stairway(at:r.Point)->Stairs {
    return Stairs{at:at,dir:r.point(0f64,0f64,-1f64),count:5,rise:0.2f64,run:0.36f64,width:1.4f64,
        jitter:0.02f64,wear:0.035f64,round:0.03f64,seed:109f64};
}
record Block {axes:r.Matrix,local:List<poly.Plane>,center:r.Point,planes:List<poly.Plane>,round:f64,}
fn pair(axis:r.Point,d:f64)->List<poly.Plane> {return [s.plane(axis,d),s.plane(r.scale(axis,-1f64),d)];}
fn block(o:Stairs,c:r.Point,w:r.Point,d:r.Point,depth:f64,state:f64)->Block {
    let angle=(s.draw(state)-0.5f64)*0.04f64;
    let x=g.mad(r.scale(w,m.cos(angle)),d,m.sin(angle));
    let z=g.mad(r.scale(d,m.cos(angle)),w,0f64-m.sin(angle));
    let hx=o.width*0.5f64*(0.97f64+0.06f64*s.draw(s.next(state)));
    let wear=o.wear*(0.6f64+0.8f64*s.draw(s.next(s.next(state))));
    let axes=r.axes(x,s.up(),z);
    let nose=s.plane(g.unit(r.point(0f64,1f64,-1f64)),sqrt(0.5f64)*(o.rise+depth)*0.5f64-wear);
    let local=pair(r.identity().x,hx).concat(pair(s.up(),o.rise*0.5f64)).concat(pair(r.identity().z,depth*0.5f64)).concat([nose]);
    return Block{axes:axes,local:local,center:c,planes:s.world(axes,local),round:o.round};
}
pub fn steps(o:Stairs)->List<Block> {
    let d=g.norm(r.point(o.dir.x,0f64,o.dir.z),r.zero());
    let w=r.point(0f64-d.z,0f64,d.x);
    var state:f64=s.dice(o.seed);
    var out:Buffer<Block>=Buffer.empty();
    for i in fields.indices(o.count) {
        let k=f64_from_u32(i);
        let depth=o.run*choose(i+1==o.count,1f64,1.6f64);
        let base=g.mad(o.at,d,o.run*k+depth*0.5f64);
        let x=base.x+w.x*(s.draw(s.next(state))-0.5f64)*o.jitter*2f64;
        state=s.next(s.next(state));
        let y=base.y+o.rise*(k+0.5f64)+(s.draw(state)-0.5f64)*o.jitter;
        let z=base.z+w.z*(s.draw(s.next(state))-0.5f64)*o.jitter*2f64;
        state=s.next(s.next(state));
        out=out.push(block(o,r.point(x,y,z),w,d,depth,state));
        state=s.next(s.next(state));
    }
    return out.freeze();
}
pub fn distance(b:Block,p:r.Point)->f64 {return poly.convex(b.planes,p,b.center,b.round);}
pub fn samples(b:Block,res:f64)->List<r.Point> {return s.surface(s.cut(b.local),b.center,b.axes,res);}

record Fence {gap:f64,height:f64,radius:f64,railRadius:f64,rails:List<f64>,lean:f64,broken:f64,sag:f64,seed:f64,}
pub fn timber()->Fence {
    return Fence{gap:0.9f64,height:0.9f64,radius:0.05f64,railRadius:0.025f64,rails:[0.35f64,0.72f64],
        lean:0.12f64,broken:0.15f64,sag:0.03f64,seed:113f64};
}
record Post {base:r.Point,slope:r.Point,height:f64,}
record Rail {points:List<r.Point>,base:f64,tip:f64,}
pub fn tube(rail:Rail)->sculpt.Model {
    return sdf.tube(sdf.path(rail.points),[rail.base,rail.tip,rail.tip,rail.tip],rail.base);
}
fn crossbar(a:Post,b:Post,y:f64,o:Fence)->Rail {
    let p=g.mad(a.base,a.slope,y);
    let q=g.mad(b.base,b.slope,y);
    let mid=r.sub(g.lerp(p,q,0.5f64),r.scale(s.up(),o.sag));
    return Rail{points:[p,mid,q],base:o.railRadius,tip:o.railRadius};
}
pub fn fence(path:List<r.Point>,ground:fn(f64,f64)->f64,o:Fence)->List<Rail> {
    let placements=curve.place(path,curve.Spacing{..curve.spacing(),gap:o.gap});
    return buildFence(placements.map(fn(q)=>r.point(q.p.x,ground(q.p.x,q.p.z),q.p.z)),o);
}
fn buildFence(bases:List<r.Point>,o:Fence)->List<Rail> {
    var posts:Buffer<Post>=Buffer.empty();
    var out:Buffer<Rail>=Buffer.empty();
    var state:f64=s.dice(o.seed);
    for p in bases {
        let x=(s.draw(s.next(state))-0.5f64)*o.lean*2f64;
        state=s.next(s.next(state));
        let slope=r.point(x,1f64,(s.draw(state)-0.5f64)*o.lean*2f64);
        state=s.next(state);
        let h=o.height*(0.9f64+0.2f64*s.draw(state));
        posts=posts.push(Post{base:p,slope:slope,height:h});
        out=out.push(Rail{points:[g.mad(p,s.up(),-0.15f64),g.mad(p,slope,h)],base:o.radius,tip:o.radius*0.9f64});
    }
    let rows=posts.freeze();
    var previous:Post=Post{base:r.zero(),slope:s.up(),height:0f64};
    for post in rows {
        if previous.height!=0f64 {
            for y in o.rails {
                state=s.next(state);
                if s.draw(state)>=o.broken {out=out.push(crossbar(previous,post,y,o));}
            }
        }
        previous=post;
    }
    return out.freeze();
}

record Basalt {at:r.Point,radius:f64,extent:f64,gap:f64,bevel:f64,depth:f64,seed:f64,}
pub fn basalt()->Basalt {
    return Basalt{at:r.zero(),radius:0.35f64,extent:3f64,gap:0.03f64,bevel:0.03f64,depth:2f64,seed:7f64};
}
record Column {i:f64,j:f64,x:f64,z:f64,top:f64,tiltX:f64,tiltZ:f64,random:f64,}
record Columns {spec:Basalt,cells:List<Column>,index:List<u32>,side:u32,center:r.Point,bound:f64,}
fn hash(i:f64,j:f64,seed:f64)->f64 {
    let v=m.sin(i*127.1f64+j*311.7f64+seed*74.7f64)*43758.5453f64;
    return v-floor(v);
}
fn offset(j:f64)->f64 {return j*0.5f64-floor(j*0.5f64);}
fn column(o:Basalt,i:f64,j:f64)->Column {
    let x=o.at.x+sqrt(3f64)*o.radius*(i+offset(j));
    let z=o.at.z+1.5f64*o.radius*j;
    let k=hash(i,j,o.seed);
    return Column{i:i,j:j,x:x,z:z,top:o.at.y+1f64+k*0.6f64,random:k,
        tiltX:(hash(i+7f64,j,o.seed)-0.5f64)*0.12f64,tiltZ:(hash(i,j+7f64,o.seed)-0.5f64)*0.12f64};
}
// The selector may omit a site or replace its top and two gradients.
pub fn selectedColumns(o:Basalt,select:fn(Column)->Option<Column>)->Columns {
    let n=ceil(o.extent/(1.5f64*o.radius))+1f64;
    let side=g.unsigned(2f64*n+1f64);
    let indices=fields.indices(side);
    var choices:Buffer<Option<Column>>=Buffer.empty();
    for j in indices {
        for i in indices {
            choices=choices.push(select(column(o,f64_from_u32(i)-n,f64_from_u32(j)-n)));
        }
    }
    return assemble(o,side,choices.freeze());
}
fn assemble(o:Basalt,side:u32,choices:List<Option<Column>>)->Columns {
    var rows:Buffer<Column>=Buffer.empty();
    var index:Buffer<u32>=Buffer.empty();
    var count:u32=0;
    var hi:f64= -1e9f64;
    for choice in choices {
        var id:u32=0;
        if choice.fold(fn(q)=>true,fn(unit)=>false) {
            let cell=choice.fold(fn(q)=>q,fn(unit)=>emptyCell());
            rows=rows.push(cell);
            hi=r.max(hi,cell.top);
            count=count+1;
            id=count;
        }
        index=index.push(id);
    }
    let center=r.point(o.at.x,(o.at.y-o.depth+hi)*0.5f64,o.at.z);
    let bound=m.hypot(o.extent+o.radius*2f64,(hi-o.at.y+o.depth)*0.5f64+0.5f64);
    return Columns{spec:o,cells:rows.freeze(),index:index.freeze(),side:side,center:center,bound:bound};
}
pub fn columns(o:Basalt)->Columns {
    return selectedColumns(o,fn(c)=>if m.hypot(c.x-o.at.x,c.z-o.at.z)<=o.extent {Some(c)} else {None});
}
fn lookup(grid:Columns,i:f64,j:f64)->u32 {
    let width=f64_from_u32(grid.side);
    let n=(width-1f64)*0.5f64;
    if m.abs(i)>n || m.abs(j)>n {return 0;}
    return grid.index.at_or(g.unsigned((j+n)*width+i+n),0);
}
fn hex(x:f64,z:f64,radius:f64)->f64 {
    let cosine=0.866025404f64;
    let a=m.abs(z);
    let b=m.abs(x);
    let d=2f64*r.min(0.5f64*b-cosine*a,0f64);
    let u=a+d*cosine;
    let v=b-d*0.5f64-radius*cosine;
    let h=m.hypot(u-r.max(-0.5f64*radius,r.min(0.5f64*radius,u)),v);
    return choose(v==0f64,0f64,choose(v<0f64,0f64-h,h));
}
fn height(c:Column,x:f64,z:f64)->f64 {return c.top+c.tiltX*x+c.tiltZ*z;}
fn cellDistance(o:Basalt,c:Column,p:r.Point)->f64 {
    let x=p.x-c.x;
    let z=p.z-c.z;
    let a=hex(x,z,o.radius-o.gap*0.5f64)+o.bevel;
    let b=p.y-height(c,x,z)+o.bevel;
    let h=r.min(r.max(a,b),0f64)+m.hypot(r.max(a,0f64),r.max(b,0f64))-o.bevel;
    return r.max(h,o.at.y-o.depth-p.y);
}
fn emptyCell()->Column {return Column{i:0f64,j:0f64,x:0f64,z:0f64,top:0f64,tiltX:0f64,tiltZ:0f64,random:0f64};}
pub fn columnDistance(grid:Columns,p:r.Point)->f64 {
    let o=grid.spec;
    let j=floor((p.z-o.at.z)/(1.5f64*o.radius)+0.5f64);
    let i=floor((p.x-o.at.x)/(sqrt(3f64)*o.radius)-offset(j)+0.5f64);
    var d:f64=1e9f64;
    for z in 0..3 {
        for x in 0..3 {
            let id=lookup(grid,i+f64_from_u32(x)-1f64,j+f64_from_u32(z)-1f64);
            if id!=0 {d=r.min(d,cellDistance(o,grid.cells.at_or(id-1,emptyCell()),p));}
        }
    }
    return choose(d>1e8f64,1f64,d);
}
fn lower(grid:Columns,c:Column,res:f64)->f64 {
    var bottom:f64=c.top;
    for z in 0..3 {
        for x in 0..3 {
            let id=lookup(grid,c.i+f64_from_u32(x)-1f64,c.j+f64_from_u32(z)-1f64);
            if id==0 {bottom=r.min(bottom,grid.spec.at.y-0.3f64);}
            else {bottom=r.min(bottom,grid.cells.at_or(id-1,c).top);}
        }
    }
    return r.max(grid.spec.at.y-grid.spec.depth,bottom-res*2f64);
}
pub fn columnSamples(grid:Columns,res:f64)->List<r.Point> {
    if res<=0f64 {return [];}
    let radius=grid.spec.radius;
    let steps=fields.indices(g.unsigned(floor(2f64*radius/(res*0.8f64)))+1);
    let angles=fields.indices(g.unsigned(ceil(s.tau()*radius/res)));
    let ring=angles.map(fn(k)=>r.scale(s.radial(f64_from_u32(k)/f64_from_u32(length(angles))*s.tau()),radius));
    var out:Buffer<r.Point>=Buffer.empty();
    for c in grid.cells {
        for i in steps {
            let a=f64_from_u32(i)*res*0.8f64-radius;
            for j in steps {
                let b=f64_from_u32(j)*res*0.8f64-radius;
                if hex(a,b,radius)<0f64 {out=out.push(r.point(c.x+a,height(c,a,b),c.z+b));}
            }
        }
        let stop=lower(grid,c,res);
        var y:f64=c.top;
        while y>=stop limit 65536 {
            for q in ring {out=out.push(r.point(c.x+q.x,y,c.z+q.z));}
            y=y-res*0.87f64;
        }
    }
    return out.freeze();
}
