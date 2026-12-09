// UI screens are authored as actual editable controls, never auto-laid-out services.
function lines(value,width,size,max=12){
 const out=[];for(const paragraph of String(value||'').split('\n')){let line='';for(const word of paragraph.split(/\s+/)){if(line&&(line+' '+word).length*size*.55>width){out.push(line);line=word;}else line+=(line?' ':'')+word;}out.push(line);}
 if(out.length>max){out.length=max;out[max-1]=out[max-1].slice(0,Math.max(3,Math.floor(width/(size*.55))-1))+'…';}return out.join('\n');
}
export function interfaceElements(node){
 const {x,y,width:w,height:h}=node,kind=node.ui.kind,size=node.ui.fontSize||22,fill=node.ui.fill,groupIds=[node.id+'-wireframe'];
 const customData={wireframeNodeID:node.id,title:node.title,service:node.service,responsibilities:node.detail,ui:node.ui};
 const hash=[...node.id].reduce((sum,c)=>sum+c.charCodeAt(0),0),tint=['#dbe7ff','#e7dfff','#d6f2e2','#ffe1cc'][hash%4];
 const out=[],base={strokeColor:'#334155',strokeWidth:1.6,roughness:.35,fillStyle:'solid',groupIds,customData};
 let index=0;
 const add=e=>{const value={...base,id:index++?node.id+'-ui-'+index:node.id,...e};out.push(value);return value;};
 const rect=(rx,ry,rw,rh,color='#ffffff',rounded=false)=>add({type:'rectangle',x:rx,y:ry,width:rw,height:rh,backgroundColor:color,roundness:rounded?{type:3}:null});
 const text=(value,tx,ty,tw,fs=size,color='#26364d',max=12)=>add({type:'text',x:tx,y:ty,text:lines(value,tw,fs,max),fontFamily:1,fontSize:fs,strokeColor:color,strokeWidth:1});
 const line=(ax,ay,bx,by)=>add({type:'line',x:ax,y:ay,points:[[0,0],[bx-ax,by-ay]],strokeWidth:1.5});
 const ellipse=(ex,ey,ew,eh,color='transparent')=>add({type:'ellipse',x:ex,y:ey,width:ew,height:eh,backgroundColor:color});
 const image=(ix,iy,iw,ih)=>{rect(ix,iy,iw,ih,kind==='image'?(fill||tint):tint);line(ix,iy,ix+iw,iy+ih);line(ix+iw,iy,ix,iy+ih);};
 switch(kind){
 case 'screen':{
  rect(x,y,w,h,fill||'#ffffff',w<500);
  if(w<500){text('9:41',x+22,y+14,80,16);line(x+w/2-40,y+h-15,x+w/2+40,y+h-15);}
  else{line(x,y+42,x+w,y+42);for(let i=0;i<3;i++)ellipse(x+16+i*20,y+15,10,10,['#ffb4b4','#ffe297','#9de4bd'][i]);text(node.title,x+100,y+9,w-130,18);}
  break;
 }
 case 'section':rect(x,y,w,h,fill||'#eff4ff',node.shape==='roundedRectangle');break;
 case 'text':text(node.title,x,y,w,size,fill||'#343a40',Math.max(1,Math.floor(h/(size*1.25))));break;
 case 'image':image(x,y,w,h);break;
 case 'button':{
  rect(x,y,w,h,fill||'#4779e8',true);
  const fs=Math.max(12,Math.min(size,h*.42,(w-20)/(Math.max(1,node.title.length)*.58))),label=lines(node.title,w-20,fs,1),tw=Math.min(w-20,label.length*fs*.55);
  text(label,x+(w-tw)/2,y+(h-fs*1.25)/2,tw+2,fs,fill&&['#ffffff','#f5f7f9'].includes(fill.toLowerCase())?'#343a40':'#ffffff',1);break;
 }
 case 'input':rect(x,y,w,h,fill||'#ffffff',true);text(node.title,x+14,y+(h-Math.min(size,20)*1.25)/2,w-28,Math.min(size,20),'#727985',1);break;
 case 'checkbox':{
  const box=Math.min(22,h-4);rect(x,y+2,box,box,node.ui.checked?'#e5ddff':fill||'#ffffff');
  if(node.ui.checked){line(x+4,y+box*.55,x+box*.45,y+box-3);line(x+box*.45,y+box-3,x+box-3,y+5);}
  text(node.title,x+box+12,y,w-box-12,Math.min(size,20),'#343a40',Math.max(1,Math.floor(h/25)));break;
 }
 case 'icon':{
  const icon=(node.service||node.title).toLowerCase();
  if(/search/.test(icon)){ellipse(x+2,y+2,w*.6,h*.6);line(x+w*.58,y+h*.58,x+w-2,y+h-2);}
  else if(/profile|user|avatar/.test(icon)){ellipse(x+w*.3,y,w*.4,h*.4);ellipse(x+w*.08,y+h*.45,w*.84,h*.52);}
  else if(/plus|add/.test(icon)){line(x+w/2,y+2,x+w/2,y+h-2);line(x+2,y+h/2,x+w-2,y+h/2);}
  else{for(let i=0;i<3;i++)line(x,y+4+i*(h-8)/2,x+w,y+4+i*(h-8)/2);}
  break;
 }
 case 'card':{
  rect(x,y,w,h,fill||'#ffffff',true);const ih=Math.max(30,Math.min(h*.53,h-76));image(x+12,y+12,w-24,ih);
  text(node.title,x+14,y+ih+24,w-28,Math.min(size,22),'#343a40',1);
  if(node.service)text(node.service,x+14,y+ih+54,w-28,16,'#727985',2);break;
 }
 }
 return out;
}
