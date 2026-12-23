module Studio.GeometryRecipes;

// Generated from the pinned Studio package by scripts/raising/geometry-recipes.mjs.
import "js_number.ink" as number;
import "js_math.ink" as numeric;
import "js_vectors.ink" as vectors;

// pu44-world-link-geometry.js fractions
pub fn spanFractions()->List<f64> {
return buffer_fill(9,0f64).freeze().map_indexed(fn(web_local_0)=>fn(web_local_1)=>number.divide(f64_from_u32(web_local_0),f64_from_bits(4620693217682128896)));
}

// p74-hermite-surfaces.js corners
pub fn hermiteCorners()->List<List<f64>> {
return buffer_fill(8,0f64).freeze().map_indexed(fn(web_local_0)=>fn(web_local_1)=>[number.bit_and(f64_from_u32(web_local_0),f64_from_bits(4607182418800017408)),number.bit_and(number.right(f64_from_u32(web_local_0),f64_from_bits(4607182418800017408)),f64_from_bits(4607182418800017408)),number.bit_and(number.right(f64_from_u32(web_local_0),f64_from_bits(4611686018427387904)),f64_from_bits(4607182418800017408))]);
}

// par-geometry-raster.js octants
pub fn rasterOctants_aux_430_number(web_local_2:f64)->List<f64> {
return [number.bit_and(web_local_2,f64_from_bits(4607182418800017408)),number.bit_and(number.right(web_local_2,f64_from_bits(4607182418800017408)),f64_from_bits(4607182418800017408)),number.bit_and(number.right(web_local_2,f64_from_bits(4611686018427387904)),f64_from_bits(4607182418800017408))];
}
pub fn rasterOctants()->List<List<f64>> {
return buffer_fill(8,0f64).freeze().map_indexed(fn(web_local_0)=>fn(web_local_1)=>rasterOctants_aux_430_number(f64_from_u32(web_local_0)));
}

// p06-implicit-meshing.js corners
pub fn implicitCorners()->List<List<f64>> {
return [[f64_from_bits(0),f64_from_bits(0),f64_from_bits(0)],[f64_from_bits(4607182418800017408),f64_from_bits(0),f64_from_bits(0)],[f64_from_bits(4607182418800017408),f64_from_bits(4607182418800017408),f64_from_bits(0)],[f64_from_bits(0),f64_from_bits(4607182418800017408),f64_from_bits(0)],[f64_from_bits(0),f64_from_bits(0),f64_from_bits(4607182418800017408)],[f64_from_bits(4607182418800017408),f64_from_bits(0),f64_from_bits(4607182418800017408)],[f64_from_bits(4607182418800017408),f64_from_bits(4607182418800017408),f64_from_bits(4607182418800017408)],[f64_from_bits(0),f64_from_bits(4607182418800017408),f64_from_bits(4607182418800017408)]];
}

// p06-implicit-meshing.js tets
pub fn implicitTets()->List<List<f64>> {
return [[f64_from_bits(0),f64_from_bits(4617315517961601024),f64_from_bits(4607182418800017408),f64_from_bits(4618441417868443648)],[f64_from_bits(0),f64_from_bits(4607182418800017408),f64_from_bits(4611686018427387904),f64_from_bits(4618441417868443648)],[f64_from_bits(0),f64_from_bits(4611686018427387904),f64_from_bits(4613937818241073152),f64_from_bits(4618441417868443648)],[f64_from_bits(0),f64_from_bits(4613937818241073152),f64_from_bits(4619567317775286272),f64_from_bits(4618441417868443648)],[f64_from_bits(0),f64_from_bits(4619567317775286272),f64_from_bits(4616189618054758400),f64_from_bits(4618441417868443648)],[f64_from_bits(0),f64_from_bits(4616189618054758400),f64_from_bits(4617315517961601024),f64_from_bits(4618441417868443648)]];
}

// p42-spectral-fields.js quadrature
pub fn quadrature()->List<List<f64>> {
return buffer_fill(128,0f64).freeze().map_indexed(fn(web_local_0)=>fn(web_local_1)=>[number.divide(number.multiply(number.multiply(f64_from_bits(4614256656552045848),f64_from_bits(4611686018427387904)),f64_from_u32(web_local_0)),f64_from_bits(4638707616191610880)),numeric.sin(number.divide(number.multiply(number.multiply(f64_from_bits(4614256656552045848),f64_from_bits(4611686018427387904)),f64_from_u32(web_local_0)),f64_from_bits(4638707616191610880)))]);
}

// par-geometry-raster.js orient.x
pub fn sliceX(web_local_0:List<f64>)->List<f64> {
return [vectors.atNumber(web_local_0,2),vectors.atNumber(web_local_0,1),number.negate(vectors.atNumber(web_local_0,0))];
}

// par-geometry-raster.js orient.y
pub fn sliceY(web_local_0:List<f64>)->List<f64> {
return [vectors.atNumber(web_local_0,0),vectors.atNumber(web_local_0,2),number.negate(vectors.atNumber(web_local_0,1))];
}

// par-geometry-raster.js orient.z
pub fn sliceZ(web_local_0:List<f64>)->List<f64> {
return [vectors.atNumber(web_local_0,0),vectors.atNumber(web_local_0,1),vectors.atNumber(web_local_0,2)];
}

// p42-spectral-fields.js timePhase
pub fn timePhase(web_local_0:f64,web_local_1:f64,web_local_2:f64)->f64 {
return number.add(number.multiply(number.multiply(f64_from_bits(4614256656552045848),f64_from_bits(4611686018427387904)),number.remainder(number.multiply(web_local_0,web_local_1),f64_from_bits(4607182418800017408))),number.remainder(web_local_2,number.multiply(f64_from_bits(4614256656552045848),f64_from_bits(4611686018427387904))));
}

// p84-field-outputs.js pigment.packed
pub fn pigment(web_local_0:List<f64>)->f64 {
return foldl(web_local_0,f64_from_bits(0),fn(web_local_1)=>fn(web_local_3)=>number.add(number.multiply(web_local_3,f64_from_bits(4643211215818981376)),number.round(number.multiply(f64_from_bits(4643176031446892544),web_local_1))));
}

// p84-field-outputs.js twoToWorld
pub fn toWorld(web_local_0:List<f64>,web_local_1:f64)->List<f64> {
return [vectors.atNumber(web_local_0,0),web_local_1,vectors.atNumber(web_local_0,1)];
}

// p84-field-outputs.js relief.point
pub fn relief(web_local_0:List<f64>,web_local_1:List<f64>,web_local_2:f64,web_local_3:f64,web_local_4:f64,web_local_5:f64)->List<f64> {
let web_local_6:f64=number.add(web_local_3,number.multiply(web_local_4,web_local_5));
return (web_local_0).map_indexed(fn(web_local_7)=>fn(web_local_8)=>number.add(web_local_8,number.multiply(web_local_6,number.divide(vectors.atNumber(web_local_1,web_local_7),web_local_2))));
}

// p84-field-outputs.js density.sample
pub fn density(web_local_0:f64,web_local_1:f64)->f64 {
return number.multiply(numeric.max(f64_from_bits(0),web_local_0),web_local_1);
}
