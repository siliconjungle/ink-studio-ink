module Studio.ShadeBookTests;

import "std:json" as j;
import "../src/shade_book.ink" as books;
import "../src/shade_paint.ink" as p;
import "../src/portauthor_document.ink" as doc;
import "shade_fixture.ink" as f;

fn shelf(value:Result<books.Book,String>)->books.Book {
    return value.fold(fn(b)=>b,fn(e)=>books.Book{names:[],solved:[]});
}
fn test_named_recipes_resolve_dependencies_and_snapshot_solved_pigments()->Bool {
    let inputs=f.json("{\"blue\":{\"preset\":\"blue\"},\"yellow\":{\"preset\":\"yellow\"},\"leaf\":{\"mix\":[{\"paint\":\"blue\",\"weight\":2},{\"paint\":\"yellow\",\"weight\":3}]},\"pale\":{\"mix\":[{\"paint\":\"leaf\",\"weight\":1},{\"paint\":{\"preset\":\"white\"},\"weight\":1}]}}");
    let book=shelf(books.book(inputs));
    let leaf=f.paint(books.get(book,"leaf"));
    let pale=f.paint(books.get(book,"pale"));
    let snapshot=books.snapshot(book);
    let copy=shelf(books.book(snapshot));
    let together=f.paint(books.mix(book,[j.text("blue"),j.text("yellow")]));
    return books.get(book,"missing").fold(fn(v)=>false,fn(e)=>true) &&
        book.names==["blue","yellow","leaf","pale"] && leaf.hex==4356951 && pale.hex==8500097 &&
        leaf.name=="leaf" && pale.name=="pale" && together.hex==3699802 &&
        f.near(leaf.rgb,[0.26068912908323527f64,0.48169971980097964f64,0.34054461157759053f64]) &&
        f.near(f.paint(books.get(copy,"pale")).rgb,pale.rgb) && !doc.has(doc.get(snapshot,"leaf"),"mix") &&
        doc.has(doc.get(snapshot,"leaf"),"absorption");
}
fn test_forward_aliases_numeric_keys_and_inline_weights()->Bool {
    let book=shelf(books.book(f.json("{\"top\":\"leaf\",\"10\":{\"preset\":\"white\"},\"leaf\":{\"mix\":[{\"paint\":\"10\"},{\"paint\":\"2\"}]},\"2\":{\"preset\":\"black\"}}")));
    let top=f.paint(books.get(book,"top"));
    let black=f.paint(books.get(book,"2"));
    let inline=f.paint(books.mix(book,[f.json("{\"paint\":\"top\",\"weight\":2}"),f.json("{\"preset\":\"black\"}")]));
    let expected=f.paint(p.mix([p.component(top,2f64),p.component(black,1f64)],None));
    let direct=f.paint(books.mixDocument(f.json("[{\"paint\":{\"preset\":\"white\"},\"weight\":null},{\"preset\":\"black\"}]"),f.json("{\"name\":\"Ink\"}")));
    return book.names==["2","10","top","leaf"] && top.name=="leaf" && top==f.paint(books.get(book,"leaf")) &&
        f.near(expected.rgb,inline.rgb) && direct.name=="Ink" && f.near(direct.rgb,top.rgb) &&
        books.get(book,"missing")==Err("Paint: unknown book swatch: missing");
}
fn test_cycles_unknown_names_and_invalid_recipes()->Bool {
    return books.book(f.json("{\"a\":\"b\",\"b\":\"a\"}")).fold(fn(v)=>false,fn(e)=>true) &&
        books.book(f.json("{\"a\":\"b\",\"b\":\"c\",\"c\":\"b\"}"))==Err("Paint: cyclic swatch recipe: b") &&
        books.book(f.json("{\"a\":{\"mix\":[{\"paint\":\"a\"}]}}"))==Err("Paint: cyclic swatch recipe: a") &&
        books.book(j.object([]))==Err("Paint: book needs 1–256 named swatches") &&
        books.book(f.json("{\"constructor\":{\"preset\":\"white\"}}"))==Err("Paint: book needs 1–256 named swatches") &&
        books.book(f.json("{\"a\":{\"mix\":[]}}"))==Err("Paint: invalid named mixture") &&
        books.book(f.json("{\"a\":{\"mix\":[\"b\"]}}"))==Err("Paint: invalid recipe component") &&
        books.book(f.json("{\"a\":\"missing\"}")).fold(fn(v)=>false,fn(e)=>true) &&
        books.mixDocument(f.json("[{\"preset\":\"white\"}]"),f.json("{\"id\":\"x\"}"))==Err("Paint: mix needs 1–64 paints");
}
fn reference(i:u32)->String {return string_concat("alias",doc.token(f64_from_u32(i)));}
fn test_full_depth_book_needs_no_call_stack_recursion()->Bool {
    let rows=buffer_fill(256,j.null()).freeze().map_indexed(fn(i)=>fn(item)=>doc.member(reference(i),
        if i==255 {f.json("{\"reflectance\":0.5}")} else {j.text(reference(i+1))}));
    let book=shelf(books.book(j.object(rows)));
    let tooMany=rows.concat([doc.member("oneMore",j.text("alias0"))]);
    return length(book.names)==256 && length(book.solved)==256 &&
        f.paint(books.get(book,"alias0")).hex==12369084 && books.get(book,"alias0")==books.get(book,"alias255") &&
        books.book(j.object(tooMany))==Err("Paint: book needs 1–256 named swatches");
}
