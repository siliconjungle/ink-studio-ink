module Studio.SurfacePalette;
import "pixel_labels.ink" as labels;

fn digit(b:u32)->u32 {
    if b<=57 {return b-48;}
    return if b<=70 {b-55} else {b-87};
}
// A material swatch is RGB24 in display order. Invalid literals are never
// mistaken for black, which is also a valid palette entry.
fn literal(text:String)->Option<u32> {
    if !labels.rgb(text) {return None;}
    var word:u32=0;
    for i in 1..7 {word=word*16+digit(labels.byte(text,i));}
    return Some(word);
}
fn pigment(palette:List<u32>,slot:u32,text:String)->Option<u32> {
    if text!="" {return literal(text);}
    let value=palette.at_or(slot,16777216);
    return if value>16777215 {None} else {Some(value)};
}
