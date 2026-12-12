// A physical loop, bevelled case and textured display rotate about the wrist axis.
async () => {
  const T = window.THREE;
  const host = document.querySelector('.on .watch');
  const renderer = new T.WebGLRenderer({alpha:true, antialias:true, preserveDrawingBuffer:true});
  renderer.setSize(1080,1080,false);
  const camera = new T.PerspectiveCamera(29,1,0.1,100);
  camera.position.z = 16;
  const scene = new T.Scene();
  const wrist = new T.Group();
  scene.add(wrist);
  const studio = document.createElement('canvas');
  studio.width=1024;
  studio.height=512;
  const ctx = studio.getContext('2d');
  ctx.fillStyle='#22232a';
  ctx.fillRect(0,0,1024,512);
  for(const x of [30,280,420,700,800,930]) {
    ctx.fillStyle = x===420 ? '#a5bccd' : '#fff';
    ctx.fillRect(x,60,x%3===0 ? 24:88,345);
  }
  const env = new T.CanvasTexture(studio);
  env.mapping=T.EquirectangularReflectionMapping;
  env.colorSpace=T.SRGBColorSpace;
  scene.environment=env;
  const metal = new T.MeshStandardMaterial({color:0x98999e,metalness:.93,roughness:.22});
  const rubber = new T.MeshStandardMaterial({color:0x24252a,roughness:.55});
  function add(geometry,material,x,y,z) {
    const mesh=new T.Mesh(geometry,material);
    mesh.position.set(x,y,z);
    wrist.add(mesh);
    return mesh;
  }
  function rounded(w,h,r) {
    const s=new T.Shape();
    const x=w/2-r, y=h/2-r;
    s.absarc(x,y,r,0,Math.PI/2);
    s.absarc(-x,y,r,Math.PI/2,Math.PI);
    s.absarc(-x,-y,r,Math.PI,1.5*Math.PI);
    s.absarc(x,-y,r,1.5*Math.PI,2*Math.PI);
    s.closePath();
    return s;
  }
  function caseLayer(w,h,z,bevel,depth,material) {
    add(new T.ExtrudeGeometry(rounded(w,h,.76),{
      depth,bevelSize:bevel,bevelThickness:bevel,bevelSegments:10,curveSegments:18
    }),material,0,0,z);
  }
  caseLayer(3.62,4.38,1.72,.32,.51,metal);
  caseLayer(3.66,4.42,2.44,.24,.06,new T.MeshStandardMaterial({
    color:0x020204,metalness:.3,roughness:.18,envMapIntensity:.4
  }));
  // Bend a broad, round-edged strap around the axis through the case.
  const loop = new T.ExtrudeGeometry(rounded(2.85,.24,.115),{
    depth:2*Math.PI, steps:144, bevelEnabled:false, curveSegments:6
  });
  const pos=loop.attributes.position;
  for(let i=0;i<pos.count;i++){
    const angle=pos.getZ(i);
    const r=pos.getY(i);
    pos.setXYZ(i,pos.getX(i),(3.35+r)*Math.sin(angle),Math.min(2.2,2.96*Math.cos(angle))+r);
  }
  loop.computeVertexNormals();
  add(loop,rubber,0,0,0);
  function crown(radius,length,x,y,z,material) {
    const part=add(new T.CylinderGeometry(radius,radius,length,64),material,x,y,z);
    part.rotation.z=Math.PI/2;
  }
  crown(.44,.34,2.19,1,2.03,metal);
  crown(.34,.02,2.37,1,2.03,rubber);
  for(let i=0;i<48;i++){
    const a=i*Math.PI/24;
    crown(.022,.30,2.19,1+.44*Math.sin(a),2.03+.44*Math.cos(a),metal);
  }
  const display = new T.ShapeGeometry(rounded(3.65,4.35,.79),24);
  const coords=display.attributes.position;
  for(let i=0;i<coords.count;i++) display.attributes.uv.setXY(i,coords.getX(i)/3.65+.5,coords.getY(i)/4.35+.5);
  const screen=await new T.TextureLoader().loadAsync(new URL('captures/watch.png',location.href).href);
  screen.colorSpace=T.SRGBColorSpace;
  const ink=new T.MeshBasicMaterial({map:screen});
  add(display,ink,0,0,2.75);
  const rim=new T.DirectionalLight(0xffffff,2.4);
  rim.position.set(-4,7,3);
  scene.add(rim);
  host.replaceChildren(renderer.domElement);
  host.style.setProperty('top',innerHeight>2400?'1150px':'1060px','important');
  const counter=document.createElement('div');
  counter.className='counter';
  host.parentElement.append(counter);
  const pulse=(t,center,width)=>Math.exp(-(((t-center)/width)**2));
  function flick(t) {
    return -.16*pulse(t,-.24,.15)+.84*pulse(t,.02,.15)-.17*pulse(t,.29,.17)+.04*pulse(t,.51,.16);
  }
  window.watchFrame=t=>{
    const kick=flick(t-1.7)-flick(t-4.1);
    wrist.rotation.set(-.07+kick,-.46+.09*Math.sin(t*1.2),.08-.18*kick,'YXZ');
    const flash=pulse(t,1.8,.17)+pulse(t,4.2,.17);
    ink.color.setScalar(1+flash*3);
    counter.textContent=t>=1.76 && t<4.16 ? 'Slide 08' : 'Slide 07';
    counter.style.transform='scale('+(1+flash*.14)+')';
    renderer.render(scene,camera);
  };
  window.watchFrame(0);
}
