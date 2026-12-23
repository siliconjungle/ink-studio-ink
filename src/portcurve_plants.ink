module StudioPlants;
import "rig.ink" as r;
import "js_math.ink" as m;

fn p(a:List<f64>)->r.Point {return r.point(a.at_or(0,0f64),a.at_or(1,0f64),a.at_or(2,0f64));}
fn xyz(v:r.Point)->List<f64> {return [v.x,v.y,v.z];}
fn mag(v:r.Point)->f64 {return m.hypot_all(xyz(v));}
fn norm(v:r.Point)->r.Point {
    let d=mag(v);
    return if d>0.000000001f64 {r.point(v.x/d,v.y/d,v.z/d)} else {r.point(0f64,1f64,0f64)};
}
fn mad(a:r.Point,b:r.Point,k:f64)->r.Point {return r.add(a,r.scale(b,k));}
fn rotate(v:r.Point,axis:r.Point,angle:f64)->r.Point {
    let c=m.cos(angle);
    let first=mad(r.scale(v,c),r.cross(axis,v),m.sin(angle));
    return mad(first,axis,r.dot(axis,v)*(1f64-c));
}
record Token {op:u32,args:List<f64>,}
record Frame {pos:r.Point,heading:r.Point,up:r.Point,radius:f64,}
record Config {angle:f64,run:f64,stack:u32,}
record Event {position:List<f64>,forward:List<f64>,up:List<f64>,radius:f64,depth:u32,draw:Bool,mark:Bool,next:List<f64>,tip:f64,}
record Tape {events:List<Event>,error:u32,}
pub fn magnitude(v:List<f64>)->f64 {return mag(p(v));}
pub fn normal(v:List<f64>)->List<f64> {return xyz(norm(p(v)));}
pub fn perpendicular(v:List<f64>,w:List<f64>)->f64 {return mag(r.cross(p(v),p(w)));}
pub fn initial(origin:List<f64>,forward:List<f64>,up:List<f64>,radius:f64)->Frame {
    let direction=norm(p(forward));
    let vertical=norm(mad(p(up),direction,-r.dot(p(up),direction)));
    return Frame{pos:p(origin),heading:direction,up:vertical,radius:radius};
}
fn move(f:Frame,t:Token,c:Config)->Frame {
    let a=t.args.at_or(0,c.angle);
    let turn=if t.op==7 || t.op==9 || t.op==11 {-a} else {a};
    if t.op==3 || t.op==4 {
        return Frame{pos:mad(f.pos,f.heading,t.args.at_or(0,c.run)),heading:f.heading,up:f.up,radius:t.args.at_or(1,f.radius)};
    }
    if t.op==5 {return Frame{pos:f.pos,heading:f.heading,up:f.up,radius:t.args.at_or(0,0f64)};}
    if t.op==6 || t.op==7 {return Frame{pos:f.pos,heading:rotate(f.heading,f.up,turn),up:f.up,radius:f.radius};}
    if t.op==8 || t.op==9 {
        let side=norm(r.cross(f.heading,f.up));
        return Frame{pos:f.pos,heading:rotate(f.heading,side,turn),up:rotate(f.up,side,turn),radius:f.radius};
    }
    if t.op==10 || t.op==11 {return Frame{pos:f.pos,heading:f.heading,up:rotate(f.up,f.heading,turn),radius:f.radius};}
    return f;
}
fn valid(x:f64)->Bool {return is_finite(x) && m.abs(x)<=1000000f64;}
fn fail(t:Token,c:Config,depth:u32,next:Frame)->u32 {
    if t.op==1 && depth>=c.stack {return 1;}
    if t.op==2 && depth==0 {return 2;}
    if t.op==3 || t.op==4 {
        if t.args.at_or(0,c.run)<0f64 || next.radius<=0.00000001f64 {return 3;}
        if !valid(next.pos.x) || !valid(next.pos.y) || !valid(next.pos.z) {return 4;}
    }
    if t.op==5 && next.radius<=0.00000001f64 {return 5;}
    return 0;
}
fn event(f:Frame,t:Token,c:Config,depth:u32,next:Frame)->Event {
    let draw=t.op==3 && t.args.at_or(0,c.run)>0.00000001f64;
    return Event{position:xyz(f.pos),forward:xyz(f.heading),up:xyz(f.up),radius:f.radius,depth:depth,draw:draw,mark:t.op==12,next:if draw {xyz(next.pos)} else {[]},tip:next.radius};
}
pub fn interpret(tokens:List<Token>,start:Frame,c:Config)->Tape {
    var stack:Buffer<Frame>=buffer_fill(c.stack,start);
    var out:Buffer<Event>=Buffer.empty();
    var depth:u32=0;
    var state:Frame=start;
    var error:u32=0;
    for t in tokens {
        if error==0 {
            let next=move(state,t,c);
            error=fail(t,c,depth,next);
            out=out.push(event(state,t,c,depth,next));
            if t.op==1 && error==0 {stack=stack.set(depth,state);depth=depth+1;}
            if t.op==2 && error==0 {depth=depth-1;state=stack.at_or(depth,start);} else {state=next;}
        }
    }
    if error==0 && depth!=0 {error=6;}
    return Tape{events:out.freeze(),error:error};
}
pub fn argument(value:f64,scale:f64,offset:f64)->f64 {return value*scale+offset;}
record Choice {weight:f64,roll:f64,}
pub fn winnerIndex(options:List<Choice>)->u32 {
    var winner:u32=0;
    var total:f64=0f64;
    var index:u32=0;
    for option in options {
        index=index+1;
        total=total+option.weight;
        if option.roll*total<option.weight {winner=index;}
    }
    return winner;
}
record Box {min:List<f64>,max:List<f64>,}
pub fn bounds(outline:List<List<f64>>)->Box {
    var lo:f64=1000000f64;
    var hi:f64=-1000000f64;
    var bottom:f64=1000000f64;
    var top:f64=-1000000f64;
    for row in outline {
        let a=p(row);
        lo=m.min(lo,a.x);
        hi=m.max(hi,a.x);
        bottom=m.min(bottom,a.y);
        top=m.max(top,a.y);
    }
    return Box{min:[lo,bottom],max:[hi,top]};
}
fn contains(a:r.Point,b:r.Point,x:f64,y:f64)->Bool {
    let dx=b.x-a.x;
    let dy=b.y-a.y;
    let eps=0.00000001f64;
    return m.abs((x-a.x)*dy-(y-a.y)*dx)<=eps*m.hypot_all([dx,dy]) &&
        x>=m.min(a.x,b.x)-eps && x<=m.max(a.x,b.x)+eps && y>=m.min(a.y,b.y)-eps && y<=m.max(a.y,b.y)+eps;
}
pub fn inside(outline:List<List<f64>>,x:f64,y:f64)->Bool {
    var b:r.Point=p(outline.at_or(length(outline)-1,[]));
    var odd:Bool=false;
    var edge:Bool=false;
    for row in outline {
        let a=p(row);
        if contains(a,b,x,y) {edge=true;}
        if (a.y>y)!=(b.y>y) && x<a.x+(y-a.y)*(b.x-a.x)/(b.y-a.y) {odd=!odd;}
        b=a;
    }
    return edge || odd;
}
pub fn lift(rows:List<List<f64>>)->List<List<f64>> {return rows.map(fn(row)=>xyz(p(row)));}
pub fn direction(root:List<f64>,toward:List<f64>)->List<f64> {return xyz(r.sub(p(toward),p(root)));}
pub fn probes(position:List<f64>,step:f64)->List<List<f64>> {
    let a=p(position);
    let d=step*0.2f64;
    return [[a.x+d,a.y,a.z],[a.x-d,a.y,a.z],[a.x,a.y+d,a.z],[a.x,a.y-d,a.z],[a.x,a.y,a.z+d],[a.x,a.y,a.z-d]];
}
fn diff(rows:List<f64>,i:u32,d:f64)->f64 {
    let delta=rows.at_or(i,0f64)-rows.at_or(i+1,0f64);
    return if is_finite(delta) {delta/(2f64*d)} else {0f64};
}
pub fn gradient(values:List<f64>,step:f64)->List<f64> {
    let d=step*0.2f64;
    let v=r.point(diff(values,0,d),diff(values,2,d),diff(values,4,d));
    let size=mag(v);
    return if size>0.00000001f64 && is_finite(size) {xyz(r.scale(v,1f64/size))} else {[0f64,0f64,0f64]};
}
record Growth {step:f64,inertia:f64,waterBias:f64,gravityBias:f64,jitter:f64,}
record Aim {direction:List<f64>,samples:List<List<f64>>,alignment:f64,}
record Choices {side:List<f64>,choices:List<Aim>,}
fn aim(pos:r.Point,direct:r.Point,delta:r.Point,step:f64)->Aim {
    let v=norm(delta);
    let probes=[0.25f64,0.5f64,0.75f64,1f64].map(fn(t)=>xyz(mad(pos,v,step*t)));
    return Aim{direction:xyz(v),samples:probes,alignment:r.dot(v,direct)};
}
fn choices(origin:r.Point,direct:r.Point,outward:r.Point,step:f64)->Choices {
    let axis=if m.abs(direct.y)<0.94f64 {r.point(0f64,1f64,0f64)} else {r.point(1f64,0f64,0f64)};
    let side=norm(r.cross(direct,axis));
    let across=r.cross(direct,side);
    let rows=[direct,mad(direct,outward,1.6f64),mad(direct,side,0.9f64),mad(direct,side,-0.9f64),mad(direct,across,0.9f64),mad(direct,across,-0.9f64)];
    return Choices{side:xyz(side),choices:rows.map(fn(v)=>aim(origin,direct,v,step))};
}
pub fn alternatives(c:Growth,origin:List<f64>,heading:List<f64>,branch:Bool,down:List<f64>,wet:List<f64>,near:Bool,outward:List<f64>,dice:List<f64>)->Choices {
    let inertia=if branch {m.max(1f64,c.inertia*3f64)} else {c.inertia};
    let intent=mad(mad(r.scale(p(heading),inertia),p(down),c.gravityBias),p(wet),c.waterBias);
    let random=p(dice.map(fn(x)=>x-0.5f64));
    let direct=norm(mad(mad(intent,random,c.jitter),p(outward),if near {0.4f64} else {0f64}));
    return choices(p(origin),direct,p(outward),c.step);
}
record Score {alignment:f64,wet:f64,valid:Bool,}
pub fn best(rows:List<Score>,bias:f64)->u32 {
    var winner:u32=length(rows);
    var highest:f64=-10000000000000f64;
    var i:u32=0;
    for row in rows {
        let score=row.alignment+row.wet*bias;
        if row.valid && score>highest {winner=i;highest=score;}
        i=i+1;
    }
    return winner;
}
pub fn branch(direction:List<f64>,side:List<f64>,roll:f64)->List<f64> {
    return xyz(norm(mad(p(direction),p(side),if roll<0.5f64 {-1.65f64} else {1.65f64})));
}
pub fn close(distance:f64,clearance:f64,step:f64)->Bool {return distance<clearance+step*1.7f64;}
pub fn maximum(size:f64,step:f64)->f64 {return ceil(size/step);}
