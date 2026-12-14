shader_type canvas_item;
render_mode unshaded;
uniform sampler2D scene : hint_screen_texture, repeat_disable, filter_linear;
uniform float grain;
uniform float blur;
uniform vec2 sun;
uniform float flare;
uniform float stress;
uniform float redout;
uniform float rush;
float hash(vec2 p){ return fract(52.982*fract(dot(p,vec2(0.06711,0.005837)))); }
void fragment(){
 vec2 q=SCREEN_UV-.5;
 float r=length(q);
 vec3 c=texture(scene,SCREEN_UV).rgb;
 if(blur>.001){
  for(int i=1;i<=4;i++){ c+=texture(scene,SCREEN_UV-q*float(i)*.012*blur*r).rgb; }
  c*=.2;
 }
 if(flare>.001){
  vec2 d=(sun-.5);
  float i=length((q-d)*vec2(1.77,1.));
  c+=vec3(1.,.65,.29)*flare*(.02/(i+.03)+.04*exp(-abs(q.y-d.y)*100.));
  c+=vec3(.21,.59,.87)*flare*.14*(1.-smoothstep(.044,.046,length((q+d*.86)*vec2(1.77,1.))));
 }
 if(rush>.01){
  float streak=hash(vec2(floor(atan(q.y,q.x)*150.),floor(TIME*24.)));
  c+=rush*step(.951,streak)*smoothstep(.3,.72,r)*.65;
 }
 c+=vec3((hash(FRAGCOORD.xy+fract(TIME*5.)*132.)-.5)*grain);
 c*=1.-smoothstep(.19,.76,r)*.17;
 float edge=smoothstep(.12,.59,r);
 c=mix(c,vec3(.22,.006,.002),edge*redout);
 c*=1.-stress*(.28+.72*edge);
 COLOR=vec4(c,1.);
}
