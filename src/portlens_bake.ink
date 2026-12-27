module StudioLensBake;
import "portlens_fieldsolve.ink" as angular;
import "portlens_render.ink" as render;
import "js_math.ink" as m;
import "js_number.ink" as js;

record Grid {size:u32,ox:f64,oz:f64,stride:f64,w:f64,}
record Block {x:f64,z:f64,u:f64,v:f64,radius:f64,}
record Capsule {x:f64,z:f64,dx:f64,dz:f64,r:f64,d:f64,}
fn clamp(x:f64)->f64 {return m.min(1f64,m.max(0f64,x));}
fn inside(c:Capsule,x:f64,z:f64)->Bool {
    let u=x-c.x;
    let v=z-c.z;
    let s=if c.d==0f64 {0f64} else {clamp((u*c.dx+v*c.dz)/c.d)};
    let a=u-c.dx*s;
    let b=v-c.dz*s;
    return a*a+b*b<=c.r*c.r;
}
fn draw(mask:Buffer<f64>,size:u32,c:Capsule,value:f64)->Buffer<f64> {
    let hi=f64_from_u32(size)-1f64;
    let left=m.max(0f64,ceil(c.x+m.min(c.dx,0f64)-c.r));
    let right=m.min(hi,c.x+m.max(c.dx,0f64)+c.r);
    let top=m.max(0f64,ceil(c.z+m.min(c.dz,0f64)-c.r));
    let bottom=m.min(hi,c.z+m.max(c.dz,0f64)+c.r);
    if left>right || top>bottom {return mask;}
    var out:Buffer<f64>=mask;
    let xs=angular.steps(js.uint32(right-left+1f64));
    for row in angular.steps(js.uint32(bottom-top+1f64)) {
        let z=js.uint32(top)+row;
        for col in xs {
            let x=js.uint32(left)+col;
            if inside(c,f64_from_u32(x),f64_from_u32(z)) {out=out.set(z*size+x,value);}
        }
    }
    return out;
}
fn distance(mask:List<f64>,size:u32,w:f64)->List<f64> {
    let rows=angular.steps(size);
    var grid:Buffer<List<f64>>=Buffer.empty();
    for y in rows {
        var row:Buffer<f64>=Buffer.empty();
        for x in rows {row=row.push(mask.at_or(y*size+x,0f64));}
        grid=grid.push(row.freeze());
    }
    return render.distances(grid.freeze(),w);
}
fn solve(mask:List<f64>,size:u32)->List<f64> {
    let top=angular.pyramid(size);
    let fallback=angular.Level{span:1,count:0,stride:0,angle:[]};
    let levels=top.map_indexed(fn(i)=>fn(v)=>top.at_or(length(top)-1-i,fallback));
    return angular.solve(mask,size,levels,false).out;
}
pub fn reach(range:f64,step:f64)->f64 {return ceil(range/step);}
fn grid(source:List<f64>,n:f64,step:f64,range:f64)->Grid {
    var x0:f64=n;
    var x1:f64=0f64;
    var z0:f64=n;
    var z1:f64=0f64;
    for cell in source {
        let x=js.remainder(cell,n);
        let z=floor(cell/n);
        x0=m.min(x0,x);
        x1=m.max(x1,x);
        z0=m.min(z0,z);
        z1=m.max(z1,z);
    }
    let stride=ceil((m.max(x1-x0,z1-z0)+2f64*reach(range,step)+2f64)/127f64);
    return Grid{size:128,stride:stride,w:stride*step,ox:floor((x0+x1)/2f64)-stride*64f64,oz:floor((z0+z1)/2f64)-stride*64f64};
}
fn shoreMask(g:Grid,source:List<f64>,n:f64,blocks:List<Block>)->List<f64> {
    var mask:Buffer<f64>=buffer_fill(g.size*g.size,0f64);
    for k in source {
        let x=js.uint32(js.round((js.remainder(k,n)-g.ox)/g.stride));
        let z=js.uint32(js.round((floor(k/n)-g.oz)/g.stride));
        mask=mask.set(z*g.size+x,1f64);
    }
    for b in blocks {
        let dx=(b.u-b.x)/g.stride;
        let dz=(b.v-b.z)/g.stride;
        let c=Capsule{x:(b.x-g.ox)/g.stride,z:(b.z-g.oz)/g.stride,dx:dx,dz:dz,
            r:m.max(0.54f64,b.radius/g.w),d:dx*dx+dz*dz};
        mask=draw(mask,g.size,c,-1f64);
    }
    return mask.freeze();
}
record Bank {light:List<f64>,size:u32,ox:f64,oz:f64,stride:f64,}
pub fn bank(source:List<f64>,n:f64,step:f64,range:f64,decay:f64,blocks:List<Block>)->Bank {
    let g=grid(source,n,step,range);
    let mask=shoreMask(g,source,n,blocks);
    return reflect(g,mask,range,decay);
}
fn reflect(g:Grid,mask:List<f64>,range:f64,decay:f64)->Bank {
    // A pier or deck can cover the whole patch. Preserve its slot and
    // dimensions so the next patch still follows the correct drain.
    var emits:Bool=false;
    for v in mask {emits=emits||v>0f64;}
    if !emits {
        let dark:Buffer<f64>=buffer_fill(g.size*g.size,0f64);
        return Bank{light:dark.freeze(),size:g.size,ox:g.ox,oz:g.oz,stride:g.stride};
    }
    let field=solve(mask,g.size);
    let distances=distance(mask,g.size,g.w);
    var out:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for d in distances {
        let f=m.min(1f64,field.at_or(i,0f64)/3.141592653589793f64);
        let v=if d<range {js.round(255f64*f*m.exp(-decay*d)*m.min(1f64,(range-d)/2f64))} else {0f64};
        out=out.push(v);
        i=i+1;
    }
    return Bank{light:out.freeze(),size:g.size,ox:g.ox,oz:g.oz,stride:g.stride};
}

record Lamp {x:f64,z:f64,radius:f64,reach:f64,y:f64,step:f64,area:Bool,}
record Box {x:f64,z:f64,u:f64,v:f64,}
record Terrain {n:f64,scale:f64,level:f64,rise:f64,match:List<Bool>,ground:List<f64>,}
record Wall {x:f64,z:f64,u:f64,v:f64,r:f64,base:f64,top:f64,}
record Layout {a:f64,b:f64,xMax:f64,zMax:f64,span:f64,blend:f64,extra:f64,invalid:Bool,}
record Tile {x:f64,z:f64,width:u32,height:u32,size:u32,ox:f64,oz:f64,}
pub fn scale(cell:f64,step:f64)->f64 {return cell/step;}
pub fn center(x:f64,z:f64,step:f64)->Box {
    let a=js.round(x/step);
    let b=js.round(z/step);
    return Box{x:a,z:b,u:a,v:b};
}
record Pool {level:f64,y:f64,box:Box,}
pub fn pools(t:Terrain)->List<Pool> {
    let half=(t.n-1f64)/2f64;
    var result:Buffer<Pool>=Buffer.empty();
    var count:u32=0;
    var k:u32=0;
    for hit in t.match {
        if hit {
            let y=t.ground.at_or(k,0f64);
            let level=js.round(y);
            let x=(js.remainder(f64_from_u32(k),t.n)-half)*t.scale;
            let z=(floor(f64_from_u32(k)/t.n)-half)*t.scale;
            let item=Pool{level:level,y:y,box:Box{x:x,z:z,u:x,v:z}};
            let zero:u32=0;
            let index=repeat_until(count,zero,fn(i)=>result.at_or(i,item).level==level,fn(j)=>fn(i)=>i+1);
            if index==count {
                result=result.push(item);
                count=count+1;
            } else {
                let old=result.at_or(index,item);
                let b=old.box;
                let box=Box{x:m.min(b.x,x),z:m.min(b.z,z),u:m.max(b.u,x),v:m.max(b.v,z)};
                result=result.set(index,Pool{level:level,y:old.y,box:box});
            }
        }
        k=k+1;
    }
    return result.freeze();
}
pub fn layout(s:Lamp,b:Box)->Layout {
    let pad=ceil(s.reach/s.step)+2f64;
    let blend=if s.area {4f64} else {0f64};
    let extra=if s.area {pad} else {1f64};
    let span=128f64-2f64*extra-blend;
    return Layout{a:floor(b.x)-pad+1f64,b:floor(b.z)-pad+1f64,xMax:ceil(b.u)+pad,zMax:ceil(b.v)+pad,
        span:span,blend:blend,extra:extra,invalid:span<=0f64 || !s.area && 2f64*pad-1f64>span};
}
pub fn tile(l:Layout,x:f64,z:f64)->Tile {
    let w=m.min(l.span+l.blend,l.xMax-x);
    let h=m.min(l.span+l.blend,l.zMax-z);
    let span=m.max(w,h)+2f64*l.extra;
    let minimum:u32=16;
    let size=repeat_until(3,minimum,fn(k)=>f64_from_u32(k)>=span,fn(i)=>fn(k)=>k*2);
    return Tile{x:x,z:z,width:js.uint32(w),height:js.uint32(h),size:size,ox:x-l.extra,oz:z-l.extra};
}
fn terrain(t:Terrain,s:Lamp,x:f64,z:f64)->f64 {
    let half=(t.n-1f64)/2f64;
    let i=js.round(x/t.scale)+half;
    let j=js.round(z/t.scale)+half;
    if i<0f64 || j<0f64 || i>=t.n || j>=t.n {return -1f64;}
    let k=js.uint32(i+j*t.n);
    let y=t.ground.at_or(k,0f64);
    if t.match.at_or(k,false) && js.round(y)==t.level {return 1f64;}
    return if m.abs(y-s.y)>t.rise {-1f64} else {0f64};
}
fn blockers(data:Buffer<f64>,walls:List<Wall>,t:Tile,s:Lamp)->Buffer<f64> {
    var mask:Buffer<f64>=data;
    for wall in walls {
        if wall.base<=s.y+0.42f64 && wall.top>=s.y-0.72f64 {
            let dx=(wall.u-wall.x)/s.step;
            let dz=(wall.v-wall.z)/s.step;
            let c=Capsule{x:wall.x/s.step-t.ox,z:wall.z/s.step-t.oz,dx:dx,dz:dz,
                r:m.max(0.54f64,wall.r/s.step),d:dx*dx+dz*dz};
            mask=draw(mask,t.size,c,-1f64);
        }
    }
    return mask;
}
fn raster(t:Tile,s:Lamp,p:Terrain,walls:List<Wall>)->List<f64> {
    var mask:Buffer<f64>=Buffer.empty();
    if s.area {
        let axis=angular.steps(t.size);
        var found:Bool=false;
        for row in axis {
            for col in axis {
                let v=terrain(p,s,t.ox+f64_from_u32(col),t.oz+f64_from_u32(row));
                mask=mask.push(v);
                found=found || v==1f64;
            }
        }
        if !found {return [];}
    } else {
        let c=Capsule{x:s.x/s.step-t.ox,z:s.z/s.step-t.oz,dx:0f64,dz:0f64,r:m.max(0.76f64,s.radius/s.step),d:0f64};
        mask=draw(buffer_fill(t.size*t.size,0f64),t.size,c,1f64);
    }
    return blockers(mask,walls,t,s).freeze();
}
fn shade(s:Lamp,d:f64,emit:Bool,incoming:f64)->f64 {
    if d>=s.reach {return 0f64;}
    let f=1f64-d/s.reach;
    if s.area {return if emit {1f64} else {m.min(1f64,incoming/3.141592653589793f64)*f*f*(1f64+0.7f64*(1f64-f))};}
    let visibility=if emit {1f64} else {m.min(1f64,incoming*m.max(1f64,d/s.radius)*0.51f64)};
    return visibility*f*f*(1f64+1.8f64*(1f64-f));
}
fn fade(light:f64,t:Tile,l:Layout,u:f64,v:f64)->f64 {
    var value:f64=light;
    if t.x>l.a && u<l.blend {value=value*((u+0.5f64)/l.blend);}
    if t.z>l.b && v<l.blend {value=value*((v+0.5f64)/l.blend);}
    if u>=l.span {value=value*(1f64-(u-l.span+0.5f64)/l.blend);}
    if v>=l.span {value=value*(1f64-(v-l.span+0.5f64)/l.blend);}
    return value;
}
record Field {mask:List<f64>,incoming:List<f64>,distance:List<f64>,}
fn intensity(field:Field,l:Layout,t:Tile,s:Lamp,col:u32,row:u32)->f64 {
    let extra=js.uint32(l.extra);
    let k=(row+extra)*t.size+col+extra;
    let mask=field.mask.at_or(k,0f64);
    if mask<0f64 {return 0f64;}
    let u=f64_from_u32(col);
    let v=f64_from_u32(row);
    let d=if s.area {field.distance.at_or(k,0f64)} else {m.hypot_all([(t.x+u)*s.step-s.x,(t.z+v)*s.step-s.z])};
    let light=shade(s,d,mask!=0f64,field.incoming.at_or(k,0f64));
    return js.round(255f64*(if s.area {fade(light,t,l,u,v)} else {light}));
}
// Fully occluded lamps produce no rectangle. An enclosed painted patch or
// a lamp whose entire reach is inside its emitting disc needs no ray pass.
fn needsFlux(mask:List<f64>,t:Tile,s:Lamp)->Bool {
    if !s.area&&s.reach>s.step&&s.reach>s.radius {return true;}
    var i:u32=0;
    var needed:Bool=false;
    for value in mask {
        if value==0f64&&!needed {
            let x=(t.ox+f64_from_u32(rem_or(i,t.size,0)))*s.step-s.x;
            let z=(t.oz+f64_from_u32(quot_or(i,t.size,0)))*s.step-s.z;
            needed=s.area||m.hypot_all([x,z])<s.reach;
        }
        i=i+1;
    }
    return needed;
}
fn illuminate(t:Tile,l:Layout,s:Lamp,mask:List<f64>)->List<f64> {
    var emits:Bool=false;
    for v in mask {emits=emits||v>0f64;}
    if !emits {return [];}
    let trace=needsFlux(mask,t,s);
    let field=Field{mask:mask,incoming:if trace {solve(mask,t.size)} else {[]},
        distance:if trace&&s.area {distance(mask,t.size,s.step)} else {[]}};
    let cols=angular.steps(t.width);
    var light:Buffer<f64>=Buffer.empty();
    var lit:Bool=false;
    for row in angular.steps(t.height) {
        for col in cols {
            let value=intensity(field,l,t,s,col,row);
            light=light.push(value);
            lit=lit||value>0f64;
        }
    }
    return if lit {light.freeze()} else {[]};
}
pub fn bake(l:Layout,t:Tile,s:Lamp,p:Terrain,walls:List<Wall>)->List<f64> {
    return illuminate(t,l,s,raster(t,s,p,walls));
}

record Output {x:f64,z:f64,width:u32,height:u32,light:List<f64>,}
pub fn project(l:Layout,s:Lamp,p:Terrain,walls:List<Wall>)->List<Output> {
    var out:Buffer<Output>=Buffer.empty();
    let xs=angular.steps(js.uint32(ceil((l.xMax-l.a)/l.span)));
    for row in angular.steps(js.uint32(ceil((l.zMax-l.b)/l.span))) {
        let z=l.b+f64_from_u32(row)*l.span;
        for col in xs {
            let x=l.a+f64_from_u32(col)*l.span;
            let t=tile(l,x,z);
            let data=bake(l,t,s,p,walls);
            if length(data)>0 {
                out=out.push(Output{x:x,z:z,width:t.width,height:t.height,light:data});
            }
        }
    }
    return out.freeze();
}
