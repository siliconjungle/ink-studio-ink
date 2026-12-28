module Studio.RenderSceneFixture;

import "std:json" as json;
import "render_look_fixture.ink" as f;

// slate-crossing/src/scene.js colorLooks at e1d8ce650ac93bf3b952ac1a9534eec9da2aa4fc.
// Keep the JSON numbers and exact authoring shapes. No compiled steps.
fn point(x:String,y:String)->json.Json {return json.array([json.number(x),json.number(y)]);}
fn color(x:String,y:String)->json.Json {return json.array([json.number(x),json.text(y)]);}
fn stops(pairs:List<json.Json>)->json.Json {return f.obj("stops",json.array(pairs));}
fn op(name:String,factor:String)->json.Json {
    return json.object([f.pair("type",json.text(name)),f.pair("factor",json.number(factor))]);
}
fn stack(name:String,steps:List<json.Json>)->json.Json {
    let settings=json.object([f.pair("name",json.text(name)),f.pair("steps",json.array(steps))]);
    return json.object([f.pair("stage",json.text("frame")),f.pair("stack",settings)]);
}
fn channels(r:json.Json,g:json.Json,b:json.Json)->json.Json {
    let rgb=json.object([f.pair("red",r),f.pair("green",g),f.pair("blue",b)]);
    return json.object([f.pair("type",json.text("curves")),f.pair("curves",f.obj("channels",rgb))]);
}
fn overcast()->json.Json {
    let red=stops([point("0","0"),point("0.12","0.118"),point("0.28","0.264"),
        point("0.54","0.521"),point("0.78","0.777"),point("1","1")]);
    let green=stops([point("0","0"),point("0.12","0.134"),point("0.28","0.302"),
        point("0.54","0.557"),point("0.78","0.79"),point("1","1")]);
    let blue=stops([point("0","0"),point("0.12","0.157"),point("0.28","0.331"),
        point("0.54","0.57"),point("0.78","0.795"),point("1","1")]);
    return json.array([stack("Overcast",[op("saturation","0.84"),channels(red,green,blue)])]);
}
fn amber()->json.Json {
    let red=stops([point("0","0"),point("0.13","0.139"),point("0.35","0.41"),
        point("0.6","0.662"),point("0.83","0.871"),point("1","1")]);
    let green=stops([point("0","0"),point("0.13","0.137"),point("0.35","0.365"),
        point("0.6","0.625"),point("0.83","0.846"),point("1","1")]);
    let blue=stops([point("0","0"),point("0.13","0.151"),point("0.35","0.316"),
        point("0.6","0.553"),point("0.83","0.786"),point("1","0.973")]);
    return json.array([stack("Amber Light",[op("saturation","0.88"),channels(red,green,blue)])]);
}
fn wash()->json.Json {
    let ramp=stops([color("0","#050810"),color("0.075","#151d2c"),color("0.2","#303d50"),
        color("0.36","#586765"),color("0.54","#8c8876"),color("0.75","#c7b393"),color("1","#fff1d1")]);
    let step=json.object([f.pair("type",json.text("curves")),f.pair("amount",json.number("0.57")),
        f.pair("curves",f.obj("ramp",ramp))]);
    return json.array([stack("Ink Wash Ramp",[step])]);
}
fn swatches()->json.Json {
    return json.array([
        json.text("#060911"),json.text("#111722"),json.text("#1b232e"),json.text("#253443"),
        json.text("#304255"),json.text("#40546a"),json.text("#52677d"),json.text("#66798d"),
        json.text("#80919e"),json.text("#a2aeb3"),json.text("#202820"),json.text("#2b3325"),
        json.text("#363e2e"),json.text("#414a34"),json.text("#4d5739"),json.text("#5c653e"),
        json.text("#697144"),json.text("#797e50"),json.text("#8d8e59"),json.text("#a1a16a"),
        json.text("#282324"),json.text("#373030"),json.text("#484038"),json.text("#5a5042"),
        json.text("#6b5d4b"),json.text("#7a6a56"),json.text("#8b7860"),json.text("#9f8870"),
        json.text("#b6a38a"),json.text("#3d4344"),json.text("#535d61"),json.text("#687171"),
        json.text("#7d8480"),json.text("#96988f"),json.text("#b5b3a5"),json.text("#c8c0ab"),
        json.text("#dbd0b5"),json.text("#eadebf"),json.text("#f4e9ce"),json.text("#3b2430"),
        json.text("#533443"),json.text("#714450"),json.text("#895560"),json.text("#a37269"),
        json.text("#90653b"),json.text("#b38448"),json.text("#d0a65d"),json.text("#f6dc91")]);
}
fn palette()->json.Json {
    let contrast=json.object([f.pair("type",json.text("contrast")),f.pair("factor",json.number("1.06")),
        f.pair("pivot",json.number("0.35"))]);
    let frame=stack("Painted Palette",[op("saturation","0.87"),contrast]);
    let dither=json.object([f.pair("pattern",json.text("blue-noise")),f.pair("strength",json.number("0.36")),
        f.pair("seed",json.number("5412"))]);
    let policy=json.object([f.pair("palette",swatches()),f.pair("dither",dither)]);
    return json.array([frame,json.object([f.pair("stage",json.text("palette")),f.pair("palette",policy)])]);
}

// To regenerate the rank rows in JS Studio ee23e527e767bd90a47edc8a817c6774dbfd7a83
// load src/kit/{ko-grow,p00-procedural}, initialize KIT.procedural.materials
// and load kit/p73-blue-noise.js. Split the following list every 32 entries.
// Array.from(KIT.procedural.materials.blueNoise({seed:5412}).ranks)
// render_ranks.test.ink checks the native generator independently. This
// complete retained tile keeps the end-to-end display test in budget.
fn strip0()->List<u32> {
    let a:List<u32>=[493,593,697,79,560,166,967,0,829,89,640,971,795,669,232,49,909,511,215,943,733,434,229,765,949,286,65,1023,250,835,968,118];
    let b:List<u32>=[220,1011,429,278,910,649,260,532,423,731,284,562,4,481,768,602,298,114,630,291,822,88,682,516,121,857,601,374,155,614,419,720];
    let c:List<u32>=[346,153,837,738,105,457,766,885,200,1020,145,371,878,187,1003,396,848,716,987,386,168,595,1007,303,412,191,480,703,903,293,58,815];
    let d:List<u32>=[533,658,38,504,985,182,364,74,672,470,613,804,519,338,64,554,161,448,35,559,893,475,12,828,648,966,782,91,538,774,460,957];
    return a.concat(b).concat(c).concat(d);
}
fn strip1()->List<u32> {
    let a:List<u32>=[259,919,391,610,319,708,946,572,862,310,36,941,235,743,908,676,265,753,871,246,693,318,752,225,530,55,252,344,996,210,635,98];
    let b:List<u32>=[706,169,772,236,855,1,497,249,134,771,420,666,119,578,387,94,980,357,520,131,972,424,148,923,375,699,845,437,665,9,392,847];
    let c:List<u32>=[557,459,982,124,444,659,818,405,636,905,199,495,999,287,850,474,611,174,803,639,68,841,505,620,106,952,583,162,791,521,913,306];
    let d:List<u32>=[819,25,354,579,934,296,172,993,44,529,323,779,52,704,181,770,17,901,270,484,361,705,251,790,328,477,42,301,959,239,683,122];
    return a.concat(b).concat(c).concat(d);
}
fn strip2()->List<u32> {
    let a:List<u32>=[217,622,888,719,66,537,756,353,709,945,150,859,615,454,334,944,545,414,674,1016,208,902,24,990,188,769,899,645,485,86,426,997];
    let b:List<u32>=[778,476,283,183,411,879,103,607,228,446,587,390,224,882,82,657,245,138,849,59,567,440,656,526,400,569,130,370,830,746,588,349];
    let c:List<u32>=[664,100,809,1006,633,244,787,491,840,112,747,11,988,525,729,395,984,604,315,721,158,825,264,102,854,727,261,1021,206,39,938,154];
    let d:List<u32>=[891,329,548,57,464,916,340,30,1012,297,884,643,337,146,263,814,29,507,786,430,933,348,713,917,333,16,616,451,696,555,272,506];
    return a.concat(b).concat(c).concat(d);
}
fn strip3()->List<u32> {
    let a:List<u32>=[3,970,675,380,736,133,576,680,407,552,207,438,823,568,937,487,196,887,84,226,627,40,551,205,500,962,802,113,326,877,755,409];
    let b:List<u32>=[585,248,157,861,292,963,214,806,156,718,956,117,685,47,760,330,624,702,366,976,462,764,992,398,642,179,379,535,955,67,189,843];
    let c:List<u32>=[724,461,800,540,21,655,501,360,924,51,494,372,870,234,431,110,960,271,547,816,176,302,108,827,61,759,904,218,670,479,638,342];
    let d:List<u32>=[912,76,332,998,422,892,85,836,233,632,783,267,536,1015,663,832,456,139,898,27,668,566,895,483,692,305,570,101,833,389,1013,126];
    return a.concat(b).concat(c).concat(d);
}
fn strip4()->List<u32> {
    let a:List<u32>=[223,650,748,193,609,254,728,452,563,331,973,77,617,163,351,10,603,734,219,509,363,742,227,355,170,1008,439,255,732,33,280,561];
    let b:List<u32>=[443,935,503,53,792,369,143,1004,14,698,185,886,425,780,922,517,308,974,416,794,1022,116,930,586,805,13,853,592,964,488,784,860];
    let c:List<u32>=[359,144,288,874,546,939,654,285,869,383,486,726,300,87,688,241,856,72,646,152,290,458,50,660,502,385,679,93,347,177,625,71];
    let d:List<u32>=[1000,589,714,417,221,83,467,763,171,598,826,48,575,986,463,135,767,534,345,876,558,717,839,268,140,889,212,539,715,929,316,750];
    return a.concat(b).concat(c).concat(d);
}
fn strip5()->List<u32> {
    let a:List<u32>=[455,824,32,977,634,810,350,527,981,115,279,940,198,356,628,900,421,197,690,28,925,184,399,969,725,322,951,428,821,22,510,194];
    let b:List<u32>=[269,127,514,327,165,914,26,238,631,432,740,508,673,813,97,281,590,995,808,490,320,612,69,489,571,41,757,123,257,600,866,691];
    let c:List<u32>=[393,606,852,722,402,573,701,881,799,70,896,336,6,442,928,700,43,362,141,242,776,1014,707,231,817,394,618,499,1019,373,81,927];
    let d:List<u32>=[761,989,237,109,942,275,449,147,376,253,591,178,1009,556,202,406,864,513,947,599,427,104,367,875,120,978,289,797,180,661,478,167];
    return a.concat(b).concat(c).concat(d);
}
fn strip6()->List<u32> {
    let a:List<u32>=[317,2,447,644,796,56,1002,553,677,965,468,851,710,295,801,136,739,274,667,15,897,549,273,647,471,201,689,5,906,294,838,542];
    let b:List<u32>=[695,580,907,343,523,203,762,299,18,775,125,381,62,637,473,983,584,78,415,831,209,737,950,34,777,883,378,574,435,744,63,954];
    let c:List<u32>=[137,216,741,75,880,436,651,921,498,222,623,812,247,918,99,358,230,931,773,311,492,149,404,597,307,543,90,936,159,619,243,410];
    let d:List<u32>=[863,469,1017,282,564,151,377,95,844,352,948,541,418,735,565,867,694,515,111,621,991,687,846,96,1010,190,712,807,325,1001,518,781];
    return a.concat(b).concat(c).concat(d);
}
fn strip7()->List<u32> {
    let a:List<u32>=[641,324,107,629,811,932,730,276,596,711,164,31,994,186,304,8,433,195,873,382,46,262,522,341,751,450,266,496,73,678,365,37];
    let b:List<u32>=[958,528,723,408,23,240,472,1018,60,445,865,321,662,482,834,745,1005,582,277,758,466,793,132,915,652,7,961,608,911,213,872,160];
    let c:List<u32>=[256,789,192,975,512,681,128,788,550,204,749,531,890,80,594,173,339,92,920,653,175,979,605,397,211,842,335,142,403,754,581,441];
    let d:List<u32>=[894,45,368,858,309,820,388,626,312,926,401,129,258,384,953,453,684,798,413,19,544,314,868,54,577,465,686,785,524,20,313,671];
    return a.concat(b).concat(c).concat(d);
}
fn ranks()->List<u32> {
    let top=strip0().concat(strip1()).concat(strip2()).concat(strip3());
    let bottom=strip4().concat(strip5()).concat(strip6()).concat(strip7());
    return top.concat(bottom);
}
