module StudioWorldContract;

// All portable IDs are ASCII. Channel names additionally permit colons,
// but must begin with a letter.
fn letter(c:u32)->Bool {return (c>=65&&c<=90)||(c>=97&&c<=122);}
fn valid(c:u32,index:u32,channel:Bool)->Bool {
    if letter(c) {return true;}
    if index==0&&channel {return false;}
    if c==95||(c>=48&&c<=57) {return true;}
    return index!=0&&(c==46||c==45||(channel&&c==58));
}
pub fn identifier(name:String,channel:Bool)->Bool {
    let size=string_byte_len(name);
    if size==0||size>96||name=="constructor"||name=="prototype"||name=="__proto__" {return false;}
    return repeat_until(size,true,fn(ok)=>!ok,fn(i)=>fn(ok)=>
        string_byte_at(name,i).fold(fn(c)=>valid(c,i,channel),fn(unit)=>false));
}
pub fn integer(value:f64,lo:f64,hi:f64)->Bool {
    return value>=lo&&value<=hi&&floor(value)==value&&value<=9007199254740991f64&&value>=-9007199254740991f64;
}
