module StudioFoliage;
import "rig.ink" as r;
import "js_math.ink" as m;
import "js_number.ink" as js;
import "noise.ink" as noise;

fn vector(a:List<f64>)->r.Point {return r.point(a.at_or(0,m.nan()),a.at_or(1,m.nan()),a.at_or(2,m.nan()));}
fn xyz(a:r.Point)->List<f64> {return [a.x,a.y,a.z];}
fn norm(a:r.Point)->r.Point {
    let d=m.hypot_all(xyz(a));
    let size=if d==0f64 || is_nan(d) {1f64} else {d};
    return r.point(a.x/size,a.y/size,a.z/size);
}
record Template {width:f64,points:List<List<f64>>,}
pub fn template(k:f64,wide:f64)->Template {
    let curl=0.08f64*(k-1f64);
    return Template{width:wide*(0.85f64+0.15f64*k),points:[[0f64,0f64,0f64],[0f64,curl,0.5f64],[0f64,-0.1f64+curl,1f64]]};
}
record Placement {matrix:List<f64>,kind:f64,}
pub fn placement(direction:List<f64>,up:List<f64>,index:f64,kinds:f64)->Placement {
    let z=norm(vector(direction));
    let x=norm(r.cross(vector(up),z));
    let y=r.cross(z,x);
    return Placement{matrix:[x.x,y.x,z.x,x.y,y.y,z.y,x.z,y.z,z.z],kind:js.remainder(index,kinds)};
}
record Draw {active:Bool,side:f64,scale:f64,cursor:u32,}
fn roll(seed:u32,index:u32)->f64 {return noise.fraction(noise.random_word(seed,index));}
pub fn draw(value:f64,cursor:u32,probability:f64)->Draw {
    let raw=js.uint32(value);
    let seed=if raw==0 {1} else {raw};
    if roll(seed,cursor)>probability {return Draw{active:false,side:0f64,scale:0f64,cursor:cursor+1};}
    let side=if roll(seed,cursor+1)<0.5f64 {-1f64} else {1f64};
    return Draw{active:true,side:side,scale:0.7f64+0.6f64*roll(seed,cursor+2),cursor:cursor+3};
}
record Leaf {middle:List<f64>,end:List<f64>,direction:List<f64>,size:f64,width:f64,born:f64,}
pub fn blade(a:List<f64>,heading:List<f64>,normal:List<f64>,t:f64,size:f64,sample:Draw,index:f64,grow:f64)->Leaf {
    let p=vector(a);
    let n=vector(normal);
    let forward=vector(heading);
    let side=r.scale(r.cross(forward,n),sample.side);
    let k=size*sample.scale*(1f64-0.4f64*t);
    let d=norm(r.add(r.add(side,r.scale(n,0.6f64)),r.scale(forward,0.3f64)));
    let middle=r.add(p,r.scale(r.scale(d,k),0.5f64));
    let tip=r.add(p,r.scale(d,k));
    let end=r.point(tip.x,tip.y-k*0.15f64,tip.z);
    return Leaf{middle:[middle.x,middle.y+0.01f64,middle.z],end:xyz(end),direction:xyz(r.sub(end,p)),size:k,width:k*0.28f64,born:(index+3f64)*grow};
}
