// Keep require(...).load() synchronous for legacy authoring scripts.
const {createStudio}=require('./build/studio.mjs');
module.exports=createStudio(require('ink-studio')).studio;
