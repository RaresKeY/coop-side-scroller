extends RefCounted
## Sampled lab conductors, force-driven orbiters and swept wall reflections.
const WALLS := Rect2(35,45,930,590)
const MAX_TARGETS := 8
const MAX_CHANNELS := 48
const MAX_PARTICLES := 256
var mode := 21
var variant := 0
var targets: Array[Dictionary]=[]
var jobs: Array[Dictionary]=[]
var fronts: Array[Dictionary]=[]
var channels: Array[Dictionary]=[]
var particles: Array[Dictionary]=[]
var reservations: Array=[]
var deadline := 0.0
var orbit_radius := 90.0

func start(c) -> void:
	mode=int(c.plan.cast_mode)
	variant=int(c.plan.family_variant)
	targets.clear()
	jobs.clear()
	fronts.clear()
	channels.clear()
	particles.clear()
	reservations.clear()
	deadline=0
	orbit_radius=float(c.plan.field_radius)
	if mode==21:
		var count := clampi(int(c.plan.chain_hops),1,MAX_TARGETS)
		for i in count:
			var at: Vector2=c.landing
			if i>0:
				var angle := -PI*0.5+float(i-1)*TAU/maxi(1,count-1)
				at+=Vector2.from_angle(angle)*float(c.plan.field_radius)*(0.72 if i%2==0 else 1.0)
			at=at.clamp(Vector2(55,65),Vector2(945,615))
			targets.append({"position":at,"flash":0.0,"contacts":0})
	elif mode==24:
		c.origin=c.origin.clamp(WALLS.position+Vector2(17,17),WALLS.end-Vector2(17,17))

func release(c) -> void:
	deadline=float(c.release_time)+float(c.plan.attack_life)+float(c.plan.emit_duration)
	if mode==21:
		var pulses := int(c.plan.pulse_count) if variant==2 else 1
		for pulse in pulses:
			reservations.append([])
			var due := float(c.elapsed)+float(pulse)*float(c.plan.emit_duration)/maxi(1,pulses-1)
			_queue_link(c,c.origin,0,pulse,1.0,0,due)
	elif mode==23:
		var count := int(c.plan.projectile_count)
		for i in count:
			var radial := Vector2.from_angle(float(i)*TAU/maxi(1,count)-PI*0.5)
			var spin := -1.0 if variant==1 and i%2==1 else 1.0
			var speed := _orbit_speed(c)
			var body: Dictionary=c.spawn_body(c.origin+radial*orbit_radius,radial.orthogonal()*speed*spin,"sentry",i)
			if body.is_empty(): continue
			body.orbit_center=c.origin
			body.orbit_spin=spin
			body.launched=false
			body.launch_at=float(c.elapsed)+float(c.plan.arm_delay)+(0.0 if variant==2 else i*float(c.plan.release_interval))
			body.end=c.landing
			c._event("orbit",body.position,body.id)
	elif mode==24:
		var count := int(c.plan.projectile_count)
		var aim: Vector2=c.origin.direction_to(c.landing)
		if aim.length_squared()<0.01: aim=Vector2.RIGHT
		for i in count:
			var fraction := float(i)/maxi(1,count-1)-0.5 if count>1 else 0.0
			var velocity := aim.rotated(fraction*deg_to_rad(float(c.plan.fan_angle)))*float(c.plan.speed)
			if variant==1:
				velocity.y-=float(c.plan.speed)*0.6
				velocity=velocity.limit_length(float(c.plan.speed))
			var body: Dictionary=c.spawn_body(c.origin,velocity,"ricochet",i)
			if body.is_empty(): continue
			body.radius=14.0 if variant==1 else 6.0
			body.contacts=0
			body.initial_energy=velocity.length_squared()
			body.last_energy=velocity.length_squared()
			body.last_rebound_energy=velocity.length_squared()

func step(c,dt: float) -> void:
	for target in targets: target.flash=maxf(0,float(target.flash)-dt*2.5)
	for i in range(channels.size()-1,-1,-1):
		channels[i].age+=dt
		if float(channels[i].age)>=float(channels[i].life): channels.remove_at(i)
	if mode==21: _step_chain(c,dt)
	elif mode==23: _step_sentries(c,dt)
	elif mode==24: _step_ricochets(c,dt)
	_step_particles(dt)

func _queue_link(c,from: Vector2,target: int,pulse: int,energy: float,depth: int,due: float) -> void:
	if target<0 or target>=targets.size() or jobs.size()>=MAX_CHANNELS or due>deadline: return
	if target in reservations[pulse]: return
	reservations[pulse].append(target)
	jobs.append({"from":from,"target":target,"pulse":pulse,"energy":energy,"depth":depth,"due":due})

func _step_chain(c,dt: float) -> void:
	# The release window is finite even when relay delay is longer than the cast.
	if float(c.elapsed)>deadline and not jobs.is_empty():
		jobs.clear()
		c._event("chain_exhausted",c.landing)
	var dispatched := 0
	for i in range(jobs.size()-1,-1,-1):
		if dispatched>=12 or fronts.size()>=12: break
		var job: Dictionary=jobs[i]
		if float(job.due)>float(c.elapsed): continue
		jobs.remove_at(i)
		var start_at: Vector2=job.from
		var end_at: Vector2=targets[int(job.target)].position
		var distance := start_at.distance_to(end_at)
		var pieces := clampi(int(ceil(distance/18.0)),2,48)
		var axis := start_at.direction_to(end_at).orthogonal()
		var points: Array=[]
		for point in range(pieces+1):
			var f := float(point)/pieces
			var wobble: float=c.rng.randf_range(-9,9)*sin(PI*f)
			points.append(start_at.lerp(end_at,f)+axis*wobble)
		job.points=points
		job.distance=maxf(1,distance)
		job.travel=0.0
		fronts.append(job)
		c._event("chain_link",start_at,int(job.target))
		dispatched+=1
	for i in range(fronts.size()-1,-1,-1):
		var front: Dictionary=fronts[i]
		front.travel+=maxf(900,float(c.plan.speed)*3.0)*dt
		if float(front.travel)<float(front.distance): continue
		fronts.remove_at(i)
		var index := int(front.target)
		var at: Vector2=targets[index].position
		targets[index].flash=1.0
		targets[index].contacts+=1
		c.hit(at,index)
		c._event("chain_contact",at,index)
		if channels.size()>=MAX_CHANNELS: channels.pop_front()
		channels.append({"points":front.points,"age":0.0,"life":minf(0.65,float(c.plan.impact_life)),"energy":front.energy})
		var pulse := int(front.pulse)
		var branches := 2 if variant==1 else 1
		for branch in branches:
			var next := _nearest_free(at,pulse)
			if next<0: break
			var delay := float(c.plan.arm_delay) if variant==2 else float(c.plan.release_interval)
			var energy := float(front.energy)*(0.7 if variant==1 else 0.82)
			_queue_link(c,at,next,pulse,energy,int(front.depth)+1,float(c.elapsed)+delay)

func _nearest_free(at: Vector2,pulse: int) -> int:
	var best := -1
	var distance := INF
	for i in targets.size():
		if i in reservations[pulse]: continue
		var candidate: float=at.distance_squared_to(targets[i].position)
		if candidate<distance:
			best=i
			distance=candidate
	return best

func _orbit_speed(c) -> float:
	return minf(float(c.plan.speed)*0.48,sqrt(float(c.plan.steering)*orbit_radius*0.45))

func _step_sentries(c,dt: float) -> void:
	for body in c.bodies:
		if not bool(body.alive) or body.role!="sentry": continue
		var previous: Vector2=body.position
		if not bool(body.launched) and float(c.elapsed)>=float(body.launch_at):
			body.launched=true
			c._event("sentry_launch",body.position,body.id)
		var force := Vector2.ZERO
		if not bool(body.launched):
			var radial: Vector2=body.position-body.orbit_center
			var distance := maxf(0.01,radial.length())
			var normal := radial/distance
			var tangent := normal.orthogonal()*float(body.orbit_spin)
			var velocity: Vector2=body.velocity
			var speed := _orbit_speed(c)
			var radial_force := -(distance-orbit_radius)*38-velocity.dot(normal)*11-speed*speed/maxf(10,orbit_radius)
			force=normal*radial_force+tangent*(speed-velocity.dot(tangent))*7
			force=force.limit_length(float(c.plan.steering)*2)
		else:
			var desired: Vector2=body.position.direction_to(body.end)*float(c.plan.speed)
			force=(desired-body.velocity)*6
			force=force.limit_length(float(c.plan.steering))
		body.velocity+=force*dt
		body.velocity=body.velocity.limit_length(float(c.plan.speed)*1.1)
		body.position+=body.velocity*dt
		if bool(body.launched):
			var nearest := Geometry2D.get_closest_point_to_segment(body.end,previous,body.position)
			if nearest.distance_to(body.end)<=15:
				c._event("sentry_contact",body.end,body.id)
				c.retire_body(body,body.end,true)

func _step_ricochets(c,dt: float) -> void:
	for body in c.bodies:
		if not bool(body.alive) or body.role!="ricochet": continue
		if variant==1: body.velocity+=Vector2(float(c.plan.wind)*0.35,540)*dt
		var remaining := dt
		for crossing in 4:
			if remaining<=0 or not bool(body.alive): break
			var at: Vector2=body.position
			var velocity: Vector2=body.velocity
			var step_end := at+velocity*remaining
			var collision := _wall_contact(at,step_end,float(body.radius))
			if collision.is_empty():
				body.position=step_end
				break
			var fraction := float(collision.fraction)
			var normal: Vector2=collision.normal
			body.position=at.lerp(step_end,fraction)
			var contact: Vector2=body.position-normal*float(body.radius)
			body.contacts+=1
			body.last_energy=velocity.length_squared()
			body.velocity=velocity.bounce(normal)*float(c.plan.restitution)
			body.last_rebound_energy=body.velocity.length_squared()
			c.hit(contact,body.slot)
			c._event("ricochet",contact,body.id)
			if variant==2: _shed_chips(c,body.position,normal,body.velocity,int(body.slot))
			if int(body.contacts)>=int(c.plan.bounce_count) or body.velocity.length_squared()<35*35:
				c.retire_body(body,body.position)
				break
			# Keep the next sweep on the interior side of the exact contact plane.
			body.position+=normal*0.001
			remaining*=1-fraction

func _wall_contact(from: Vector2,to: Vector2,radius: float) -> Dictionary:
	var inner := WALLS.grow(-radius)
	var delta := to-from
	var fraction := 2.0
	var normal := Vector2.ZERO
	if delta.x<0 and to.x<inner.position.x:
		fraction=(inner.position.x-from.x)/delta.x
		normal=Vector2.RIGHT
	elif delta.x>0 and to.x>inner.end.x:
		fraction=(inner.end.x-from.x)/delta.x
		normal=Vector2.LEFT
	if delta.y<0 and to.y<inner.position.y:
		var next := (inner.position.y-from.y)/delta.y
		if next<fraction:
			fraction=next
			normal=Vector2.DOWN
	elif delta.y>0 and to.y>inner.end.y:
		var next := (inner.end.y-from.y)/delta.y
		if next<fraction:
			fraction=next
			normal=Vector2.UP
	if fraction>1: return {}
	return {"fraction":clampf(fraction,0,1),"normal":normal}

func _shed_chips(c,at: Vector2,normal: Vector2,velocity: Vector2,slot: int) -> void:
	for i in 8:
		if particles.size()>=MAX_PARTICLES: particles.pop_front()
		var direction := normal.rotated(c.rng.randf_range(-1.1,1.1))
		particles.append({"position":at,"previous":at,"velocity":direction*c.rng.randf_range(80,220)+velocity*0.22,"age":0.0,"life":c.rng.randf_range(0.5,1.1),"size":c.rng.randf_range(2,4),"slot":slot,"contacts":0})

func _step_particles(dt: float) -> void:
	for i in range(particles.size()-1,-1,-1):
		var particle: Dictionary=particles[i]
		particle.age+=dt
		if float(particle.age)>=float(particle.life):
			particles.remove_at(i)
			continue
		particle.previous=particle.position
		particle.velocity+=Vector2(0,170)*dt
		particle.position+=particle.velocity*dt
		var collision := _wall_contact(particle.previous,particle.position,float(particle.size))
		if not collision.is_empty():
			var normal: Vector2=collision.normal
			particle.position=particle.previous.lerp(particle.position,float(collision.fraction))+normal*0.01
			particle.velocity=particle.velocity.bounce(normal)*0.4
			particle.contacts+=1
			if int(particle.contacts)>2: particle.life=minf(float(particle.life),float(particle.age)+0.08)

func active() -> bool:
	return not jobs.is_empty() or not fronts.is_empty()

func settled() -> bool:
	if not jobs.is_empty() or not fronts.is_empty() or not channels.is_empty() or not particles.is_empty(): return false
	for target in targets:
		if float(target.flash)>0: return false
	return true

func live_count() -> int:
	return fronts.size()+particles.size()

func material_count() -> int:
	var total := particles.size()
	for channel in channels: total+=channel.points.size()
	for front in fronts: total+=front.points.size()
	return total

func draw(c) -> void:
	if mode==21:
		for target in targets:
			var at: Vector2=target.position
			var flash := float(target.flash)
			c._ellipse(at,11,1,c._tint("body_color",0.36+flash*0.64),1.5)
			c._ellipse(at,4+flash*5,1,c._tint("hot_color",0.4+flash*0.6),2)
			c.draw_line(at+Vector2(-4,0),at+Vector2(4,0),c._tint("hot_color",0.6),1,true)
		for channel in channels:
			var fade := (1-float(channel.age)/float(channel.life))*float(channel.energy)
			c._draw_channel(channel.points,[],fade)
		for front in fronts:
			var visible := _visible_channel(front)
			c._draw_channel(visible,[],float(front.energy))
			if not visible.is_empty(): c._ellipse(visible.back(),5,1,c._tint("hot_color",float(front.energy)),2)
	elif mode==23:
		var orbiting := false
		for body in c.bodies:
			if not bool(body.alive) or body.role!="sentry": continue
			if not bool(body.launched): orbiting=true
			var forward: Vector2=body.velocity.normalized()
			if forward.length_squared()<0.01: forward=Vector2.RIGHT
			var side := forward.orthogonal()
			var at: Vector2=body.position
			c.draw_polyline(PackedVector2Array([at-forward*9-side*6,at+forward*12,at-forward*9+side*6]),c._tint("hot_color",0.8),1.5,true)
		if orbiting or int(c.phase)==0:
			c._ellipse(c.origin,orbit_radius,1,c._tint("body_color",0.16),1)
	elif mode==24:
		var corners := PackedVector2Array([WALLS.position,Vector2(WALLS.end.x,WALLS.position.y),WALLS.end,Vector2(WALLS.position.x,WALLS.end.y),WALLS.position])
		c.draw_polyline(corners,Color(0.4,0.5,0.6,0.3),2,true)
		for corner in [WALLS.position,Vector2(WALLS.end.x,WALLS.position.y),WALLS.end,Vector2(WALLS.position.x,WALLS.end.y)]:
			c._ellipse(corner,4,1,Color(0.6,0.7,0.8,0.5),1)
		c.draw_material(particles)

func _visible_channel(front: Dictionary) -> Array:
	var points: Array=front.points
	var progress := clampf(float(front.travel)/float(front.distance),0,1)*maxi(1,points.size()-1)
	var index := mini(int(progress),points.size()-2)
	var visible: Array=points.slice(0,index+1)
	visible.append(points[index].lerp(points[index+1],progress-index))
	return visible

func state() -> Dictionary:
	return {"mode":mode,"variant":variant,"targets":targets.duplicate(true),"jobs":jobs.duplicate(true),"fronts":fronts.duplicate(true),"channels":channels.duplicate(true),"particles":particles.duplicate(true),"reservations":reservations.duplicate(true),"deadline":deadline,"orbit_radius":orbit_radius}

func valid(c) -> bool:
	if targets.size()>MAX_TARGETS or jobs.size()>MAX_CHANNELS or fronts.size()>12 or channels.size()>MAX_CHANNELS or particles.size()>MAX_PARTICLES or reservations.size()>6: return false
	if fronts.size()+channels.size()>MAX_CHANNELS: return false
	for reserved in reservations:
		if reserved.size()>MAX_TARGETS: return false
	for target in targets:
		if not _finite_vector(target.position) or not is_finite(float(target.flash)): return false
	for job in jobs:
		if not _finite_vector(job.from) or not is_finite(float(job.due)) or int(job.target)<0 or int(job.target)>=targets.size(): return false
	for collection in [fronts,channels]:
		for channel in collection:
			if channel.points.size()>64 or not is_finite(float(channel.energy)): return false
			for point in channel.points:
				if not _finite_vector(point): return false
	for particle in particles:
		if not _finite_vector(particle.position) or not _finite_vector(particle.velocity) or not is_finite(float(particle.age)): return false
	for body in c.bodies:
		if not bool(body.alive): continue
		if not _finite_vector(body.position) or not _finite_vector(body.velocity): return false
		if body.role=="ricochet":
			var inner := WALLS.grow(-float(body.radius)+0.02)
			if not inner.has_point(body.position): return false
			if float(body.last_rebound_energy)>float(body.last_energy)+0.01: return false
			if int(body.contacts)>int(c.plan.bounce_count): return false
	return true

func _finite_vector(value: Vector2) -> bool:
	return is_finite(value.x) and is_finite(value.y)
