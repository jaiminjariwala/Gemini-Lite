import {serviceFiles} from './service-icons.mjs';
export function upgradeServiceImages(elements,files){
 const replacements=new Map();
 for(const [key,file]of Object.entries(serviceFiles))replacements.set(`gemini-service-${key}`,file);
 const next=elements.map(e=>{
  const file=e.type==='image'?replacements.get(e.fileId):null;
  if(!file)return e;
  files[file.id]=file;return {...e,fileId:file.id};
 });
 for(const oldID of replacements.keys())if(!next.some(e=>e.type==='image'&&e.fileId===oldID))delete files[oldID];
 return next;
}
