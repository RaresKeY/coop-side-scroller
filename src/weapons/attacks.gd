extends "res://src/weapons/sequence.gd"
## Additional force-based attacks. Modes 0–5 run the unmodified sequence owner.
const FIRST_ATTACK := 6
const MAX_TEETH := 64
const MAX_PATH := 96
var channels: Array[Dictionary]=[]

func clear() -> void:
	super.clear()
	channels.clear()

func start() -> void:
	super.start()
	if int(plan.cast_mode)<FIRST_ATTACK: return
	match int(plan.cast_mode):
		6: origin=Vector2(host.source.x,landing.y-12)
		8: origin=Vector2(host.source.x,landing.y)
		9: origin=Vector2(landing.x,-float(plan.spawn_height))
		10: origin=landing
	events[0].at=origin
	update_art()

func uses_surface() -> bool:
	return int(plan.cast_mode) in [6,8,9]

func guide_source() -> Vector2:
	if int(settings.cast_mode) in [6,8]:
		return Vector2(host.source.x,host.target.y-(12 if int(settings.cast_mode)==6 else 0))
	return host.source

func _release() -> void:
	if int(plan.cast_mode)<FIRST_ATTACK:
		super._release()
		return
	phase=1
	phase_age=0
	release_time=elapsed
	host.shots+=1
	charge_wake.release_charge()
	if int(plan.cast_mode) in [7,11]: landing=host.target
	_event("release",origin)
	for i in int(plan.projectile_count):
		var fraction := float(i)/maxf(1,float(plan.projectile_count)-1)-0.5 if int(plan.projectile_count)>1 else 0.0
		pending.append({"due":elapsed+(0 if int(plan.cast_mode)==10 else i*float(plan.release_interval)),"slot":i,"fraction":fraction})

func _release_pending(item: Dictionary) -> void:
	if int(plan.cast_mode)<FIRST_ATTACK:
		super._release_pending(item)
		return
	var speed := float(plan.speed)
	var direction := origin.direction_to(landing)
	if direction.length_squared()<0.01: direction=Vector2.RIGHT
	var at := origin
	var velocity := direction*speed
	var role := ""
	match int(plan.cast_mode):
		6:
			role="skip"
			velocity=Vector2((-1 if landing.x<origin.x else 1)*speed*0.75,-speed*rng.randf_range(0.8,0.95))
		8:
			role="surge"
			velocity=Vector2((-1 if landing.x<origin.x else 1)*speed,0)
		9:
			role="storm"
			at+=Vector2(float(item.fraction)*float(plan.scatter),-rng.randf_range(0,40))
			velocity=Vector2(0,speed*0.8)
		10:
			role="snare"
			var angle := float(item.slot)*TAU/float(plan.projectile_count)+rng.randf_range(-0.12,0.12)
			var radial := Vector2.from_angle(angle)
			at=landing+radial*float(plan.field_radius)*rng.randf_range(0.9,1.1)
			velocity=(radial.orthogonal()*0.75-radial*0.1)*speed
		11:
			role="swarm"
			velocity=direction.rotated(float(item.fraction)*deg_to_rad(plan.fan_angle))*speed*rng.randf_range(0.8,1.05)
		7:
			role="glaive"
			velocity=direction.rotated(float(item.fraction)*deg_to_rad(plan.fan_angle))*speed
	var body := _spawn(at,velocity,role,item.slot)
	if body.is_empty(): return
	body.contacts=0
	body.departed=false
	body.last_tooth=at
	body.path=[at]
	body.branches=[]
	body.noise_force=rng.randf_range(-1,1)
	body.end=Vector2(at.x,landing.y) if role=="storm" else landing

func advance(dt: float) -> void:
	if int(plan.cast_mode)<FIRST_ATTACK:
		super.advance(dt)
		return
	if phase==4: return
	elapsed+=dt
	phase_age+=dt
	charge_wake.advance(dt)
	_advance_residue(dt)
	for i in range(channels.size()-1,-1,-1):
		channels[i].age+=dt
		if channels[i].age>=channels[i].life: channels.remove_at(i)
	if phase==0:
		if int(plan.cast_mode) in [7,11]: origin=host.source
		elif int(plan.cast_mode) in [6,8]: origin.x=host.source.x
		var q := clampf(phase_age/float(plan.charge),0,1)
		if int(plan.cast_mode) in [6,7,11]: charge_wake.emit_between(origin,origin,dt,float(settings.size)*0.5,q*0.35)
		if phase_age>=float(plan.charge): _release()
	if phase==1:
		while not pending.is_empty() and float(pending[0].due)<=elapsed: _release_pending(pending.pop_front())
	# All boids read the same positions, so array ordering does not change forces.
	var flock: Array=[]
	for body in bodies:
		if body.alive: flock.append({"id":body.id,"position":body.position,"velocity":body.velocity})
	for body in bodies.duplicate():
		body.wake.advance(dt)
		if not body.alive:
			if body.wake.particles.is_empty():
				body.core.free()
				body.wake.free()
				bodies.erase(body)
			continue
		body.age+=dt
		var previous: Vector2=body.position
		_integrate(body,dt,flock)
		_contact(body,previous)
		body.wake.emit_between(previous,body.position,dt,float(settings.size)*0.7,1)
		if body.alive and (body.age>=float(plan.attack_life) or not Rect2(-450,-650,1900,1800).has_point(body.position)):
			body.alive=false
			host.misses+=1
			_event("expire",body.position,body.id)
	if phase==1 and pending.is_empty() and active_count()==0:
		phase=2
		phase_age=0
	if phase==2 and bodies.is_empty() and eruptions.is_empty() and bursts.is_empty() and motes.is_empty() and channels.is_empty() and charge_wake.particles.is_empty():
		phase=3
		phase_age=0
		_event("settled",landing)
	if phase==3 and phase_age>=float(plan.rest):
		if host.looping: start()
		else: phase=4
	update_art()

func _integrate(body: Dictionary,dt: float,flock: Array) -> void:
	var force := Vector2.ZERO
	match body.role:
		"skip": force=Vector2(float(plan.wind)*0.3,620)
		"glaive":
			var radial: Vector2=body.position-origin
			var spring := pow(float(plan.speed)/maxf(40,float(plan.field_radius)),2)
			force=-radial*spring-body.velocity*1.7+body.velocity.orthogonal()*2.8
			force=force.limit_length(float(plan.steering)*2.0)
			if radial.length()>35: body.departed=true
		"surge":
			force=Vector2(float(plan.wind)*0.15,0)
		"storm":
			var desired: Vector2=body.position.direction_to(body.end)*float(plan.speed)
			force=(desired-body.velocity)*4+Vector2(float(body.noise_force)*float(plan.steering)*float(plan.drift)*2,0)
			force=force.limit_length(float(plan.steering)*3)
		"snare":
			var radial: Vector2=body.position-landing
			var radius := float(plan.field_radius)
			var pull := float(plan.steering)*0.35*radius*radius/maxf(radial.length_squared(),radius*radius*0.2)
			force=-radial.normalized()*pull-body.velocity*0.75
			force=force.limit_length(float(plan.steering)*2)
		"swarm":
			var to_target: Vector2=host.target-body.position
			force=(to_target.normalized()*float(plan.speed)-body.velocity)*4
			var separation := Vector2.ZERO
			var alignment := Vector2.ZERO
			var neighbors := 0
			for peer in flock:
				if peer.id==body.id: continue
				var away: Vector2=body.position-peer.position
				var distance := away.length()
				if distance<float(plan.field_radius):
					if distance<0.01: away=Vector2.from_angle(float(body.slot)*2.39996)
					separation+=away.normalized()*(1-distance/float(plan.field_radius))
					alignment+=peer.velocity
					neighbors+=1
			var approach := clampf(to_target.length()/130,0,1)
			force+=separation.limit_length(2)*float(plan.steering)*0.7*approach
			if neighbors>0: force+=(alignment/float(neighbors)-body.velocity)*0.35*approach
			force+=body.velocity.normalized().orthogonal()*sin(body.age*4+body.noise)*float(plan.drift)*140*approach
			force=force.limit_length(float(plan.steering))
	body.velocity+=force*dt
	if body.role=="swarm": body.velocity=body.velocity.limit_length(float(plan.speed)*1.15)
	if body.role=="storm": body.velocity.y=maxf(body.velocity.y,float(plan.speed)*0.55)
	body.position+=body.velocity*dt
	if body.role=="surge":
		body.position.y=landing.y
		if body.position.distance_to(body.last_tooth)>=maxf(12,float(plan.ground_width)*0.7):
			_seed_tooth(body.position,body.slot)
			body.last_tooth=body.position
	if body.role=="storm" and body.position.y<landing.y: _advance_channel(body,dt)

func _contact(body: Dictionary,previous: Vector2) -> void:
	if body.role in ["skip","storm"]:
		if body.position.y<landing.y or body.velocity.y<=0: return
		var fraction := clampf((landing.y-previous.y)/maxf(0.0001,float(body.position.y)-previous.y),0,1)
		body.position=previous.lerp(body.position,fraction)
		body.position.y=landing.y
		body.contacts+=1
		_impact(body.position,body.slot,true)
		if body.role=="skip" and int(body.contacts)<int(plan.bounce_count):
			body.velocity=Vector2(body.velocity.x*0.82,-absf(body.velocity.y)*float(plan.restitution))
			_event("bounce",body.position,body.id)
		else:
			body.alive=false
			if body.role=="storm":
				body.path.append(body.position)
				channels.append({"points":body.path.duplicate(),"branches":body.branches.duplicate(true),"age":0.0,"life":float(plan.impact_life)})
	elif body.role=="surge":
		if (landing.x-previous.x)*(landing.x-float(body.position.x))<=0:
			body.position=landing
			body.alive=false
			_impact(landing,body.slot,true)
	elif body.role=="glaive":
		if body.departed and Geometry2D.get_closest_point_to_segment(origin,previous,body.position).distance_to(origin)<16:
			body.position=origin
			body.alive=false
			_event("catch",origin,body.id)
			_impact(origin,body.slot,false)
	else:
		var goal: Vector2=landing if body.role=="snare" else host.target
		var nearest := Geometry2D.get_closest_point_to_segment(goal,previous,body.position)
		if nearest.distance_to(goal)<16:
			body.position=nearest
			body.alive=false
			_impact(nearest,body.slot,false)

func _seed_tooth(at: Vector2,slot: int) -> void:
	if eruptions.size()>=MAX_TEETH: eruptions.pop_front()
	var height := float(plan.ground_height)*rng.randf_range(0.55,1.1)
	eruptions.append({"position":at,"age":0.0,"life":float(plan.ground_hold)+0.85,"height":height,
		"width":float(plan.ground_width),"lean":rng.randf_range(-0.3,0.3),"slot":slot,"style":0,"extension":0.0,"speed":height*4.0})
	_event("tooth",at,slot)

func _advance_channel(body: Dictionary,dt: float) -> void:
	var last: Vector2=body.path.back()
	if last.distance_to(body.position)>=14 and body.path.size()<MAX_PATH:
		body.path.append(body.position)
		# Conductivity persists across several samples, giving a channel angular turns.
		if body.path.size()%3==0: body.noise_force=rng.randf_range(-1,1)
		if body.path.size()%5==0 and body.branches.size()<8:
			body.branches.append({"points":[body.position],"position":body.position,"velocity":Vector2((-1 if rng.randf()<0.5 else 1)*rng.randf_range(180,420),rng.randf_range(90,210)),"age":0.0})
	for branch in body.branches:
		branch.age+=dt
		if branch.age>0.24 or branch.points.size()>=16: continue
		branch.velocity+=Vector2(rng.randf_range(-5000,5000),400)*dt
		branch.position+=branch.velocity*dt
		branch.position.y=minf(branch.position.y,landing.y)
		if branch.position.distance_to(branch.points.back())>=5: branch.points.append(branch.position)

func update_art() -> void:
	super.update_art()
	if int(plan.cast_mode)<FIRST_ATTACK or charge_core==null: return
	charge_core.visible=phase==0 and int(plan.cast_mode) in [6,7,11]
	for body in bodies:
		if body.role in ["surge","storm"]: body.core.visible=false
		if body.role=="glaive": body.core.rotation=elapsed*12
	queue_redraw()

func phase_name() -> String:
	if int(plan.cast_mode)<FIRST_ATTACK: return super.phase_name()
	if phase!=1: return super.phase_name()
	return {6:"BOUNCE / SETTLE",7:"THROW / RETURN",8:"GROUND SURGE",9:"SKY DISCHARGE",10:"GRAVITY CAPTURE",11:"SWARM FLIGHT"}.get(int(plan.cast_mode),"FLIGHT")

func timeline() -> String:
	if int(plan.cast_mode)<FIRST_ATTACK: return super.timeline()
	return {6:"Gravity · Surface restitution · Cooling cinders",7:"Momentum · Curved return force · Source catch",8:"Surface propagation · Rooted pressure · Recoil",9:"Sky potential · Branching current · Ground discharge",10:"Tangential momentum · Central attraction · Capture",11:"Separation + alignment · Target attraction · Individual hits"}.get(int(plan.cast_mode),"")

func _draw() -> void:
	super._draw()
	if int(plan.cast_mode)<FIRST_ATTACK or phase==4: return
	if phase==0:
		var q := clampf(phase_age/float(plan.charge),0,1)
		if int(plan.cast_mode)==8: _cracks(origin,float(plan.charge_radius),q,0)
		elif int(plan.cast_mode)==9: _ellipse(Vector2(landing.x,4),float(plan.scatter)*0.5+30,0.12,_tint("hot_color",q*0.6),2)
		elif int(plan.cast_mode)!=10: _ellipse(origin,float(plan.charge_radius),0.4 if uses_surface() else 0.8,_tint("body_color",q*0.5),1.4)
	if int(plan.cast_mode)==10:
		var fade := 1.0 if phase in [0,1] else maxf(0,1-phase_age/0.65)
		var radius := float(plan.field_radius)
		_ellipse(landing,radius,1,_tint("body_color",fade*0.18),1)
		draw_circle(landing,17,Color(0.025,0.012,0.05,fade),true,-1,true)
		_ellipse(landing,19,1,_tint("hot_color",fade*0.9),2)
		_ellipse(landing,25,0.6,_tint("body_color",fade*0.7),2,elapsed)
	for body in bodies:
		if not body.alive: continue
		if body.role=="storm": _draw_channel(body.path,body.branches,1)
		elif body.role=="swarm":
			var forward: Vector2=body.velocity.normalized()
			var side := forward.orthogonal()*float(settings.size)*(4+2*sin(elapsed*35+float(body.slot)))
			for sign in [-1,1]:
				draw_colored_polygon(PackedVector2Array([body.position-forward*7,body.position+side*sign-forward*3,body.position+forward*2]),_tint("hot_color",0.55))
		elif body.role=="surge":
			_ellipse(body.position,float(plan.ground_width)*1.4,0.22,_tint("hot_color",0.75),3)
	for channel in channels: _draw_channel(channel.points,channel.branches,pow(1-float(channel.age)/float(channel.life),1.5))

func _draw_channel(points: Array,branches: Array,alpha: float) -> void:
	if points.size()>1:
		var line := PackedVector2Array(points)
		draw_polyline(line,_tint("halo_color",alpha*0.12),float(settings.size)*10,true)
		draw_polyline(line,_tint("body_color",alpha*0.75),float(settings.size)*3.0,true)
		draw_polyline(line,_tint("hot_color",alpha),maxf(0.8,float(settings.size)*0.85),true)
	for branch in branches:
		if branch.points.size()>1: draw_polyline(PackedVector2Array(branch.points),_tint("body_color",alpha*0.65),maxf(0.8,float(settings.size)*0.7),true)
