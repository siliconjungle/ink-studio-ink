module StudioPortPixelSwatch;
record Color { id:String,rgb:String, }
record Choice { slot:u32,id:String, }
record Decimal { text:String,value:u32, }
fn digit(i:u32)->String {
    return string_slice("0123456789",i,i+1).fold(fn(s)=>s,fn(unit)=>"");
}
fn number(i:u32)->String {
    return repeat_until(10,Decimal{text:"",value:i},fn(d)=>d.value==0,fn(k)=>fn(d)=>
        Decimal{text:string_concat(digit(rem_or(d.value,10,0)),d.text),value:quot_or(d.value,10,0)}).text;
}
fn match_color(palette:List<Color>,id:String,rgb:String)->u32 {
    var result:u32=length(palette);
    var i:u32=0;
    for color in palette {
        if result==length(palette) && (id=="" || id==color.id) && (rgb=="" || rgb==color.rgb) { result=i; }
        i=i+1;
    }
    return result;
}
fn stem(id:String,rgb:String)->String {
    let body=string_slice(rgb,1,string_byte_len(rgb)).fold(fn(s)=>s,fn(unit)=>"");
    let head=if id=="" { "brush" } else { string_slice(id,0,51).fold(fn(s)=>s,fn(unit)=>id) };
    return string_concat(head,string_concat("-",body));
}
fn variant(palette:List<Color>,base:String,rgb:String,distinct:Bool)->Choice {
    let size=length(palette);
    var index:u32=0;
    var slot:u32=size;
    var name:String="";
    let ticks:Buffer<u32>=buffer_fill(size+1,0);
    for v in ticks.freeze() {
        if name=="" {
            let key=if index==0 { base } else { string_concat(base,string_concat("-",number(index+1))) };
            let existing=if distinct { match_color(palette,key,rgb) } else { size };
            if existing<size || match_color(palette,key,"")==size { name=key; slot=existing; }
        }
        index=index+1;
    }
    return Choice{slot:slot,id:name};
}
pub fn resolve(palette:List<Color>,id:String,rgb:String,preserve:Bool)->Choice {
    let size=length(palette);
    let preferred=if id!="" { match_color(palette,id,rgb) } else { size };
    if preferred<size { return Choice{slot:preferred,id:id}; }
    let distinct=preserve && id!="";
    let free=id!="" && match_color(palette,id,"")==size;
    if !distinct {
        let same=match_color(palette,"",rgb);
        if same<size { return Choice{slot:same,id:""}; }
    }
    if free { return Choice{slot:size,id:id}; }
    return variant(palette,stem(if distinct { id } else { "" },rgb),rgb,distinct);
}
