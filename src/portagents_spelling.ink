// Generated from pui9-input-phonemes by scripts/raising/portagents.mjs
module StudioSpelling;
fn digraphs12(key:String)->String {
    if key=="oa" {return "oʊ";}
    if key=="ow" {return "aʊ";}
    if key=="oy" {return "ɔɪ";}
    if key=="oi" {return "ɔɪ";}
    if key=="ou" {return "aʊ";}
    if key=="er" {return "ɚ";}
    return "";
}
fn digraphs6(key:String)->String {
    if key=="ng" {return "ŋ";}
    if key=="qu" {return "kw";}
    if key=="ee" {return "i";}
    if key=="oo" {return "u";}
    if key=="ai" {return "eɪ";}
    if key=="ay" {return "eɪ";}
    return digraphs12(key);
}
pub fn digraphs(key:String)->String {
    if key=="tch" {return "t͡ʃ";}
    if key=="dge" {return "d͡ʒ";}
    if key=="sh" {return "ʃ";}
    if key=="ch" {return "t͡ʃ";}
    if key=="ph" {return "f";}
    if key=="th" {return "θ";}
    return digraphs6(key);
}
fn letters6(key:String)->String {
    if key=="g" {return "ɡ";}
    if key=="j" {return "d͡ʒ";}
    if key=="q" {return "k";}
    if key=="r" {return "ɹ";}
    if key=="x" {return "ks";}
    if key=="y" {return "j";}
    return key;
}
pub fn letters(key:String)->String {
    if key=="a" {return "æ";}
    if key=="e" {return "ɛ";}
    if key=="i" {return "ɪ";}
    if key=="o" {return "ɑ";}
    if key=="u" {return "ʌ";}
    if key=="c" {return "k";}
    return letters6(key);
}
