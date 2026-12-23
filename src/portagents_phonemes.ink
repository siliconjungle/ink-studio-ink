module StudioInputPhonemes;
import "portagents_spelling.ink" as spelling;

fn indices(n:u32)->List<u32> {return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(unused)=>i);}
pub fn guess(word:List<String>)->String {
    var skip:u32=0;
    var output:String="";
    for i in indices(length(word)) {
        if i>=skip {
            let a=word.at_or(i,"");
            let pair=string_concat(a,word.at_or(i+1,""));
            let triple=string_concat(pair,word.at_or(i+2,""));
            let three=if i+2<length(word) {spelling.digraphs(triple)} else {""};
            let two=spelling.digraphs(pair);
            if three!="" {output=string_concat(output,three);skip=i+3;}
            else {
                if two!="" {output=string_concat(output,two);skip=i+2;}
                else {output=string_concat(output,spelling.letters(a));}
            }
        }
    }
    return output;
}
record Char {code:u32,width:u32,letter:Bool,mark:Bool,space:Bool,punctuation:Bool,}
record Token {kind:String,start:u32,body:u32,end:u32,stress:String,}
fn charAt(chars:List<Char>,i:u32)->Char {
    return chars.at_or(i,Char{code:0,width:0,letter:false,mark:false,space:false,punctuation:false});
}
fn matches(chars:List<Char>,start:u32,units:List<u32>)->Bool {
    if start+length(units)>length(chars) {return false;}
    return repeat_until(length(units),true,fn(ok)=>!ok,fn(j)=>fn(ok)=>charAt(chars,start+j).code==units.at_or(j,0));
}
fn groupSize(chars:List<Char>,start:u32,inventory:List<List<u32>>)->u32 {
    var size:u32=charAt(chars,start).width;
    for units in inventory {
        if length(units)>size&&matches(chars,start,units) {size=length(units);}
    }
    return size;
}
fn stress(code:u32)->String {
    if code==712 {return "primary";}
    if code==716 {return "secondary";}
    return "";
}
fn separator(c:Char)->Bool {
    let x=c.code;
    return c.space||c.punctuation||x==47||x==91||x==93||x==40||x==41||x==46;
}
fn token(kind:String,start:u32,body:u32,end:u32,accent:String)->Token {
    return Token{kind:kind,start:start,body:body,end:end,stress:accent};
}
fn symbol(chars:List<Char>,i:u32,size:u32,start:u32,accent:String)->Token {
    let end=repeat_until(length(chars)-i,i+size,fn(j)=>j>=length(chars)||!charAt(chars,j).mark||stress(charAt(chars,j).code)!="",
        fn(k)=>fn(j)=>consume(chars,j));
    if end>length(chars) {return token("tie",end-length(chars)-1,0,end,"");}
    return token("phoneme",start,i,end,accent);
}
fn consume(chars:List<Char>,j:u32)->u32 {
    let c=charAt(chars,j);
    let next=j+c.width;
    if c.code!=865&&c.code!=860 {return next;}
    let joined=charAt(chars,next);
    if !joined.letter||joined.mark {return length(chars)+j+1;}
    return next+joined.width;
}
fn read(chars:List<Char>,inventory:List<List<u32>>,i:u32,start:u32,accent:String,prior:String)->Token {
    let c=charAt(chars,i);
    let end=i+c.width;
    let mark=stress(c.code);
    if mark!="" {return token(if accent=="" {"stress"} else {"repeated"},i,i,end,mark);}
    if separator(c) {
        if accent!="" {return token("missing",start,i,end,"");}
        if c.punctuation&&c.code!=46 {return token("pause",i,i,end,"");}
        if c.space&&prior=="phoneme" {return token("gap",i,i,end,"");}
        return token("skip",i,i,end,"");
    }
    if !c.letter||c.mark {return token("invalid",i,i,end,"");}
    return symbol(chars,i,groupSize(chars,i,inventory),start,accent);
}

record Cursor {at:u32,prior:String,start:u32,accent:String,}
fn after(row:Token,prior:String)->Cursor {
    if row.kind=="stress" {return Cursor{at:row.end,prior:prior,start:row.start,accent:row.stress};}
    return Cursor{at:row.end,prior:if row.kind=="skip" {prior} else {row.kind},start:row.end,accent:""};
}
pub fn tokenize(chars:List<Char>,inventory:List<List<u32>>)->List<Token> {
    var result:Buffer<Token>=Buffer.empty();
    var cursor:Cursor=Cursor{at:0,prior:"",start:0,accent:""};
    for i in indices(length(chars)) {
        if i==cursor.at {
            let row=read(chars,inventory,i,cursor.start,cursor.accent,cursor.prior);
            if row.kind!="skip"&&row.kind!="stress" {result=result.push(row);}
            cursor=after(row,cursor.prior);
        }
    }
    if cursor.accent!="" {result=result.push(token("ended",0,0,0,""));}
    let rows=result.freeze();
    if cursor.prior=="gap" {return rows.take(length(rows)-1);}
    return rows;
}
record Word {pause:Bool,word:Bool,}
record Action {index:u32,gap:Bool,pause:Bool,}
pub fn actions(tokens:List<Word>)->List<Action> {
    var prior:String="";
    var result:Buffer<Action>=Buffer.empty();
    var i:u32=0;
    for row in tokens {
        if row.pause {
            if prior!="pause" {result=result.push(Action{index:i,gap:false,pause:true});}
            prior="pause";
        } else {
            if row.word {
                result=result.push(Action{index:i,gap:prior=="word",pause:false});
                prior="word";
            }
        }
        i=i+1;
    }
    return result.freeze();
}
record Timing {size:f64,stress:f64,}
pub fn timing(long:Bool,half:Bool,accent:String)->Timing {
    let size=if long {1.7f64} else {if half {1.25f64} else {1f64}};
    let factor=if accent=="primary" {1.12f64} else {if accent=="secondary" {1.06f64} else {1f64}};
    return Timing{size:size,stress:factor};
}
