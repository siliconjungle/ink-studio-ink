module StudioAuthorLayout;
import "portauthor_space.ink" as g;
import "js_math.ink" as math;
import "js_number.ink" as number;

pub fn layout(count:List<f64>,spacing:List<f64>,space:String)->Bool {
    var total:f64=1f64;
    var valid:Bool=length(count)==3 && length(spacing)==3 && (space=="local" || space=="world" || space=="plane");
    var i:u32=0;
    for n in count {
        let step=spacing.at_or(i,0f64);
        total=total*n;
        valid=valid && n>=1f64 && n<=512f64 && floor(n)==n && is_finite(step) && (n==1f64 || step!=0f64);
        i=i+1;
    }
    return valid && total<=512f64;
}
pub fn axes(values:List<List<f64>>)->Bool {
    var ok:Bool=length(values)==3;
    var i:u32=0;
    for a in values {
        var j:u32=0;
        for b in values {
            ok=ok && math.abs(g.dot(a,b)-(if i==j {1f64} else {0f64}))<=1e-8f64;
            j=j+1;
        }
        i=i+1;
    }
    return ok && math.abs(g.dot(g.cross(values.at_or(0,[]),values.at_or(1,[])),values.at_or(2,[])))>=1f64-1e-8f64;
}
pub fn cells(nx:u32,ny:u32,nz:u32)->List<List<f64>> {
    var result:Buffer<List<f64>>=Buffer.empty();
    var x:f64=0f64;
    for a in buffer_fill(nx,false).freeze() {
        var y:f64=0f64;
        for b in buffer_fill(ny,false).freeze() {
            var z:f64=0f64;
            for c in buffer_fill(nz,false).freeze() {
                result=result.push([x,y,z]);
                z=z+1f64;
            }
            y=y+1f64;
        }
        x=x+1f64;
    }
    return result.freeze();
}
pub fn position(origin:List<f64>,axes:List<List<f64>>,cell:List<f64>,spacing:List<f64>)->List<f64> {
    var point:List<f64>=origin;
    var i:u32=0;
    for axis in axes {
        point=g.mad(point,axis,cell.at_or(i,0f64)*spacing.at_or(i,0f64));
        i=i+1;
    }
    return point;
}
pub fn outside(cell:List<f64>,count:List<f64>)->Bool {
    var i:u32=0;
    var result:Bool=false;
    for n in cell {
        result=result || n>=count.at_or(i,0f64);
        i=i+1;
    }
    return result;
}
pub fn status(valid:Bool,source:Bool,outside:Bool,present:Bool,mirror:Bool)->String {
    if mirror {return "commit-live-mirror-first";}
    if !valid {return "invalid-instance-id";}
    if source || (outside && present) {return "instance-in-use";}
    if !outside && !present {return "missing";}
    return "";
}
pub fn shift(a:List<f64>,b:List<f64>)->List<f64> {return g.sub(a,b);}
pub fn translated(position:List<f64>,shift:List<f64>,basis:List<f64>,scale:f64)->List<f64> {
    let local=if length(basis)==0 {shift} else {g.scale(g.app(g.tr(basis),shift),1f64/scale)};
    return g.add(position,local);
}
pub fn stamp(count:f64,stepped:Bool,x:f64,y:f64,space:String,angle:f64,offset:f64,
    snap:Bool,rounded:Bool,rounding:String)->Bool {
    return count>=1f64 && count<=512f64 && floor(count)==count &&
        (count==1f64 || (stepped && (x!=0f64 || y!=0f64))) &&
        (space=="plane" || space=="world") && is_finite(angle) && is_finite(offset) &&
        (!rounded || (snap && (rounding=="nearest" || rounding=="floor" || rounding=="ceiling")));
}
pub fn basis(axes:List<f64>,plane:Bool,angle:f64)->List<f64> {
    let base=if plane {g.tr(axes)} else {g.id()};
    return g.mul(base,g.rot([0f64,0f64,1f64],number.remainder(angle,360f64)*3.141592653589793f64/180f64));
}
pub fn magnitude(origin:List<f64>,point:List<f64>)->f64 {
    var value:f64=0f64;
    for x in origin {value=math.max(value,math.abs(x));}
    for x in point {value=math.max(value,math.abs(x));}
    return value;
}
pub fn address(first:List<f64>,spacing:List<f64>,index:f64)->List<f64> {
    return [first.at_or(0,0f64)+index*spacing.at_or(0,0f64),first.at_or(1,0f64)+index*spacing.at_or(1,0f64)];
}
pub fn stage(origin:List<f64>,axis:List<f64>,offset:f64)->List<f64> {return g.mad(origin,axis,offset);}
pub fn anchored(stage:List<f64>,basis:List<f64>,local:List<f64>)->List<f64> {
    return g.sub(stage,g.app(basis,local));
}
