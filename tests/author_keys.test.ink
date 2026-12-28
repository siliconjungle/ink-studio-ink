module Studio.AuthorKeys;
import "../src/portauthor_records.ink" as r;

// Node, from studio. Load just the two original source files in one realm.
// const read=n=>require('child_process').execFileSync('git',['-C','../../ink-studio','show',
//   'ee23e527e767bd90a47edc8a817c6774dbfd7a83:src/kit/'+n+'.js'],{encoding:'utf8'});
// const A=Function('const KIT={};\n'+read('p00-procedural')+'\n'+read('p23-authoring-document')+'\nreturn KIT.authoring')();
// const id=A.data.derivedId("west/hall","🌲 wall","x%#!'()*-_.~");
// console.log(id,A.data.hash(id,1),A.data.hash("🌲 wall"),A.data.hash("🌲 wall",-3),A.data.hash("abc",0));
fn test_slot_components()->Bool {
    return r.derived("west/hall","🌲 wall","x%#!'()*-_.~")=="@/west%2Fhall/%F0%9F%8C%B2%20wall/x%25%23!'()*-_.~" &&
        r.derived("a/b","c","d")!=r.derived("a","b/c","d");
}
fn test_utf16_seeds()->Bool {
    let id=r.derived("west/hall","🌲 wall","x%#!'()*-_.~");
    return r.hashText(id,Some(1f64))==2985522395f64 && r.hashText("🌲 wall",None)==4265090793f64 &&
        r.hashText("🌲 wall",Some(-3f64))==389272289f64 && r.hashText("abc",Some(0f64))==2796870176f64;
}
