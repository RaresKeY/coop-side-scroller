extends Node2D
## Port of ghost-cast aa2ab5e; configurable independent, core-origin material.
const Recipes = preload("res://src/weapons/recipes.gd")
var settings := Recipes.defaults()

const LANES := 8
const LIMIT := 3072
var sample_limit := LIMIT
var emission_serial := 0
var motif_bucket := -1
var particles: Array[Dictionary]=[]
var lifetime := 0.85
var clock := 0.0
var emission_time := 0.0
var distance := 0.0
var run_id := 0
var was_moving := false
var last_end := Vector2.ZERO
var heading := Vector2.LEFT
var noise := FastNoiseLite.new()

func _ready() -> void:
	noise.seed=56137
	noise.noise_type=FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency=0.022
	var shader_material := ShaderMaterial.new()
	shader_material.shader=preload("res://shaders/weapons/spectral_flow.gdshader")
	material=shader_material
	clear()

func clear() -> void:
	particles.clear()
	clock=0
	emission_time=0
	emission_serial=0
	motif_bucket=-1
	distance=0
	run_id=0
	was_moving=false
	last_end=Vector2.ZERO
	heading=Vector2.LEFT
	queue_redraw()

func advance(dt: float) -> void:
	clock+=dt
	for i in range(particles.size()-1,-1,-1):
		var p: Dictionary=particles[i]
		p.age+=dt
		p.position+=p.velocity*dt
		# A smooth divergence-free field bends actual velocities, never rendered vertices.
		var x: float=p.position.x+clock*13
		var y: float=p.position.y-clock*9
		var flow := Vector2(noise.get_noise_2d(x,y+1)-noise.get_noise_2d(x,y-1),noise.get_noise_2d(x-1,y)-noise.get_noise_2d(x+1,y))*1200*float(settings.curl)
		if not p.moving:
			flow+=(p.origin-p.position)*12
		p.velocity+=(flow+Vector2(settings.wind,-settings.lift))*dt
		p.velocity*=exp(-dt*float(settings.drag))
		if p.age>=minf(p.life,lifetime) or clock>=p.get("retire_at",INF): particles.remove_at(i)
	queue_redraw()

func release_charge() -> void:
	# The departing core carries the light; spent charge dissipates at its old origin.
	for p in particles:
		if not p.moving: p.retire_at=clock+0.12

func emit_between(start: Vector2,finish: Vector2,dt: float,size: float,strength: float) -> void:
	if dt<=0: return
	var movement := (finish-start)/dt
	var speed := movement.length()
	var moving := speed>1
	if moving: heading=movement.normalized()
	if moving!=was_moving or last_end.distance_to(start)>70:
		run_id+=1
	was_moving=moving
	last_end=finish
	var side := heading.orthogonal()
	var length := start.distance_to(finish)
	emission_time+=dt
	var interval: float=1.0/float(settings.emission)
	while emission_time>=interval:
		emission_time-=interval
		var fraction := clampf(1-emission_time/dt,0,1)
		var center := start.lerp(finish,fraction)
		var birth := clock-emission_time
		var bucket := int(floor(birth*float(settings.motif_rate)))
		var motif := bucket!=motif_bucket
		motif_bucket=bucket
		for lane in int(settings.lanes):
			var jitter := _random(emission_serial*LANES+lane)
			var variation := _random(emission_serial*LANES+lane+9821)
			var phase := birth*2.4+lane*TAU/float(settings.lanes)+noise.get_noise_2d(birth*80,lane*151)*3
			var drift: Vector2
			if moving:
				drift=-heading*(18+minf(speed,1000)*0.1)+side*(sin(phase)*65+noise.get_noise_2d(birth*160,lane*173)*40)*size*float(settings.spread)
			else:
				var radial := Vector2.from_angle(phase)
				drift=(radial*(12+strength*24)+radial.orthogonal()*18)*size*float(settings.spread)
			if int(settings.kind)==1 and moving:
				# Independent ejections break the old comb of synchronized, long streaks.
				drift=-heading*(25+jitter*105)+side*(variation*2-1)*65*size*float(settings.spread)
			var life := lifetime*(0.6+variation*0.4) if int(settings.kind)==1 else lifetime
			if particles.size()>=sample_limit: particles.pop_front()
			particles.append({"position":center,"origin":center,"velocity":drift,
				"age":emission_time,"life":life,"size":size,"lane":lane,"run":run_id,
				"jitter":jitter,"variation":variation,"facing":heading.angle(),"motif":motif,
				"distance":distance+length*fraction,"birth":birth,"strength":strength,"moving":moving})
		emission_serial+=1
	distance+=length
	queue_redraw()

func _draw() -> void:
	if int(settings.kind) in [1,4,5]:
		_draw_deposits()
		return
	if particles.size()<2: return
	var lanes: Array[Array]=[]
	for i in LANES: lanes.append([])
	for p in particles: lanes[p.lane].append(p)
	var points := PackedVector2Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	# Independent rounded segments cannot fold into spikes; the shader weights joins.
	for layer in 2:
		for lane in lanes:
			for i in range(lane.size()-1):
				var p: Dictionary=lane[i]
				var next: Dictionary=lane[i+1]
				if p.run!=next.run: continue
				var delta: Vector2=next.position-p.position
				var length := delta.length()
				if length<0.05 or length>65: continue
				var age: float=clampf(p.age/minf(p.life,lifetime),0,1)
				var spread: float=lerpf(0.4,1.0,smoothstep(0,0.09,p.age))
				var radius: float=(15.0 if layer==0 else 4.2)*p.size*spread*float(settings.width)*pow(1-age,float(settings.taper))
				if int(settings.kind)==3: radius*=2.2
				if radius<0.2: continue
				var fade: float=pow(1-age,float(settings.fade))*p.strength*float(settings.opacity)
				if p.has("retire_at"): fade*=smoothstep(0,0.12,p.retire_at-clock)
				var opacity: float=fade*(0.085*float(settings.halo) if layer==0 else 0.48)
				var along := delta/length
				var side := along.orthogonal()
				var center: Vector2=(next.position+p.position)*0.5
				var half_length := length*0.5
				var k := points.size()
				for corner in [Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1)]:
					points.append(center+along*corner.x*(half_length+radius)+side*corner.y*radius)
					uvs.append(Vector2(corner.x*(half_length/radius+1),corner.y))
					# R holds half-length/radius; G selects the blue halo or cyan body.
					colors.append(Color(half_length/radius,float(layer),age+float(p.lane)*2.0,opacity))
				indices.append_array(PackedInt32Array([k,k+1,k+2,k,k+2,k+3]))
	if not indices.is_empty(): RenderingServer.canvas_item_add_triangle_array(get_canvas_item(),indices,points,colors,uvs)

func configure(p: Dictionary) -> void:
	settings=p.duplicate()
	lifetime=p.lifetime
	noise.seed=int(p.seed)
	for key in Recipes.COLORS:
		material.set_shader_parameter(key,Color(p[key]))
	for key in ["color_mode","color_mix","cycle_speed","hue_spread","gradient_bias","saturation","contrast","exposure","flicker","kind","ring_width","tail_twist"]:
		material.set_shader_parameter(key,p[key])
	queue_redraw()

func _process(_delta: float) -> void:
	material.set_shader_parameter("clock",clock)

func _random(index: int) -> float:
	return fposmod(sin(float(index)*12.9898+float(settings.seed)*0.013)*43758.5453,1.0)

func _draw_deposits() -> void:
	# Each quad follows its own emitted material, including after impact or turns.
	var points := PackedVector2Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for p in particles:
		var kind := int(settings.kind)
		if kind in [4,5] and not p.motif: continue
		if kind==5 and p.lane!=0: continue
		if kind==1 and p.jitter>0.78: continue
		var age: float=clampf(p.age/minf(p.life,lifetime),0,1)
		var along: Vector2=p.velocity.normalized()
		if along.is_zero_approx(): along=Vector2.LEFT
		var radius: float=maxf(0.3,(0.4+p.jitter*0.9)*p.size*float(settings.width)*pow(1-age,float(settings.taper)))
		var length: float=minf(10,(0.35+p.velocity.length()*0.012)*float(settings.spark_length))*(0.5+0.5*p.variation)*(1-age*0.6)
		var opacity: float=pow(1-age,float(settings.fade))*p.strength*float(settings.opacity)
		if p.has("retire_at"): opacity*=smoothstep(0,0.12,p.retire_at-clock)
		if kind==4:
			radius=(9+age*32*float(settings.tail_expansion))*p.size*float(settings.width)*(0.7+p.jitter*0.6)
			along=Vector2.from_angle(p.facing+p.jitter*TAU+clock*float(settings.tail_twist)*TAU)
			opacity*=0.32/maxf(1,float(settings.lanes)*0.4)
		elif kind==5:
			radius=(3+age*26*float(settings.tail_expansion))*p.size*float(settings.width)
			along=Vector2.from_angle(p.facing)
			opacity*=0.75
		for layer in (2 if kind==1 else 1):
			var rr: float=radius*(3.2 if kind==1 and layer==0 else 1.0)
			var alpha: float=opacity*(0.2*float(settings.halo) if kind==1 and layer==0 else 0.85)
			var k := points.size()
			for corner in [Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1)]:
				if kind==1:
					points.append(p.position+along*corner.x*(length+rr)+along.orthogonal()*corner.y*rr)
					uvs.append(Vector2(corner.x*(length/rr+1),corner.y))
					colors.append(Color(length/rr,float(layer),age+float(p.lane)*2,alpha))
				else:
					points.append(p.position+along*corner.x*rr*(0.4 if kind==5 else 1.0)+along.orthogonal()*corner.y*rr)
					uvs.append(corner)
					colors.append(Color(p.jitter,1,age+float(p.lane)*2,alpha))
			indices.append_array(PackedInt32Array([k,k+1,k+2,k,k+2,k+3]))
	if not indices.is_empty(): RenderingServer.canvas_item_add_triangle_array(get_canvas_item(),indices,points,colors,uvs)
