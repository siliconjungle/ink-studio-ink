module Studio.GeometryRoutesSections;
import "geometry_routes_hull.ink" as hull;
import "geometry_profile.ink" as p;
import "geometry_plans.ink" as plan;
import "geometry_math.ink" as m;
import "js_math.ink" as js;
import "rig.ink" as v;

// Positive lateral coordinates follow the left normal in XZ. A rectangular
// section gets a round cap at bends. Explicit bands cover the arc and its
// bevel only on the sides occupied by that band.
record Range {low:f64,high:f64,}
record Band {lateral:Range,vertical:Range,}
record Section {halfWidth:f64,below:f64,above:f64,sectionBands:Option<List<Band>>,}
pub fn range(low:f64,high:f64)->Range {return Range{low:low,high:high};}
pub fn band(left:f64,right:f64,low:f64,high:f64)->Band {
    return Band{lateral:range(left,right),vertical:range(low,high)};
}
pub fn deck(halfWidth:f64,below:f64,above:f64)->Section {
    return Section{halfWidth:halfWidth,below:below,above:above,sectionBands:None};
}
pub fn bands(rows:List<Band>)->Section {return Section{..deck(0f64,0f64,0f64),sectionBands:Some(rows)};}
fn ordered(q:Range)->Bool {return hull.scalar(q.low) && hull.scalar(q.high) && q.low<=q.high;}
fn nonnegative(x:f64)->Bool {return is_finite(x) && x>=0f64;}
fn values(s:Section)->Result<List<Band>,String> {
    if s.sectionBands==None {
        if !nonnegative(s.halfWidth) || !nonnegative(s.below) || !nonnegative(s.above) {
            return Err("A route section needs finite nonnegative dimensions");
        }
        return Ok([band(-s.halfWidth,s.halfWidth,-s.below,s.above)]);
    }
    let rows=s.sectionBands.fold(fn(q)=>q,fn(u)=>[]);
    if length(rows)==0 || length(rows)>16 || !foldl(rows,true,fn(b)=>fn(ok)=>ok && ordered(b.lateral)&&ordered(b.vertical)) {
        return Err("Route section bands need ordered finite lateral and vertical intervals");
    }
    return Ok(rows);
}
fn ticks(r:Range,spacing:f64)->f64 {return ceil((r.high-r.low)/spacing);}
fn value(r:Range,i:f64,n:f64)->f64 {
    return if n==0f64 {r.low} else {r.low+(r.high-r.low)*i/n};
}
record Grid {rows:List<Band>,spacing:f64,rounded:Bool,rowSamples:f64,}
fn grid(section:Section,spacing:f64)->Result<Grid,String> {
    let rows=values(section)?;
    var samples:f64=0f64;
    for row in rows {
        samples=samples+(ticks(row.lateral,spacing)+1f64)*(ticks(row.vertical,spacing)+1f64);
    }
    return Ok(Grid{rows:rows,spacing:spacing,rounded:section.sectionBands==None,rowSamples:samples});
}
record Span {start:v.Point,end:v.Point,delta:v.Point,run:f64,normal:p.UV,rows:f64,}
fn span(a:v.Point,b:v.Point,spacing:f64)->Span {
    let d=v.sub(b,a);
    let run=js.hypot(d.x,d.z);
    return Span{start:a,end:b,delta:d,run:run,normal:p.uv(-d.z/run,d.x/run),rows:ceil(js.hypot(run,d.y)/spacing)};
}
record Guide {spans:List<Span>,stations:f64,}
fn guide(points:List<v.Point>,spacing:f64)->Guide {
    var prev:v.Point=points.at_or(0,v.zero());
    var rows:Buffer<Span>=Buffer.empty();
    var n:f64=1f64;
    for pt in points.drop(1) {
        let s=span(prev,pt,spacing);
        rows=rows.push(s);
        n=n+s.rows;
        prev=pt;
    }
    return Guide{spans:rows.freeze(),stations:n};
}
fn valid(path:Guide)->Bool {return foldl(path.spans,true,fn(s)=>fn(ok)=>ok && s.run>1e-9f64);}
fn turn(a:Span,b:Span)->f64 {
    let cross=a.delta.x*b.delta.z-a.delta.z*b.delta.x;
    let dot=a.delta.x*b.delta.x+a.delta.z*b.delta.z;
    if m.abs(cross)<=1e-9f64*a.run*b.run && dot>0f64 {return 0f64;}
    return js.atan2(cross,dot);
}
record Strip {
    kind:String,lateral:Range,vertical:Range,normal:p.UV,angle:f64,turn:f64,flip:Bool,last:f64,
}
fn cross(s:Span,grid0:Grid)->List<Strip> {
    return grid0.rows.map(fn(b)=>Strip{kind:"cross",lateral:b.lateral,vertical:b.vertical,
        normal:s.normal,angle:0f64,turn:0f64,flip:false,last:0f64});
}
fn circular(grid0:Grid)->List<Strip> {
    let b=grid0.rows.at_or(0,band(0f64,0f64,0f64,0f64));
    let rings=ceil(b.lateral.high/grid0.spacing);
    if rings==0f64 {return [];}
    return [Strip{kind:"ring",lateral:range(0f64,b.lateral.high),vertical:b.vertical,
        normal:p.uv(0f64,0f64),angle:0f64,turn:0f64,flip:false,last:rings}];
}
fn arcs(grid0:Grid,angle:f64,change:f64)->List<Strip> {
    var rows:Buffer<Strip>=Buffer.empty();
    for b in grid0.rows {
        for flip in [true,false] {
            let near=js.max(0f64,if flip {-b.lateral.high} else {b.lateral.low});
            let far=if flip {-b.lateral.low} else {b.lateral.high};
            if far>0f64 {
                let n=js.max(1f64,ceil(m.abs(change)*far/grid0.spacing));
                rows=rows.push(Strip{kind:"arc",lateral:range(near,far),vertical:b.vertical,
                    normal:p.uv(0f64,0f64),angle:angle,turn:change,flip:flip,last:n});
            }
        }
    }
    return rows.freeze();
}
fn join(grid0:Grid,s:Span,change:f64)->List<Strip> {
    if change==0f64 {return [];}
    if grid0.rounded {return circular(grid0);}
    return arcs(grid0,js.atan2(s.delta.x,-s.delta.z),change);
}

// A strip is consumed one column at a time, even for tiny spacing. No
// array of all samples is required before a budget or obstruction stops it.
record Row {normal:p.UV,lateral:Range,last:f64,circle:Bool,}
fn axis(theta:f64)->p.UV {return p.uv(js.cos(theta),js.sin(theta));}
fn line(q:Strip,i:f64,spacing:f64)->Row {
    if q.kind=="cross" {return Row{normal:q.normal,lateral:q.lateral,last:ticks(q.lateral,spacing),circle:false};}
    if q.kind=="ring" {
        let r=q.lateral.high*i/q.last;
        let n=if i==0f64 {1f64} else {ceil(v.tau()*r/spacing)};
        return Row{normal:q.normal,lateral:range(r,r),last:n-1f64,circle:true};
    }
    let angle=q.turn*i/q.last;
    let theta=q.angle+angle+(if q.flip {3.141592653589793f64} else {0f64});
    let ratio=js.cos(q.turn/2f64)/js.max(1e-9f64,js.cos(angle-q.turn/2f64));
    let x=range(q.lateral.low*v.sat(ratio),q.lateral.high);
    return Row{normal:axis(theta),lateral:x,last:ticks(x,spacing),circle:false};
}
record Cursor {strips:List<Strip>,index:u32,current:Strip,row:Row,i:f64,j:f64,done:Bool,}
fn begin(strips:List<Strip>,spacing:f64)->Cursor {
    let fallback=Strip{kind:"cross",lateral:range(0f64,0f64),vertical:range(0f64,0f64),
        normal:p.uv(0f64,0f64),angle:0f64,turn:0f64,flip:false,last:0f64};
    let first=strips.at_or(0,fallback);
    return Cursor{strips:strips,index:0,current:first,row:line(first,0f64,spacing),i:0f64,j:0f64,done:length(strips)==0};
}
fn advance(c:Cursor,spacing:f64)->Cursor {
    if c.j<c.row.last {return Cursor{..c,j:c.j+1f64};}
    if c.i<c.current.last {
        return Cursor{..c,i:c.i+1f64,j:0f64,row:line(c.current,c.i+1f64,spacing)};
    }
    if c.index+1>=length(c.strips) {return Cursor{..c,done:true};}
    let next=c.strips.at_or(c.index+1,c.current);
    return Cursor{..c,index:c.index+1,current:next,row:line(next,0f64,spacing),i:0f64,j:0f64};
}
fn location(c:Cursor,at:v.Point)->p.UV {
    let row=c.row;
    let n=if row.circle {axis(v.tau()*c.j/(row.last+1f64))} else {row.normal};
    let r=value(row.lateral,c.j,row.last);
    return plan.add(plan.vec(at),p.uv(n.x*r,n.y*r));
}
