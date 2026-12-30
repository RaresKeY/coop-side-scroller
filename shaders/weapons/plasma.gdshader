shader_type canvas_item;
render_mode blend_add, unshaded;

uniform float intensity = 1.0;
uniform float core_size = 1.0;
uniform vec4 core_color : source_color = vec4(0.75,0.98,1.0,1.0);
uniform vec4 halo_color : source_color = vec4(0.06,0.45,1.0,1.0);
uniform float halo = 1.0;
uniform vec4 body_color : source_color = vec4(0.08,0.7,1.0,1.0);
uniform vec4 hot_color : source_color = vec4(0.32,0.92,1.0,1.0);
uniform int core_kind=0;
uniform float clock=0.0;
uniform float core_stretch=1.0;
uniform float core_pulse=0.0;
uniform float core_pulse_rate=1.2;
uniform float core_spin=0.4;
uniform float core_edge=0.16;
uniform float core_turbulence=0.5;
uniform float core_orbit=1.0;
uniform float core_satellites=3.0;
uniform float core_blend=0.6;
uniform float canvas_extent=2.5;

float disk(float radius,float r,float aa) {
	return 1.0-smoothstep(radius-aa,radius+aa,r);
}

void fragment() {
	// Quad size and UV extent grow together to contain orbits and elongated cores
	// while preserving the original core's pixel radius at default settings.
	vec2 p = (UV * 2.0 - 1.0)*canvas_extent;
	float pulse=1.0+core_pulse*sin(clock*core_pulse_rate*6.283185);
	vec2 q=p/(core_size*pulse);
	q.x/=core_stretch;
	vec2 center=q*vec2(1.0,1.35);
	float radius=length(center);
	float aa=max(fwidth(radius)*0.65,0.001);
	float core=1.0-smoothstep(0.056-aa,0.064+aa,radius);
	vec3 color=core_color.rgb*core*1.5;
	color+=halo_color.rgb*exp(-dot(center,center)*220.0)*0.24*halo;
	float r=length(q);
	float angle=atan(q.y,q.x);
	float spin=clock*core_spin*6.283185;
	vec3 body=mix(core_color.rgb,body_color.rgb,core_blend);
	if(core_kind==1) {
		float flow=sin(angle*5.0+spin*1.7+r*28.0)*sin(angle*3.0-spin+r*47.0);
		float surface=0.16+flow*0.012*core_turbulence;
		float fill=disk(surface,r,aa);
		float rim=1.0-smoothstep(0.16*core_edge,0.16*core_edge+aa,abs(r-surface+0.008));
		color=body*fill*(0.30+0.20*flow*core_turbulence);
		color+=hot_color.rgb*rim*0.8+core_color.rgb*exp(-r*r*550.0)*0.7;
		color+=halo_color.rgb*exp(-r*r*60.0)*halo*0.16;
	} else if(core_kind==2) {
		float spiral=pow(0.5+0.5*cos(angle*3.0+spin*2.0-r*42.0),3.0);
		float ring=1.0-smoothstep(0.16*core_edge,0.16*core_edge+aa,abs(r-0.16));
		float veil=smoothstep(0.04,0.09,r)*(1.0-smoothstep(0.18,0.24,r));
		color=body*veil*spiral*(0.4+core_turbulence*0.5)+hot_color.rgb*ring*0.7;
		color+=core_color.rgb*disk(0.019,r,aa)*1.1;
		color+=halo_color.rgb*exp(-r*r*45.0)*halo*0.1;
	} else if(core_kind==3) {
		float d=abs(q.x)/0.23+abs(q.y)/0.09;
		float edge=max(fwidth(d)*0.65,0.015);
		float fill=disk(1.0,d,edge);
		float border=(1.0-smoothstep(core_edge,core_edge+edge,abs(d-1.0)))*fill;
		float facet=(q.y<0.0 ? 0.85 : 0.35)+(q.x>0.0 ? 0.15 : 0.0);
		float shimmer=1.0+sin(spin+q.x*24.0)*core_turbulence*0.18;
		color=body*fill*facet*shimmer+hot_color.rgb*border*0.7;
		color+=core_color.rgb*exp(-q.y*q.y*6000.0)*fill*0.5;
		color+=halo_color.rgb*exp(-d*d*1.8)*halo*0.15;
	} else if(core_kind==4) {
		color=core_color.rgb*disk(0.06,r,aa)*1.1;
		float orbit=0.18*core_orbit;
		float trail=abs(length(q/vec2(1.0,0.72))-orbit);
		color+=body*(1.0-smoothstep(0.006,0.006+aa,trail))*core_edge;
		for(int i=0;i<8;i++) {
			if(float(i)<core_satellites) {
				float theta=spin+float(i)*6.283185/core_satellites;
				vec2 at=vec2(cos(theta),sin(theta)*0.72)*orbit;
				float satellite=length(q-at);
				float size=0.027+0.008*(0.5+0.5*sin(theta));
				vec3 tint=mix(body,hot_color.rgb,0.5+0.5*sin(theta));
				color+=tint*disk(size,satellite,aa)*1.1;
				color+=halo_color.rgb*exp(-satellite*satellite*450.0)*0.18*halo;
			}
		}
	}
	float cutoff = 1.0-smoothstep(canvas_extent-0.2,canvas_extent,max(abs(p.x),abs(p.y)));
	COLOR = vec4(color*intensity,cutoff*COLOR.a);
}
