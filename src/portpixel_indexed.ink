module StudioPortPixelIndexed;
import "js_number.ink" as n;

pub fn byte(v:f64)->f64 { return n.round(v*255f64); }
pub fn edit(index:f64,opacity:f64,mask:f64,threshold:f64,candidate:f64,count:f64)->f64 {
    if opacity>0f64 && mask>=threshold && candidate<count { return candidate; }
    return index;
}
pub fn bitplane(index:f64,bit:f64,mode:String,donor:f64,bank_bit:f64)->f64 {
    let flag=n.left(1f64,bit);
    if mode=="flip" { return n.bit_xor(index,flag); }
    let cleared=n.bit_and(index,n.complement(flag));
    if mode=="clear" { return cleared; }
    if donor<0f64 { return index; }
    let value=n.bit_and(n.unsigned_right(donor,bank_bit),1f64);
    return n.bit_or(cleared,n.left(value,bit));
}
fn fract(v:f64)->f64 { return v-floor(v); }
pub fn offset(time:f64,period:f64,phase:f64,count:f64,forward:Bool)->f64 {
    let position=fract(n.remainder(time,period)/period+fract(phase))*count;
    let step=floor(position+8.881784197001252e-16f64*count);
    return if forward { count+step } else { count-step };
}
pub fn donor(i:f64,shift:f64,count:f64)->f64 { return n.remainder(i+shift,count); }
