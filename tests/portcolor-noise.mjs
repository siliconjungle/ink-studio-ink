import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcolor/noise.mjs';

const {near,report}=suite('art-dither-tile');
for(const seed of [0,-3,123456789]){
  const expected=original.KIT.procedural.materials.blueNoise({seed}).ranks;
  near(expected,Int32Array.from(I.ranks(seed>>>0)),'tile '+seed,0);
}
report();
