module Studio.RenderSplatOrder;

// The camera faces away from its positive depth axis. More negative
// samples must reach the target first. Quantize before sorting so two
// paintings in the same depth interval retain their submission order.
pub fn depthBin(depth:f64)->u32 {
    let x=floor(depth*768f64)+65536f64;
    if x<=0f64 {return 0;}
    if x>=131071f64 {return 131071;}
    return u32_from_f64(x).fold(fn(i)=>i,fn(unit)=>0);
}

// Three stable 6-bit passes keep scratch storage proportional to the
// visible set instead of clearing 131072 counters for each viewport.
fn scatter(keys:List<u32>,indices:List<u32>,shift:u32)->List<u32> {
    var offsets:Buffer<u32>=buffer_fill(64,0);
    for i in indices {
        let bucket=wrapping_shr(keys.at_or(i,0),shift)&63;
        let n=offsets.at_or(bucket,0);
        offsets=offsets.set(bucket,n+1);
    }
    var total:u32=0;
    for b in 0..64 {
        let n=offsets.at_or(b,0);
        offsets=offsets.set(b,total);
        total=total+n;
    }
    var out:Buffer<u32>=buffer_fill(total,0);
    for i in indices {
        let bucket=wrapping_shr(keys.at_or(i,0),shift)&63;
        let at=offsets.at_or(bucket,0);
        out=out.set(at,i);
        offsets=offsets.set(bucket,at+1);
    }
    return out.freeze();
}

// Return a permutation, keeping the caller's packed IDs and attributes
// intact. The public key range is 0..131071 inclusive.
pub fn stableOrder(keys:List<u32>)->List<u32> {
    var ids:Buffer<u32>=Buffer.empty();
    var index:u32=0;
    var sorted:Bool=true;
    var valid:Bool=true;
    var last:u32=0;
    for key in keys {
        if key>131071 {valid=false;}
        if key<last {sorted=false;}
        ids=ids.push(index);
        last=key;
        index=index+1;
    }
    if !valid {return [];}
    let rows=ids.freeze();
    if sorted {return rows;}
    let low=scatter(keys,rows,0);
    let middle=scatter(keys,low,6);
    return scatter(keys,middle,12);
}
