// Computes reference values with the browser prototype's own map formulas, so
// tests/test_step2.gd can check that the Godot port makes the same continent.
// Run with Node.js from the project folder:  node tests/tools/make_map_reference.js
const W=4000,H=2600,MS=.35,MW=W*MS,MH=H*MS,SEED=7;
const clamp=(v,a,b)=>v<a?a:v>b?b:v,lerp=(a,b,t)=>a+(b-a)*t;
function h2(i,j){let h=(Math.imul(i,374761393)+Math.imul(j,668265263)+Math.imul(SEED,1013904223))|0;h=Math.imul(h^(h>>>13),1274126177);h^=h>>>16;return(h>>>0)/4294967296}
function vn(x,y){const xi=Math.floor(x),yi=Math.floor(y),xf=x-xi,yf=y-yi,u=xf*xf*(3-2*xf),v=yf*yf*(3-2*yf),a=h2(xi,yi),b=h2(xi+1,yi),c=h2(xi,yi+1),d=h2(xi+1,yi+1);return a+(b-a)*u+(c-a)*v+(a-b-c+d)*u*v}
function fbm(x,y,o){let a=.5,f=1,s=0,n=0;for(let i=0;i<o;i++){s+=a*vn(x*f+i*17.3,y*f-i*9.1);n+=a;a*=.5;f*=2.03}return s/n}
const BLOBS=[[1700,1150,1100,700,0],[2500,1000,700,560,.3],[1150,1700,620,460,-.2],[2350,1700,560,420,.2],[900,900,460,380,0],[1900,600,520,300,.1],
 [3330,520,290,105,.9],[3520,770,230,100,1.15],[3660,1020,190,90,1.35],[3150,330,150,70,.6],
 [3120,1950,170,90,.2],[3360,2090,150,80,-.3],[3560,1900,130,70,.4],[3500,2260,160,70,.1],[3220,2300,120,60,-.2],[3760,2150,110,60,.5],[2960,2150,90,50,0],
 [480,620,150,90,.4],[380,1900,140,80,-.3],[2050,250,150,70,0],[1750,2380,170,80,.2],[2800,2380,120,70,0],[2900,300,100,60,.3],[700,2250,110,60,0],[3800,1500,90,50,.2],[250,1250,90,60,0]];
function landMask(x,y){let m=0;for(const [bx,by,rx,ry,a] of BLOBS){const dx=x-bx,dy=y-by,c=Math.cos(a),s=Math.sin(a),u=(dx*c+dy*s)/rx,v=(-dx*s+dy*c)/ry,d=u*u+v*v;if(d<1&&1-d>m)m=1-d}return m}
const hg=new Float32Array(MW*MH);
for(let py=0;py<MH;py++)for(let px=0;px<MW;px++){const x=px/MS,y=py/MS,wx=x+(fbm(x/520,y/520,3)-.5)*560,wy=y+(fbm(x/520+40,y/520+70,3)-.5)*560,m=Math.min(1,landMask(wx,wy)*2.2);let h=fbm(x/380,y/380,4)*.45+m*.175+(fbm(x/900+7,y/900,2)-.5)*.08*m+(fbm(x/80,y/80,3)-.5)*.09;if(m>0)h+=Math.pow(1-Math.abs(2*fbm(x/300+90,y/300,3)-1),5)*.24*m;hg[py*MW+px]=h}
const mix=(a,b,t)=>[lerp(a[0],b[0],t),lerp(a[1],b[1],t),lerp(a[2],b[2],t)];
function colour(px,py){const i=py*MW+px,h=hg[i];let c;
  if(h<.3){c=mix([14,34,56],[40,90,122],clamp((h-.08)/.22,0,1));if(h>.285)c=mix(c,[96,146,154],(h-.285)/.015*.5)}
  else{if(h<.312)c=[190,178,134];else if(h<.5){c=mix([98,134,70],[132,146,90],(h-.312)/.188);const m=fbm(px/14+50,py/14,3);if(m>.55)c=mix(c,[50,86,48],Math.min(1,(m-.55)*6))}else if(h<.57)c=mix([132,126,88],[118,108,84],(h-.5)/.07);else if(h<.67)c=mix([112,106,100],[150,146,140],(h-.57)/.1);else c=[226,228,224];
    const l=hg[i-1]||h,r=hg[i+1]||h,u=hg[i-MW]||h,dn=hg[i+MW]||h,s=clamp(1-((r-l)+(dn-u))*16,.62,1.35);c=c.map(v=>v*s)}
  return c.map(v=>clamp(Math.round(v),0,255))}
const hAt=(x,y)=>{const px=Math.round(x*MS),py=Math.round(y*MS);return px>=0&&py>=0&&px<MW&&py<MH?hg[py*MW+px]:0};
const HS=10/Math.sqrt(3),HW=10,HH=1.5*HS,HC=Math.ceil(W/HW)+1,HR=Math.ceil(H/HH)+1,HN=HC*HR;
const hcx=h=>{const r=(h/HC)|0;return HW*((h%HC)+.5*(r&1))},hcy=h=>HH*((h/HC)|0);
function hexAt(x,y){const q=(Math.sqrt(3)/3*x-y/3)/HS,r=(2/3*y)/HS,s=-q-r;let rq=Math.round(q),rr=Math.round(r),rs=Math.round(s);const dq=Math.abs(rq-q),dr=Math.abs(rr-r),ds=Math.abs(rs-s);if(dq>dr&&dq>ds)rq=-rr-rs;else if(dr>ds)rr=-rq-rs;
  const col=rq+(rr-(rr&1))/2;if(rr<0||rr>=HR||col<0||col>=HC)return -1;return rr*HC+col}
let landHexes=0;for(let h=0;h<HN;h++)if(hAt(hcx(h),hcy(h))>=.3)landHexes++;
let landPixels=0;for(const v of hg)if(v>=.3)landPixels++;
let SR=12345;const r=()=>(SR=(SR*16807)%2147483647)/2147483647;
const samples=[];for(let k=0;k<300;k++){const px=Math.floor(r()*MW),py=Math.floor(r()*MH);samples.push({px,py,h:hg[py*MW+px],rgb:colour(px,py)})}
const hexes=[];for(let k=0;k<200;k++){const x=r()*W,y=r()*H;hexes.push({x,y,hex:hexAt(x,y)})}
require('fs').writeFileSync('tests/data/map_reference.json',JSON.stringify({hex_cols:HC,hex_rows:HR,land_hexes:landHexes,land_pixels:landPixels,samples,hexes}));
console.log('cols',HC,'rows',HR,'land hexes',landHexes,'land pixels',landPixels,'of',MW*MH);
