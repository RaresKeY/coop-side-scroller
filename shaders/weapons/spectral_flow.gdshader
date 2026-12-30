shader_type canvas_item;
render_mode blend_add, unshaded;

uniform vec4 hot_color : source_color = vec4(0.32,0.92,1.0,1.0);
uniform vec4 body_color : source_color = vec4(0.08,0.7,1.0,1.0);
uniform vec4 tail_color : source_color = vec4(0.03,0.25,0.8,1.0);
uniform vec4 halo_color : source_color = vec4(0.025,0.19,0.85,1.0);
uniform int color_mode=0;
uniform int kind=0;
uniform float color_mix=0.8;
uniform float cycle_speed=0.18;
uniform float hue_spread=0.4;
uniform float gradient_bias=1.0;
uniform float saturation=1.0;
uniform float contrast=1.0;
uniform float exposure=0.0;
uniform float flicker=0.3;
uniform float clock=0.0;
uniform float ring_width=0.12;
uniform float tail_twist=0.3;

vec3 rainbow(float h) {
	return mix(vec3(1.0),clamp(abs(fract(h+vec3(0.0,0.66667,0.33333))*6.0-3.0)-1.0,0.0,1.0),0.78);
}

// Endpoint coverage adds to one along a continuous strand, avoiding bright join beads.
void fragment() {
	float half_length=COLOR.r;
	float layer=COLOR.g;
	float lane=floor(COLOR.b/2.0);
	float age=pow(mod(COLOR.b,2.0),gradient_bias);
	float opacity=COLOR.a;
	float distance=abs(UV.y);
	// Resolve the edge at the viewport's pixel size, without blurring the strand body.
	float aa=max(fwidth(distance)*0.6,0.01);
	float halo=exp(-distance*distance*5.0)*(1.0-smoothstep(0.78,1.0,distance));
	float strand=(1.0-smoothstep(0.48-aa,0.76+aa,distance))*(1.0-0.25*min(distance,1.0));
	float cap=mix(1.0,0.65,layer);
	float coverage=smoothstep(-cap,cap,UV.x+half_length)-smoothstep(-cap,cap,UV.x-half_length);
	float density=mix(halo,strand,layer)*coverage;
	if(kind==1) {
		float d=length(vec2(max(abs(UV.x)-half_length,0.0),UV.y));
		float edge=max(fwidth(d)*0.65,0.01);
		density=mix(exp(-d*d*4.0)*(1.0-smoothstep(0.8,1.0,d)),1.0-smoothstep(0.55-edge,0.85+edge,d),layer);
	}
	if(kind==3) {
		float fold=0.65+0.35*cos(UV.y*8.0+age*9.0+clock*tail_twist*6.283185);
		float silk=(1.0-smoothstep(0.72-aa,0.96+aa,distance))*(0.35+0.65*fold);
		density=mix(halo,silk,layer)*coverage;
	}
	if(kind==4) {
		float r=length(UV);
		float seed=COLOR.r*13.0;
		float billow=sin(UV.x*7.0+seed+clock*0.4)*sin(UV.y*6.0-seed-clock*0.3);
		billow+=0.45*sin(UV.x*14.0-UV.y*11.0+seed);
		float edge=r+billow*0.065;
		density=exp(-r*r*3.0)*(0.65+0.2*billow)*(1.0-smoothstep(0.58,0.96,edge));
	}
	if(kind==5) {
		float r=length(UV);
		float aa_ring=max(fwidth(r)*0.7,0.008);
		float d=abs(r-0.73);
		density=1.0-smoothstep(ring_width*0.5-aa_ring,ring_width*0.5+aa_ring,d);
		density+=exp(-d*d*80.0)*0.12;
	}
	vec3 hue=mix(halo_color.rgb,body_color.rgb,layer);
	hue=mix(hue,tail_color.rgb,age*0.5);
	// Fresh emitted light is cyan, cooling to blue as the real material falls behind.
	vec3 hot=mix(halo_color.rgb*vec3(1.0,1.9,1.18),hot_color.rgb,layer);
	hue=mix(hue,hot,exp(-age*10.0)*0.8);
	if(color_mode==1) hue=mix(hue,mix(body_color.rgb,tail_color.rgb,fract(lane*0.618)),color_mix);
	if(color_mode==2) hue=mix(hue,mix(hot_color.rgb,tail_color.rgb,0.5+0.5*sin((age*1.8+clock*cycle_speed)*6.283185)),color_mix);
	if(color_mode==3) hue=mix(hue,rainbow(clock*cycle_speed+age*hue_spread+lane*0.12),color_mix);
	float luma=dot(hue,vec3(0.2126,0.7152,0.0722));
	hue=mix(vec3(luma),hue,saturation);
	hue=max(vec3(0.0),(hue-0.18)*contrast+0.18)*exp2(exposure);
	if(kind==2) density*=mix(1.0,step(0.18,fract(sin(floor(age*48.0)+lane*13.0+floor(clock*22.0))*43758.54)),flicker);
	COLOR=vec4(hue,density*opacity);
}
