module StudioPortfieldWeather;
import "portfield_generator_math.ink" as base;
import "portfield_sample.ink" as s;
import "geometry_profile.ink" as g;
import "rig.ink" as r;
import "js_number.ink" as n;
import "js_math.ink" as m;
record Rain {width:f64,height:f64,snow:Bool,time:f64,key:u32,speed:f64,wind:f64,size:f64,opacity:f64,}
record Drop {id:u32,point:List<f64>,tail:List<f64>,size:f64,opacity:f64,alpha:u32,rect:List<f64>,}
fn alpha(a:f64)->u32 {return n.uint32(n.round(base.unit(a)*255f64));}
fn drop(c:Rain,id:u32)->Drop {
    let scale=0.53f64+0.94f64*s.random(c.key,id*5);
    let phase=s.random(c.key,id*5+1);
    let speed=0.68f64+0.64f64*s.random(c.key,id*5+2);
    let margin=m.min(c.width,c.size*m.abs(c.wind/c.speed))+c.size;
    let width=c.width+2f64*margin;
    let height=c.height+4f64*c.size;
    let drift=if c.snow {2f64*m.sin(6.283185307179586f64*phase+c.time*speed)} else {0f64};
    let x=base.wrap(s.random(c.key,id*5+3)*width+c.wind*c.time*speed,width)-margin+drift;
    let y=base.wrap(phase*height+c.speed*c.time*speed,height)-2f64*c.size;
    let opacity=c.opacity*(0.3f64+0.7f64*s.random(c.key,id*5+4));
    let run=c.size*scale;
    let tail=if c.snow {[x,y]} else {[x-run*c.wind/c.speed,y-run]};
    return Drop{id:id,point:[x,y],tail:tail,size:run,opacity:opacity,alpha:alpha(opacity),rect:[x-run/2f64,y-run/2f64,run,run]};
}
pub fn rain(c:Rain,count:u32)->List<Drop> {return g.indices(count).map(fn(i)=>drop(c,i));}
record Spray {origin:g.UV,angle:f64,spread:f64,min:f64,max:f64,gravity:f64,tail:f64,radius:f64,}
record Birth {id:f64,birth:f64,age:f64,phase:f64,a:f64,b:f64,c:f64,}
record Spark {id:f64,birth:f64,point:List<f64>,tail:List<f64>,opacity:f64,rect:List<f64>,trail:Bool,core:Bool,alpha:u32,line:u32,}
fn at(c:Spray,x:f64,y:f64,t:f64)->List<f64> {return [c.origin.x+x*t,c.origin.y+y*t+0.5f64*c.gravity*t*t];}
fn spark(c:Spray,b:Birth)->Spark {
    let angle=c.angle+(b.a-0.5f64)*c.spread;
    let force=r.mix(c.min,c.max,b.b);
    let x=m.cos(angle)*force;
    let y=m.sin(angle)*force;
    let point=at(c,x,y,b.age);
    let previous=at(c,x,y,m.max(0f64,b.age-c.tail));
    let weight=1f64-b.phase;
    let radius=c.radius*(0.65f64+0.6f64*b.c)*(0.65f64+0.35f64*weight);
    let rect=[point.at_or(0,0f64)-radius,point.at_or(1,0f64)-radius,2f64*radius,2f64*radius];
    return Spark{id:b.id,birth:b.birth,point:point,tail:previous,opacity:weight,rect:rect,trail:c.tail!=0f64 && b.age>0f64,
        core:b.phase<0.55f64,alpha:alpha(m.pow(weight,0.55f64)),line:alpha(weight*0.75f64)};
}
pub fn sparks(c:Spray,births:List<Birth>)->List<Spark> {return births.map(fn(b)=>spark(c,b));}
