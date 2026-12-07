import test from 'node:test';
import assert from 'node:assert/strict';
import {serviceFiles} from './service-icons.mjs';
import {upgradeServiceImages} from './icon-upgrade.mjs';
test('service art is SVG with Retina-safe intrinsic dimensions',()=>{
 for(const file of Object.values(serviceFiles)){
  assert.equal(file.mimeType,'image/svg+xml');
  const svg=Buffer.from(file.dataURL.split(',')[1],'base64').toString();
  assert.match(svg,/<svg[^>]*width="1024"/);assert.match(svg,/<svg[^>]*height="1024"/);assert.match(svg,/viewBox=/);
 }
});
test('old saved service PNGs upgrade without moving nodes or replacing user images',()=>{
 const elements=[{id:'service-icon',type:'image',fileId:'gemini-service-s3',x:123,y:456,width:96,height:96},{id:'photo',type:'image',fileId:'user-image',x:9,y:9}];
 const files={'gemini-service-s3':{dataURL:'old64png'},'user-image':{dataURL:'user-photo'}};
 const upgraded=upgradeServiceImages(elements,files);
 assert.equal(upgraded[0].fileId,serviceFiles.s3.id);assert.equal(upgraded[0].x,123);assert.equal(upgraded[0].y,456);
 assert.equal(upgraded[1],elements[1]);assert.equal(files['user-image'].dataURL,'user-photo');assert.equal(files['gemini-service-s3'],undefined);
});
