module StudioFactIdentity;
import "js_math.ink" as math;

fn byte(s:String,i:u32)->u32 {return string_byte_at(s,i).fold(fn(n)=>n,fn(unit)=>0);}
fn digit(c:u32)->Bool {return c>=48&&c<=57;}
fn validChar(c:u32,i:u32)->Bool {
    return digit(c)||(c>=65&&c<=90)||(c>=97&&c<=122)||c==95||(i>0&&(c==46||c==45));
}
pub fn identifier(s:String)->Bool {
    let n=string_byte_len(s);
    if n==0||n>96||s=="__proto__"||s=="constructor"||s=="prototype" {return false;}
    return repeat_until(n,true,fn(ok)=>!ok,fn(i)=>fn(ok)=>validChar(byte(s,i),i));
}
pub fn qualified(parts:List<String>,limit:u32)->Bool {
    var size:u32=0;
    var ok:Bool=true;
    for part in parts {
        size=size+string_byte_len(part)+1;
        ok=ok&&identifier(part)&&size<=limit+1;
    }
    return ok&&size>0;
}
fn decimal(s:String,limit:u32,allowZero:Bool)->Bool {
    let size=string_byte_len(s);
    if size==0||size>limit {return false;}
    if byte(s,0)==48 {return allowZero&&size==1;}
    return repeat_until(size,true,fn(ok)=>!ok,fn(i)=>fn(ok)=>digit(byte(s,i)));
}
pub fn eventId(tick:String,index:String)->Bool {return decimal(tick,8,false)&&decimal(index,4,true);}
pub fn compare(a:f64,i:f64,b:f64,j:f64)->f64 {
    let delta=a-b;
    if delta==0f64||is_nan(delta) {return i-j;}
    return delta;
}
pub fn finite(n:f64)->Bool {return is_finite(n);}
pub fn integer(n:f64)->Bool {return finite(n)&&trunc(n)==n&&n>= -9007199254740991f64&&n<=9007199254740991f64;}
pub fn tick(n:f64,limit:f64)->Bool {return integer(n)&&n>=1f64&&n<=limit;}
pub fn point(x:f64,y:f64,z:f64)->Bool {return finite(x)&&finite(y)&&finite(z);}
pub fn holder(kind:String)->Bool {return kind=="actor"||kind=="faction";}
pub fn keyFor(kind:String,id:String,fact:String)->String {
    return string_concat(string_concat(kind,"/"),string_concat(id,string_concat("#",fact)));
}
pub fn subject(group:String)->Bool {return group=="subject";}
pub fn same(a:String,b:String,c:String,d:String)->Bool {return a==c&&b==d;}
pub fn capacity(busy:Bool,n:f64,limit:f64,active:f64,maxActive:f64)->String {
    if busy {return "actor-busy";}
    if n>=limit {return "target-busy";}
    if active>=maxActive {return "capacity";}
    return "";
}

pub fn attribute(initial:f64,hasMin:Bool,lo:f64,hasMax:Bool,hi:f64)->Bool {
    return finite(initial)&&(!hasMin||(finite(lo)&&lo<=initial))&&(!hasMax||(finite(hi)&&hi>=initial));
}
pub fn change(value:f64,both:Bool,mode:String)->Bool {
    return finite(value)&&!both&&(mode=="clamp"||mode=="exact");
}
pub fn add(before:f64,delta:f64)->f64 {return before+delta;}
pub fn adjust(desired:f64,lo:f64,hi:f64)->f64 {return math.min(hi,math.max(lo,desired));}
