module StudioMusicClock;
import "portmusic_raised.ink" as raised;

pub fn position(plain:Bool,beat:Bool,bar:Bool,phrase:Bool)->Bool {return plain && (beat || bar || phrase);}
pub fn meter(index:f64,beats:f64,bars:f64,swung:f64)->raised.Shape_meter_0 {
    return raised.meter(index,beats,bars,swung);
}
pub fn correction(approx:f64,numeric:f64,span:f64)->raised.Shape_correction_0 {
    return raised.correction(approx,numeric,span);
}
record Address {base:f64,width:f64,lastBar:f64,}
pub fn address(beats:f64,bars:f64,bar:f64,phrase:f64,hasBar:Bool,hasPhrase:Bool)->Address {
    let size=beats*bars;
    let width=if hasBar {beats} else {if hasPhrase {size} else {0f64}};
    return Address{base:phrase*size+bar*beats,width:width,lastBar:if hasPhrase {bars-1f64} else {1e9f64}};
}
record Search {lo:u32,hi:u32,mid:u32,}
fn bounds(lo:u32,hi:u32)->Search {return Search{lo:lo,hi:hi,mid:wrapping_shr(lo+hi,1)};}
pub fn start(size:u32)->Search {return bounds(1,size);}
pub fn advance(s:Search,reached:Bool)->Search {
    return if reached {bounds(s.mid+1,s.hi)} else {bounds(s.lo,s.mid)};
}
pub fn delta(beat:f64,prior:f64)->f64 {return beat-prior;}
// Index the exact-rational operands; no conversion of the timecode to f64.
// Both directions use the same two pieces, with the axes interchanged.
record Swing {origin:u32,offset:u32,scale:u32,}
pub fn piece(second:Bool,inverse:Bool)->Swing {
    if !second {return Swing{origin:0,offset:0,scale:0};}
    return if inverse {Swing{origin:2,offset:1,scale:1}} else {Swing{origin:1,offset:2,scale:1}};
}
pub fn edited(beat:f64,pitch:f64,delay:f64,offset:f64)->Bool {
    return beat>=0f64 && beat<=65536f64 && pitch>=0f64 && pitch<=127f64 && floor(pitch)==pitch &&
        delay>=-0.25f64 && delay<=0.25f64 && offset>=0f64 && offset<=5f64;
}

pub fn valid_ratio(n:f64,d:f64)->Bool {
    return n>=-9007199254740991f64 && n<=9007199254740991f64 && floor(n)==n &&
        d>=1f64 && d<=9007199254740991f64 && floor(d)==d;
}
