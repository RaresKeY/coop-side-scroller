extends RefCounted
## Continuous streams keep emitted material independent of their launch sockets.
const MAX_PARTICLES := 256
const MAX_BOLTS := 128
const MAX_TRAIL := 128
const REGION := Rect2(-450,-650,1900,1800)

var mode := 18
var variant := 0
var released := false
var emitting := false
var time := 0.0
var next_emit := 0.0
var emitted := 0
var pulse := -1
var angle := 0.0
var angular_velocity := 0.0
var aim := Vector2.RIGHT
var particles: Array[Dictionary] = []
var residue: Array[Dictionary] = []
var targets: Array[Dictionary] = []
var rays: Array[Dictionary] = []

func start(c) -> void:
	mode=int(c.plan.cast_mode)
	variant=int(c.plan.family_variant)
	released=false
	emitting=false
	time=0.0
	next_emit=0.0
	emitted=0
	pulse=-1
	angle=0.0
	angular_velocity=0.0
	particles.clear()
	residue.clear()
	targets.clear()
	rays.clear()
	aim=c.origin.direction_to(c.landing)
	if aim.length_squared()<0.01: aim=Vector2.RIGHT
	_prepare_targets(c)

func _prepare_targets(c) -> void:
	targets.clear()
	if mode==18:
		targets.append({"position":c.landing,"radius":maxf(24,float(c.plan.field_radius)*0.7),"heat":0.0,"last_hit":-1.0})
	elif mode==20:
		var count := 1 if variant==2 else clampi(int(c.plan.projectile_count),1,12)
		for i in count:
			var fraction := float(i)/maxf(1,float(count-1))-0.5 if count>1 else 0.0
			var at: Vector2=c.landing+aim.orthogonal()*fraction*float(c.plan.field_radius)*1.6
			targets.append({"position":at,"radius":clampf(float(c.plan.field_radius)*0.115,10,24),"heat":0.0,"last_hit":-1.0})

func release(c) -> void:
	released=true
	emitting=true
	time=0.0
	next_emit=0.0
	aim=c.origin.direction_to(c.landing)
	if aim.length_squared()<0.01: aim=Vector2.RIGHT
	_prepare_targets(c)
	var spin := deg_to_rad(float(c.plan.sweep_rate))
	angular_velocity=spin
	if mode==20:
		var half_span := deg_to_rad(float(c.plan.fan_angle))*0.5
		angle=-half_span if spin>=0 else half_span
		if variant==2 or absf(spin)<0.0001: angle=0.0
		var count := 2 if variant==1 else 1
		for i in count:
			rays.append({"origin":c.origin,"end":c.origin,"on":false,"target":-1,"contact_at":-1.0,"side":1.0 if i==0 else -1.0})
	elif mode==25:
		c._event("spiral_turn",c.origin)
		_emit_spiral(c)
		next_emit=1.0/maxf(2,float(c.plan.emit_rate))

func step(c,dt: float) -> void:
	if not released: return
	time=maxf(0,float(c.elapsed)-float(c.release_time))
	for target in targets: target.heat=maxf(0,float(target.heat)-dt*2.2)
	match mode:
		18: _step_flame(c,dt)
		20: _step_beam(c,dt)
		25: _step_spiral(c,dt)
	_step_residue(dt)

func _pulse_open(c,at: float) -> bool:
	var duration := maxf(0.15,float(c.plan.emit_duration))
	var cycles := clampi(int(c.plan.pulse_count),1,6)
	var progress := at/duration*cycles
	var current := mini(cycles-1,int(floor(progress)))
	var open: bool=progress-floorf(progress)<0.42
	if open and current!=pulse:
		pulse=current
		c._event("flame_pulse" if mode==18 else "beam_pulse",c.origin,current)
	return open

func _step_flame(c,dt: float) -> void:
	var duration := float(c.plan.emit_duration)
	emitting=time<duration
	var attempts := 0
	while next_emit<=time and next_emit<duration and attempts<8:
		if variant!=2 or _pulse_open(c,next_emit): _emit_flame(c)
		next_emit+=1.0/maxf(2,float(c.plan.emit_rate))
		attempts+=1
	for i in range(particles.size()-1,-1,-1):
		var particle: Dictionary=particles[i]
		particle.age+=dt
		particle.previous=particle.position
		var turbulence := sin(float(particle.age)*7.5+float(particle.noise))*float(c.plan.drift)*55
		var lift := 48.0 if variant==1 else 22.0
		var drag := 0.13 if variant==1 else 0.07
		var force: Vector2=Vector2(float(c.plan.wind)*0.6,-lift)+aim.orthogonal()*turbulence-particle.velocity*drag
		particle.velocity+=force*dt
		particle.position+=particle.velocity*dt
		# The lab's receiving plate spans the cone; contact clips the actual segment.
		var before := (Vector2(particle.previous)-Vector2(c.landing)).dot(aim)
		var after := (Vector2(particle.position)-Vector2(c.landing)).dot(aim)
		var contacted := false
		if before<=0 and after>=0:
			var fraction := clampf(-before/maxf(0.0001,after-before),0,1)
			var at: Vector2=Vector2(particle.previous).lerp(particle.position,fraction)
			if absf((at-Vector2(c.landing)).dot(aim.orthogonal()))<=float(targets[0].radius):
				contacted=true
				targets[0].heat=1.0
				if time-float(targets[0].last_hit)>=0.18:
					targets[0].last_hit=time
					c.hit(at,int(particle.slot),false)
					c._event("jet_contact",at,int(particle.slot))
		if contacted or particle.age>=particle.life or not REGION.has_point(particle.position): particles.remove_at(i)

func _emit_flame(c) -> void:
	if particles.size()>=MAX_PARTICLES: return
	var spread := deg_to_rad(float(c.plan.fan_angle))*0.5
	var direction: Vector2=aim.rotated(c.rng.randf_range(-spread,spread))
	var speed: float=float(c.plan.speed)*c.rng.randf_range(0.86,1.12)
	var size: float=c.rng.randf_range(3.6,6.5)*(1.65 if variant==1 else 1.0)
	particles.append({"position":c.origin,"previous":c.origin,"velocity":direction*speed,"age":0.0,
		"life":float(c.plan.attack_life),"size":size,"slot":emitted,"noise":c.rng.randf()*TAU})
	c._event("flame_emit",c.origin,emitted)
	emitted+=1

func _step_beam(c,dt: float) -> void:
	emitting=time<float(c.plan.emit_duration)
	var open := emitting
	if variant==2 and emitting: open=_pulse_open(c,time)
	if emitting and variant!=2:
		var half_span := deg_to_rad(float(c.plan.fan_angle))*0.5
		angle+=angular_velocity*dt
		if half_span>0.0001 and absf(angle)>half_span:
			angle=clampf(angle,-half_span,half_span)
			angular_velocity=-angular_velocity
			c._event("beam_turn",c.origin)
		elif half_span<=0.0001: angle=0.0
	for ray in rays:
		ray.on=open
		if not open:
			ray.target=-1
			continue
		var side := float(ray.side)
		var at: Vector2=c.origin+aim.orthogonal()*side*(13.0 if variant==1 else 0.0)
		var direction := aim.rotated(angle*side)
		var length := clampf(Vector2(c.origin).distance_to(c.landing)+180,180,1200)
		var nearest := length
		var found := -1
		for i in targets.size():
			var target: Dictionary=targets[i]
			var relative: Vector2=target.position-at
			var forward := relative.dot(direction)
			var perpendicular := relative.length_squared()-forward*forward
			var radius := float(target.radius)
			if forward<0 or perpendicular>radius*radius: continue
			var distance := maxf(0,forward-sqrt(maxf(0,radius*radius-perpendicular)))
			if distance<nearest:
				nearest=distance
				found=i
		ray.origin=at
		ray.end=at+direction*nearest
		if found>=0:
			targets[found].heat=1.0
			if found!=int(ray.target) or time-float(ray.contact_at)>=0.22:
				ray.contact_at=time
				c.hit(ray.end,found,false)
				c._event("beam_contact",ray.end,found)
				_emit_sparks(c,ray.end,-direction,found,8)
		ray.target=found
	_step_sparks(c,dt)

func _emit_sparks(c,at: Vector2,normal: Vector2,slot: int,count: int) -> void:
	for i in count:
		if particles.size()>=MAX_PARTICLES: return
		var velocity: Vector2=normal.rotated(c.rng.randf_range(-1.3,1.3))*c.rng.randf_range(60,210)
		particles.append({"position":at,"previous":at,"velocity":velocity,"age":0.0,
			"life":minf(1.2,float(c.plan.lifetime)),"size":c.rng.randf_range(1.8,3.2),"slot":slot})

func _step_sparks(c,dt: float) -> void:
	for i in range(particles.size()-1,-1,-1):
		var particle: Dictionary=particles[i]
		particle.age+=dt
		particle.previous=particle.position
		particle.velocity+=(Vector2(float(c.plan.wind)*0.25,105)-particle.velocity*1.0)*dt
		particle.position+=particle.velocity*dt
		if particle.age>=particle.life or not REGION.has_point(particle.position): particles.remove_at(i)

func _step_spiral(c,dt: float) -> void:
	emitting=time<float(c.plan.emit_duration)
	var previous_angle := angle
	angle+=angular_velocity*dt
	if int(floor(absf(angle)/TAU))>int(floor(absf(previous_angle)/TAU)): c._event("spiral_turn",c.origin)
	var attempts := 0
	while next_emit<=time and next_emit<float(c.plan.emit_duration) and attempts<8:
		_emit_spiral(c)
		next_emit+=1.0/maxf(2,float(c.plan.emit_rate))
		attempts+=1
	for i in range(particles.size()-1,-1,-1):
		var particle: Dictionary=particles[i]
		particle.age+=dt
		particle.previous=particle.position
		var force := Vector2(float(c.plan.wind)*0.2,0)
		if variant==2 and float(particle.age)>=float(c.plan.initial_time):
			if not particle.locked:
				particle.locked=true
				c._event("seeker_lock",particle.position,int(particle.slot))
			var desired: Vector2=Vector2(particle.position).direction_to(c.host.target)*float(c.plan.speed)
			force+=(desired-Vector2(particle.velocity))*5.0
			force=force.limit_length(float(c.plan.steering))
		particle.velocity+=force*dt
		if variant==2: particle.velocity=Vector2(particle.velocity).limit_length(float(c.plan.speed)*1.15)
		particle.position+=particle.velocity*dt
		particle.trail_due+=dt
		if float(particle.trail_due)>=0.07:
			particle.trail_due=fmod(float(particle.trail_due),0.07)
			_emit_trail(c,particle)
		var nearest := Geometry2D.get_closest_point_to_segment(c.host.target,particle.previous,particle.position)
		if nearest.distance_to(c.host.target)<18:
			c.hit(nearest,int(particle.slot),false)
			c._event("spiral_contact",nearest,int(particle.slot))
			particles.remove_at(i)
		elif particle.age>=particle.life or not REGION.has_point(particle.position): particles.remove_at(i)

func _emit_spiral(c) -> void:
	var count := 2 if variant==1 else 1
	for i in count:
		if particles.size()>=MAX_BOLTS: return
		var side := 1.0 if i==0 else -1.0
		var direction := aim.rotated(angle*side)
		var at: Vector2=c.origin+aim.orthogonal()*side*(9.0 if variant==1 else 0.0)
		particles.append({"position":at,"previous":at,"velocity":direction*float(c.plan.speed),"age":0.0,
			"life":float(c.plan.attack_life),"size":3.1,"slot":emitted,"locked":false,"trail_due":0.0})
		c._event("spiral_emit",at,emitted)
		emitted+=1

func _emit_trail(c,particle: Dictionary) -> void:
	if residue.size()>=MAX_TRAIL: residue.pop_front()
	var normal := Vector2(particle.velocity).normalized().orthogonal()
	var velocity: Vector2=Vector2(particle.velocity)*0.08+normal*c.rng.randf_range(-15,15)
	residue.append({"position":particle.position,"previous":particle.position,"velocity":velocity,
		"age":0.0,"life":minf(0.65,float(c.plan.lifetime)),"size":2.0,"slot":int(particle.slot)})

func _step_residue(dt: float) -> void:
	for i in range(residue.size()-1,-1,-1):
		var particle: Dictionary=residue[i]
		particle.age+=dt
		particle.previous=particle.position
		particle.velocity*=exp(-dt*1.1)
		particle.position+=particle.velocity*dt
		if particle.age>=particle.life: residue.remove_at(i)

func active() -> bool:
	return emitting

func settled() -> bool:
	return not emitting and particles.is_empty() and residue.is_empty()

func live_count() -> int:
	return particles.size() if mode in [18,25] else 0

func material_count() -> int:
	var count := particles.size()+residue.size()
	for ray in rays:
		if ray.on: count+=2
	return count

func draw(c) -> void:
	if int(c.phase)==4: return
	_draw_receivers(c)
	if mode==20:
		for ray in rays:
			if not ray.on: continue
			var width := float(c.settings.size)*(5.0 if variant==2 else 3.5)
			c.draw_line(ray.origin,ray.end,c._tint("halo_color",0.13),width*3.5,true)
			c.draw_line(ray.origin,ray.end,c._tint("body_color",0.84),width,true)
			c.draw_line(ray.origin,ray.end,c._tint("hot_color",1.0),maxf(0.9,width*0.28),true)
			c._ellipse(ray.origin,width*2.2,1.0,c._tint("body_color",0.55),1.5)
			if int(ray.target)>=0: c._ellipse(ray.end,width*2.8,1.0,c._tint("hot_color",0.7),2.0)
	elif mode==25:
		if emitting or int(c.phase)==0:
			c._ellipse(c.origin,19,1.0,c._tint("body_color",0.45),1.4)
			for side in ([1.0,-1.0] if variant==1 else [1.0]):
				var direction := aim.rotated(angle*float(side))
				c.draw_line(c.origin,Vector2(c.origin)+direction*25,c._tint("hot_color",0.85),2.5,true)
	elif mode==18 and (emitting or int(c.phase)==0):
		var normal := aim.orthogonal()
		var nozzle := PackedVector2Array([Vector2(c.origin)-aim*11-normal*6,Vector2(c.origin)+aim*6-normal*3,Vector2(c.origin)+aim*6+normal*3,Vector2(c.origin)-aim*11+normal*6])
		c.draw_colored_polygon(nozzle,c._tint("body_color",0.75))
		c.draw_line(Vector2(c.origin)-normal*5,Vector2(c.origin)+normal*5,c._tint("hot_color",0.9),2,true)
	c.draw_material(residue)
	c.draw_material(particles)
	if mode==25:
		for particle in particles:
			var direction := Vector2(particle.velocity).normalized()
			c.draw_line(Vector2(particle.position)-direction*6,Vector2(particle.position)+direction*2,c._tint("hot_color",0.9),maxf(1.0,float(c.settings.size)*1.3),true)

func _draw_receivers(c) -> void:
	for target in targets:
		var at: Vector2=target.position
		var heat := float(target.heat)
		var radius := float(target.radius)
		if mode==18:
			var normal := aim.orthogonal()
			c.draw_line(at-normal*radius,at+normal*radius,c._tint("tail_color",0.42),6,true)
			c.draw_line(at-normal*radius,at+normal*radius,c._tint("body_color",0.35+heat*0.5),1.6,true)
			for fraction in [-1.0,1.0]:
				var cap: Vector2=at+normal*radius*float(fraction)
				c.draw_line(cap-aim*8,cap+aim*8,c._tint("body_color",0.55),2,true)
		else:
			c._ellipse(at,radius,1.0,c._tint("tail_color",0.6),3)
			c._ellipse(at,radius*0.72,1.0,c._tint("body_color",0.4+heat*0.5),1.5)
			if heat>0: c._ellipse(at,radius+4,1.0,c._tint("hot_color",heat*0.65),1.4)

func state() -> Dictionary:
	return {"mode":mode,"variant":variant,"released":released,"emitting":emitting,"time":time,
		"next_emit":next_emit,"emitted":emitted,"pulse":pulse,"angle":angle,"angular_velocity":angular_velocity,
		"aim":aim,"particles":particles.duplicate(true),"residue":residue.duplicate(true),
		"targets":targets.duplicate(true),"rays":rays.duplicate(true)}

func valid(_c) -> bool:
	if particles.size()+residue.size()>MAX_PARTICLES or targets.size()>12 or rays.size()>2: return false
	if mode==25 and (particles.size()>MAX_BOLTS or residue.size()>MAX_TRAIL): return false
	if not is_finite(time) or not is_finite(next_emit) or not is_finite(angle) or not is_finite(angular_velocity): return false
	for collection in [particles,residue]:
		for particle in collection:
			if not Vector2(particle.position).is_finite() or not Vector2(particle.velocity).is_finite(): return false
			if not is_finite(float(particle.age)) or float(particle.age)<0 or float(particle.life)<=0: return false
	for target in targets:
		if not Vector2(target.position).is_finite() or not is_finite(float(target.heat)): return false
	for ray in rays:
		if not Vector2(ray.origin).is_finite() or not Vector2(ray.end).is_finite(): return false
	return true
