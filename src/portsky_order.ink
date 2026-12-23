module StudioStableOrder;

// Sort handles only, retaining callback order for equal times or depths.
fn mergeTimes(order:List<u32>,times:List<f64>,width:u32)->List<u32> {
    var result:Buffer<u32>=Buffer.empty();
    var start:u32=0;
    var left:u32=0;
    var right:u32=width;
    var count:u32=0;
    for unused in order {
        let a=order.at_or(left,0);
        let b=order.at_or(right,0);
        if left<start+width&&(right>=length(order)||right>=start+2*width||times.at_or(a,0f64)<=times.at_or(b,0f64)) {
            result=result.push(a);
            left=left+1;
        } else {
            result=result.push(b);
            right=right+1;
        }
        count=count+1;
        if count==start+2*width {
            start=count;
            left=start;
            right=start+width;
        }
    }
    return result.freeze();
}
pub fn sortedIndices(times:List<f64>,input:List<u32>)->List<u32> {
    var order:List<u32>=input;
    var width:u32=1;
    for pass in 0..31 {
        if width<length(order) {
            order=mergeTimes(order,times,width);
            width=width*2;
        }
    }
    return order;
}
