shader_type canvas_item;
render_mode blend_add, unshaded;
uniform float progress=0.0;
uniform float clock=0.0;
uniform vec4 body_color : source_color=vec4(0.06,0.5,1.0,1.0);
uniform vec4 tail_color : source_color=vec4(0.045,0.29,1.0,1.0);
uniform float opacity=1.0;

float hash(vec2 p) {
	p=fract(p*vec2(123.34,456.21));
	p+=dot(p,p+45.32);
	return fract(p.x*p.y);
}
float noise(vec2 p) {
	vec2 i=floor(p),f=fract(p);
	f=f*f*(3.0-2.0*f);
	return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+vec2(1,1)),f.x),f.y);
}
void fragment() {
	vec2 p=UV*2.0-1.0;
	float r=length(p);
	float t=clamp(progress,0.0,1.0);
	float n=noise(p*5.0+clock*0.4)*0.7+noise(p*11.0-clock*0.7)*0.3;
	float radius=0.06+0.75*pow(t,0.55);
	float edge=r-radius+(n-0.5)*0.09;
	float front=exp(-edge*edge/(0.0007+0.0025*t));
	float cloud=exp(-r*r/(0.018+0.23*t))*(0.45+0.55*n)*pow(1.0-t,2.5);
	float fade=pow(1.0-t,2.0);
	vec3 color=body_color.rgb*front*fade*(0.2+0.8*n);
	color+=tail_color.rgb*cloud*1.2;
	color*=opacity;
	COLOR=vec4(color,(1.0-smoothstep(0.87,1.0,r))*COLOR.a);
}
