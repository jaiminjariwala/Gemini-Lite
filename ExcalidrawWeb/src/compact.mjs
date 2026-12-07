import {simplifyRoute} from './layout.mjs';
const overlaps=(a,b)=>a.x<b.x+b.width&&a.x+a.width>b.x&&a.y<b.y+b.height&&a.y+a.height>b.y;
function blocked(a,b,rects){return rects.some(r=>a.y===b.y?(a.y>r.y+.01&&a.y<r.y+r.height-.01&&Math.max(a.x,b.x)>r.x+.01&&Math.min(a.x,b.x)<r.x+r.width-.01):(a.x>r.x+.01&&a.x<r.x+r.width-.01&&Math.max(a.y,b.y)>r.y+.01&&Math.min(a.y,b.y)<r.y+r.height-.01));}
class Heap{
 data=[];
 push(v){let i=this.data.push(v)-1;while(i){const p=(i-1)>>1;if(this.data[p].f<=v.f)break;this.data[i]=this.data[p];i=p;}this.data[i]=v;}
 pop(){const out=this.data[0],v=this.data.pop();if(this.data.length){let i=0;while(i*2+1<this.data.length){let c=i*2+1;if(c+1<this.data.length&&this.data[c+1].f<this.data[c].f)c++;if(this.data[c].f>=v.f)break;this.data[i]=this.data[c];i=c;}this.data[i]=v;}return out;}
}
function search(start,end,rects){
 const xs=[...new Set([start.x,end.x,...rects.flatMap(r=>[r.x,r.x+r.width])])].sort((a,b)=>a-b),ys=[...new Set([start.y,end.y,...rects.flatMap(r=>[r.y,r.y+r.height])])].sort((a,b)=>a-b);
 xs.unshift(xs[0]-35);xs.push(xs.at(-1)+35);ys.unshift(ys[0]-35);ys.push(ys.at(-1)+35);
 const sx=xs.indexOf(start.x),sy=ys.indexOf(start.y),ex=xs.indexOf(end.x),ey=ys.indexOf(end.y),heap=new Heap(),cost=new Map(),previous=new Map();
 const key=(x,y,d)=>`${x},${y},${d}`;
 const first=key(sx,sy,0);cost.set(first,0);heap.push({x:sx,y:sy,d:0,g:0,f:0,k:first});
 let found;
 while(heap.data.length){
  const s=heap.pop();if(s.g!==cost.get(s.k))continue;if(s.x===ex&&s.y===ey){found=s.k;break;}
  for(const [dx,dy,d]of [[1,0,1],[-1,0,1],[0,1,2],[0,-1,2]]){
   const x=s.x+dx,y=s.y+dy;if(x<0||y<0||x>=xs.length||y>=ys.length)continue;
   const a={x:xs[s.x],y:ys[s.y]},b={x:xs[x],y:ys[y]};if(blocked(a,b,rects))continue;
   const g=s.g+Math.abs(a.x-b.x)+Math.abs(a.y-b.y)+(s.d&&s.d!==d?28:0),k=key(x,y,d);
   if(g>=(cost.get(k)??Infinity))continue;cost.set(k,g);previous.set(k,s.k);
   heap.push({x,y,d,g,k,f:g+Math.abs(xs[x]-end.x)+Math.abs(ys[y]-end.y)});
  }
 }
 if(!found)return null;
 const path=[];for(let k=found;k;k=previous.get(k)){const[x,y]=k.split(',').map(Number);path.unshift({x:xs[x],y:ys[y]});}
 return simplifyRoute(path);
}
function port(n,side,slot=0,count=1){
 const offset=slot?Math.ceil(slot/2)*28*(slot%2?1:-1):0;
 const x=n.x+n.width/2+((side==='N'||side==='S')?offset:0),y=n.y+n.height/2+((side==='E'||side==='W')?offset:0);
 const p=side==='E'?{x:n.x+n.width,y}:side==='W'?{x:n.x,y}:side==='N'?{x,y:n.y}:{x,y:n.y+n.height};
 return {p,escape:{x:p.x+(side==='E'?52:side==='W'?-52:0),y:p.y+(side==='S'?52:side==='N'?-52:0)}};
}
export function foldedCandidates(graph,sizeFor,captionFor,headerHeight){
 if(graph.groups?.length||graph.nodes.length<4||graph.nodes.length>24)return [];
 const incoming=new Map(graph.nodes.map(n=>[n.id,0])),next=new Map(graph.nodes.map(n=>[n.id,[]]));
 for(const e of graph.edges){incoming.set(e.target,incoming.get(e.target)+1);next.get(e.source)?.push(e.target);}
 const queue=graph.nodes.filter(n=>incoming.get(n.id)===0).map(n=>n.id),order=[];
 for(let i=0;i<queue.length;i++){const id=queue[i];order.push(id);for(const to of next.get(id)){incoming.set(to,incoming.get(to)-1);if(!incoming.get(to))queue.push(to);}}
 if(order.length!==graph.nodes.length)return [];
 const definitions=new Map(graph.nodes.map(n=>[n.id,n])),maxWidth=Math.max(...graph.nodes.map(n=>Math.max(sizeFor(n).width,captionFor(n)?.width||0))),maxHeight=Math.max(...graph.nodes.map(n=>sizeFor(n).height+(captionFor(n)?.height||0)));
 const gap=Math.max(130,...graph.edges.map(e=>Math.min(220,e.label.length*11)+28)),candidates=[];
 for(let columns=2;columns<=Math.min(5,Math.ceil(graph.nodes.length/2));columns++){
  const nodes=order.map((id,i)=>{const n=definitions.get(id),size=sizeFor(n),row=Math.floor(i/columns),col=row%2?columns-1-i%columns:i%columns;return {...n,...size,x:55+col*(maxWidth+gap)+(maxWidth-size.width)/2,y:headerHeight+40+row*(maxHeight+120)};});
  const map=new Map(nodes.map(n=>[n.id,n])),bodies=nodes.map(n=>({x:n.x-14,y:n.y-14,width:n.width+28,height:n.height+28})),captions=nodes.flatMap(n=>{const c=captionFor(n);return c?[{x:n.x+(c.left??(n.width-c.width)/2)-8,y:n.y+n.height+3,width:c.width+16,height:c.height}]:[];}),obstacles=[...bodies,...captions],labels=[],edges=[];
  const belowClear=n=>{const c=captionFor(n);return !c||(c.left!==undefined&&c.left+c.width<n.width/2-12);};
  const plans=new Map(),slots=new Map();
  for(const e of graph.edges){
   const a=map.get(e.source),b=map.get(e.target),dx=b.x+b.width/2-a.x-a.width/2,dy=b.y+b.height/2-a.y-a.height/2;
   const horizontal=Math.abs(dx)>Math.abs(dy),pair=horizontal?(dx>0?['E','W']:['W','E']):(dy>0?[belowClear(a)?'S':'E','N']:['N',belowClear(b)?'S':'E']);
   const indices=[e.source,e.target].map((id,i)=>{const key=id+':'+pair[i],slot=slots.get(key)||0;slots.set(key,slot+1);return slot;});
   plans.set(e.id,{pair,indices});
  }
  let failed=[...slots.entries()].some(([key,count])=>{
   const split=key.lastIndexOf(':'),node=map.get(key.slice(0,split)),side=key.slice(split+1);
   return (count-1)*28>(['N','S'].includes(side)?node.width:node.height)-24;
  });
  if(failed)continue;
  for(const e of graph.edges){
   const a=map.get(e.source),b=map.get(e.target),dx=b.x+b.width/2-a.x-a.width/2,dy=b.y+b.height/2-a.y-a.height/2;
   const horizontal=Math.abs(dx)>Math.abs(dy),pair=horizontal?(dx>0?['E','W']:['W','E']):(dy>0?[belowClear(a)?'S':'E','N']:['N',belowClear(b)?'S':'E']);
   const plan=plans.get(e.id);
   const start=port(a,plan.pair[0],plan.indices[0],slots.get(a.id+':'+plan.pair[0])),end=port(b,plan.pair[1],plan.indices[1],slots.get(b.id+':'+plan.pair[1]));
   const route=search(start.escape,end.escape,[...nodes.map(n=>({x:n.x-52,y:n.y-52,width:n.width+104,height:n.height+104})),...captions,...labels.map(l=>({x:l.x-6,y:l.y-6,width:l.width+12,height:l.height+12}))]);if(!route){failed=true;break;}
   const points=simplifyRoute([start.p,...route,end.p]);let label=null;
   if(e.label){
    const width=Math.min(220,e.label.length*11),height=28;
    const segments=points.slice(1).map((p,i)=>({a:points[i],b:p,length:Math.hypot(p.x-points[i].x,p.y-points[i].y)})).sort((a,b)=>b.length-a.length);
    outer:for(const {a,b}of segments)for(const t of [.5,.25,.75])for(const side of [-1,1]){
     const x=a.x+(b.x-a.x)*t,y=a.y+(b.y-a.y)*t;
     const rect=a.y===b.y?{x:x-width/2,y:y+(side<0?-height-10:10),width,height}:{x:x+(side<0?-width-10:10),y:y-height/2,width,height};
     if(![...obstacles,...labels].some(r=>overlaps(rect,r))){label=rect;labels.push(rect);break outer;}
    }
    if(!label){failed=true;break;}
   }
   edges.push({...e,route:{points,label}});
  }
  if(failed)continue;
  const maxX=Math.max(...nodes.map(n=>n.x+n.width),...edges.flatMap(e=>e.route.points.map(p=>p.x))),maxY=Math.max(...nodes.map(n=>n.y+n.height+(captionFor(n)?.height||0)),...edges.flatMap(e=>e.route.points.map(p=>p.y)));
  candidates.push({width:maxX-55,height:maxY-headerHeight-40,nodes,groups:[],edges});
 }
 return candidates;
}
