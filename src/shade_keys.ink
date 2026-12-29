module Studio.ShadeKeys;

import "std:json" as j;
import "portauthor_records.ink" as records;
import "pixel_labels.ink" as labels;
import "pixel_values.ink" as v;

// Object.entries visits array-index keys first, followed by all ordinary
// string keys in insertion order. The largest u32 is an ordinary key.
fn index(key:String)->u32 {
    let size=string_byte_len(key);
    if size==0 || size>10 || (size>1 && labels.byte(key,0)==48) {return 4294967295;}
    var value:f64=0f64;
    var valid:Bool=true;
    for i in 0..10 {
        if i<size {
            let byte=labels.byte(key,i);
            valid=valid && labels.digit(byte);
            value=value*10f64+(f64_from_u32(byte)-48f64);
        }
    }
    return if valid && value<4294967295f64 {v.as_word(value)} else {4294967295};
}
fn ordered(entries:List<j.Member>)->List<j.Member> {
    let order=records.orderedKeys(entries.map(fn(row)=>[index(row.key)]));
    return order.map(fn(i)=>entries.at_or(i,j.Member{key:"",value:j.null()}));
}
