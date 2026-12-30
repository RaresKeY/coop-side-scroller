extends RefCounted
## Water, adhered charges and surface fronts. All material owns its world position.
const MAX_PARTICLES := 256
const MAX_PATCHES := 48

var mode := 19
var variant := 0
var floor_y := 300.0
var particles: Array[Dictionary] = []
var patches: Array[Dictionary] = []
var pending: Array[Dictionary] = []
var emitting := false
var emit_credit := 0.0
var serial := 0
var contacts := 0
var detonations := 0
var pulse_events := 0
var last_splash := -100.0

func start(c) -> void:
	mode=int(c.plan.cast_mode)
	variant=int(c.plan.family_variant)
	floor_y=float(c.landing.y)
	c.origin=Vector2(c.host.source.x,floor_y if mode==26 else floor_y-150.0)
	particles.clear()
	patches.clear()
	pending.clear()
	emitting=false
	emit_credit=0.0
	serial=0
	contacts=0
	detonations=0
	pulse_events=0
	last_splash=-100.0

func release(c) -> void:
	if mode==19:
		emitting=true
		_emit_water(c)
		c._event("jet_open",c.origin)
	else:
		for slot in int(c.plan.projectile_count):
			pending.append({"due":float(c.elapsed)+slot*float(c.plan.release_interval),"slot":slot})
		_release_pending(c)

func step(c,dt: float) -> void:
	if mode==19 and emitting:
		if float(c.elapsed)-float(c.release_time)>=float(c.plan.emit_duration):
			emitting=false
			c._event("jet_close",c.origin)
		else:
			emit_credit=minf(8.0,emit_credit+dt*float(c.plan.emit_rate))
			var attempts := mini(8,int(emit_credit))
			for _i in attempts: _emit_water(c)
			emit_credit-=attempts
	_release_pending(c)
	for body in c.bodies:
		if not bool(body.alive): continue
		if body.role=="sticky_charge": _step_charge(c,body,dt)
		elif body.role=="surface_front": _step_front(c,body,dt)
	_step_particles(c,dt)
	_step_patches(c,dt)

func _release_pending(c) -> void:
	while not pending.is_empty() and float(pending[0].due)<=float(c.elapsed):
		var item: Dictionary=pending.pop_front()
		if mode==22: _launch_charge(c,int(item.slot))
		elif mode==26: _launch_front(c,int(item.slot))

func _particle(at: Vector2,velocity: Vector2,life: float,size: float,kind: String) -> Dictionary:
	if particles.size()>=MAX_PARTICLES: particles.pop_front()
	var parcel := {"position":at,"previous":at,"velocity":velocity,"age":0.0,
		"life":life,"size":size,"slot":serial,"phase":kind}
	serial+=1
	particles.append(parcel)
	return parcel

func _emit_water(c) -> void:
	var gravity: float=[520.0,180.0,880.0][variant]
	var distance: float=float(c.landing.x)-float(c.origin.x)
	var travel := clampf(absf(distance)/float(c.plan.speed),0.3,2.4)
	var velocity := Vector2(clampf(distance/travel,-float(c.plan.speed),float(c.plan.speed)),(floor_y-float(c.origin.y)-0.5*gravity*travel*travel)/travel)
	var spread := deg_to_rad(float(c.plan.fan_angle))*0.5
	velocity=velocity.rotated(c.rng.randf_range(-spread,spread))*c.rng.randf_range(0.9,1.1)
	var life := minf(float(c.plan.attack_life),2.6 if variant==1 else 4.0)
	var size: float=[4.0,2.3,7.0][variant]*c.rng.randf_range(0.75,1.25)
	_particle(c.origin,velocity,life,size,"water")

func _launch_charge(c,slot: int) -> void:
	var count := maxi(1,int(c.plan.projectile_count))
	var fraction := (float(slot)/float(count-1)-0.5) if count>1 else 0.0
	var destination := Vector2(float(c.landing.x)+fraction*float(c.plan.scatter),floor_y)
	var distance: float=destination.x-float(c.origin.x)
	# Arc height sets the upward launch impulse; gravity then owns the entire flight.
	var gravity := 620.0
	var rise := float(c.plan.arc_height)
	var upward := -sqrt(2.0*gravity*rise)
	var duration := (-upward+sqrt(upward*upward+2.0*gravity*150.0))/gravity
	var velocity := Vector2(distance/duration,upward)
	# Speed changes horizontal reach and flight duration together, without a moving curve.
	var speed_scale := clampf(float(c.plan.speed)/430.0,0.25,1.8)
	velocity.x*=speed_scale
	var body: Dictionary=c.spawn_body(c.origin,velocity,"sticky_charge",slot)
	if body.is_empty(): return
	body.hide_core=true
	body.charge_state=0
	body.stuck_age=0.0
	body.armed=false
	body.radius=7.0
	c._event("charge_launch",body.position,body.id)

func _step_charge(c,body: Dictionary,dt: float) -> void:
	if int(body.charge_state)==0:
		var before: Vector2=body.position
		body.velocity+=Vector2(float(c.plan.wind)*0.25,620.0)*dt
		body.position+=body.velocity*dt
		if float(body.position.y)>=floor_y and float(body.velocity.y)>0:
			var contact := _floor_contact(before,body.position)
			body.position=contact
			body.velocity=Vector2.ZERO
			body.charge_state=1
			body.emitting=false
			c._event("stick",contact,body.id)
		return
	body.stuck_age+=dt
	body.position.y=floor_y
	if not bool(body.armed) and float(body.stuck_age)>=float(c.plan.arm_delay):
		body.armed=true
		c._event("arm",body.position,body.id)
	if not bool(body.armed): return
	if variant==1:
		# The live marker is the lab's proximity target; moving it can leave a dud to expire.
		if body.position.distance_to(c.host.target)<=float(c.plan.field_radius): _detonate(c,body)
	elif float(body.stuck_age)>=float(c.plan.arm_delay)+float(c.plan.split_delay):
		_detonate(c,body)

func _detonate(c,body: Dictionary) -> void:
	var at: Vector2=body.position
	c.retire_body(body,at,true,true)
	detonations+=1
	c._event("detonate",at,body.id)
	if variant==2:
		for i in int(c.plan.bounce_count):
			var fraction := (float(i)+0.5)/float(c.plan.bounce_count)
			var direction := Vector2.from_angle(PI+fraction*PI+c.rng.randf_range(-0.08,0.08))
			var velocity: Vector2=direction*c.rng.randf_range(150.0,280.0)
			_particle(at-Vector2(0,2),velocity,2.0,4.5,"fragment")
		c._event("cluster_release",at,body.id)
	elif variant==1:
		for i in 12:
			var velocity := Vector2(c.rng.randf_range(-65.0,65.0),c.rng.randf_range(-110.0,-35.0))
			_particle(at-Vector2(0,2),velocity,1.8,4.5,"spore")
		_deposit(c,at,0.0,18.0,"spore")

func _launch_front(c,slot: int) -> void:
	var direction := -1.0 if float(c.landing.x)<float(c.origin.x) else 1.0
	var velocity := Vector2(direction*float(c.plan.speed)*[0.8,0.7,0.55][variant],0)
	var body: Dictionary=c.spawn_body(c.origin,velocity,"surface_front",slot)
	if body.is_empty(): return
	body.hide_core=true
	body.emitting=false
	body.radius=8.0
	body.front_width=float(c.plan.ground_width)
	body.width_speed=0.0
	body.pressure=1.0
	body.last_deposit=float(c.origin.x)-direction*float(c.plan.ground_width)
	body.direction=direction
	c._event("front_release",body.position,body.id)

func _step_front(c,body: Dictionary,dt: float) -> void:
	var before: Vector2=body.position
	var feed := 1.0 if float(body.age)<float(c.plan.emit_duration) else 0.0
	body.pressure=move_toward(float(body.pressure),feed,dt*(1.3 if variant==2 else 2.0))
	var drive: float=float(body.direction)*float(c.plan.speed)*[1.0,0.95,0.8][variant]
	var force := (drive-float(body.velocity.x))*3.0*float(body.pressure)
	force-=float(body.velocity.x)*float(c.plan.surface_friction)*[0.5,0.65,0.8][variant]
	force+=float(c.plan.wind)*0.2
	body.velocity.x+=force*dt
	body.position.x+=float(body.velocity.x)*dt
	body.position.y=floor_y
	body.velocity.y=0.0
	if variant==2:
		# The cohesive frost front resists stretching; its crest is a damped spring.
		var rest_width := float(c.plan.ground_width)*(1.0+float(body.pressure)*0.35)
		body.width_speed+=((rest_width-float(body.front_width))*28.0-float(body.width_speed)*8.0)*dt
	else:
		body.width_speed+=(float(body.pressure)*45.0-float(body.width_speed)*(2.0+float(c.plan.surface_friction)))*dt
	body.front_width=clampf(float(body.front_width)+float(body.width_speed)*dt,10.0,140.0)
	if absf(float(body.position.x)-float(body.last_deposit))>=maxf(12.0,float(c.plan.ground_width)*0.6):
		var kind: String=["wash","hot","frost"][variant]
		_deposit(c,body.position,float(body.velocity.x)*0.12,float(body.front_width)*0.5,kind)
		body.last_deposit=float(body.position.x)
		c._event("deposit",body.position,body.id)
	if (float(c.landing.x)-before.x)*(float(c.landing.x)-float(body.position.x))<=0:
		var at := Vector2(c.landing.x,floor_y)
		c.retire_body(body,at,true,true)
		contacts+=1
		c._event("wash_contact",at,body.id)

func _floor_contact(before: Vector2,after: Vector2) -> Vector2:
	var fraction := clampf((floor_y-before.y)/maxf(0.0001,after.y-before.y),0.0,1.0)
	var result := before.lerp(after,fraction)
	result.y=floor_y
	return result

func _step_particles(c,dt: float) -> void:
	# Newly emitted splashes are queued so the same step never integrates an array twice.
	var splash_births: Array[Dictionary]=[]
	for i in range(particles.size()-1,-1,-1):
		var parcel: Dictionary=particles[i]
		parcel.age+=dt
		if float(parcel.age)>=float(parcel.life):
			particles.remove_at(i)
			continue
		var before: Vector2=parcel.position
		parcel.previous=before
		var force := Vector2(float(c.plan.wind)*0.5,460.0)
		match str(parcel.phase):
			"water":
				var drag: float=[0.04,2.8,0.45][variant]
				force=Vector2(float(c.plan.wind)*[0.5,1.4,0.15][variant],[520.0,180.0,880.0][variant])-parcel.velocity*drag
			"ember": force=Vector2(float(c.plan.wind)*0.6,-95.0)-parcel.velocity*1.1
			"spore": force=Vector2(float(c.plan.wind)*0.5,-25.0)-parcel.velocity*1.8
			"fragment": force=Vector2(float(c.plan.wind)*0.2,620.0)
		parcel.velocity+=force*dt
		parcel.position+=parcel.velocity*dt
		if float(parcel.position.y)<floor_y: continue
		var at := _floor_contact(before,parcel.position)
		if parcel.phase=="water":
			contacts+=1
			var kind: String=["water","mist","slurry"][variant]
			_deposit(c,at,float(parcel.velocity.x),float(parcel.size)*2.0,kind)
			c._event("water_contact",at,int(parcel.slot))
			if float(c.elapsed)-last_splash>=0.18:
				c.hit(at,int(parcel.slot),true)
				last_splash=float(c.elapsed)
			if variant!=1:
				for j in 2:
					splash_births.append({"at":at-Vector2(0,1),"velocity":Vector2(float(parcel.velocity.x)*0.15+c.rng.randf_range(-70.0,70.0),-c.rng.randf_range(30.0,95.0)),"size":float(parcel.size)*0.55})
		elif parcel.phase=="fragment":
			contacts+=1
			c.hit(at,int(parcel.slot),true)
			c._event("fragment_hit",at,int(parcel.slot))
		particles.remove_at(i)
	for birth in splash_births:
		_particle(birth.at,birth.velocity,0.75,float(birth.size),"splash")

func _deposit(c,at: Vector2,momentum: float,width: float,kind: String) -> void:
	# Nearby deposits blend momentum; no patch teleports to a current emitter.
	for patch in patches:
		if patch.kind!=kind or absf(float(patch.position.x)-at.x)>maxf(12.0,float(patch.width)*0.6): continue
		var old_mass := float(patch.mass)
		var mass := minf(12.0,old_mass+1.0)
		patch.velocity.x=(float(patch.velocity.x)*old_mass+momentum*0.12)/(old_mass+1.0)
		patch.mass=mass
		patch.width=minf(100.0,float(patch.width)+width*0.12)
		patch.age=minf(float(patch.age),float(patch.life)*0.25)
		return
	if patches.size()>=MAX_PATCHES: patches.pop_front()
	var life := minf(5.0,float(c.plan.ground_hold)+1.2)
	if kind=="mist": life=minf(life,0.9)
	if kind=="spore": life=1.8
	patches.append({"position":Vector2(at.x,floor_y),"velocity":Vector2(momentum*0.12,0),
		"width":maxf(6.0,width),"spread_speed":0.0,"mass":1.0,"age":0.0,"life":life,
		"kind":kind,"height":0.0,"height_speed":0.0,"pulses":0,"next_pulse":0.15})

func _step_patches(c,dt: float) -> void:
	for i in range(patches.size()-1,-1,-1):
		var patch: Dictionary=patches[i]
		patch.age+=dt
		if float(patch.age)>=float(patch.life):
			patches.remove_at(i)
			continue
		var viscous := 3.0 if patch.kind=="slurry" else 1.0
		var drag := 1.0+float(c.plan.surface_friction)*viscous
		if patch.kind in ["hot","frost","spore"]:
			patch.velocity=Vector2.ZERO
		else:
			patch.velocity.x*=exp(-drag*dt)
			patch.position.x+=float(patch.velocity.x)*dt
		patch.position.y=floor_y
		if patch.kind in ["water","mist","slurry","wash"]:
			var pressure := float(patch.mass)*18.0/maxf(6.0,float(patch.width))
			patch.spread_speed+=(pressure*18.0/viscous-float(patch.spread_speed)*drag)*dt
			patch.width=minf(110.0,float(patch.width)+float(patch.spread_speed)*dt)
		elif patch.kind=="frost":
			var rise := float(c.plan.ground_height)*0.35*minf(1.0,float(patch.age)/0.3)
			patch.height_speed+=((rise-float(patch.height))*40.0-float(patch.height_speed)*10.0)*dt
			patch.height=clampf(float(patch.height)+float(patch.height_speed)*dt,0.0,float(c.plan.ground_height)*0.42)
		elif patch.kind=="hot" and int(patch.pulses)<int(c.plan.pulse_count) and float(patch.age)>=float(patch.next_pulse):
			patch.pulses+=1
			patch.next_pulse+=maxf(0.15,(float(patch.life)-0.2)/float(c.plan.pulse_count))
			pulse_events+=1
			c._event("heat_pulse",patch.position)
			for j in 3:
				var at: Vector2=patch.position+Vector2(c.rng.randf_range(-float(patch.width),float(patch.width))*0.5,-2)
				_particle(at,Vector2(c.rng.randf_range(-25.0,25.0),c.rng.randf_range(-65.0,-20.0)),0.9,2.5,"ember")

func active() -> bool:
	return emitting or not pending.is_empty()

func settled() -> bool:
	return particles.is_empty() and patches.is_empty() and not active()

func live_count() -> int:
	return particles.size()

func material_count() -> int:
	return particles.size()+patches.size()

func state() -> Dictionary:
	return {"mode":mode,"variant":variant,"floor":floor_y,"particles":particles.duplicate(true),
		"patches":patches.duplicate(true),"pending":pending.duplicate(true),"emitting":emitting,
		"credit":emit_credit,"serial":serial,"contacts":contacts,"detonations":detonations,
		"pulse_events":pulse_events,"last_splash":last_splash}

func valid(c) -> bool:
	if particles.size()>MAX_PARTICLES or patches.size()>MAX_PATCHES or pending.size()>12: return false
	if not is_finite(floor_y) or not is_finite(emit_credit): return false
	for parcel in particles:
		var at: Vector2=parcel.position
		var velocity: Vector2=parcel.velocity
		if not at.is_finite() or not velocity.is_finite() or at.y>floor_y+0.001: return false
		if not is_finite(float(parcel.age)) or float(parcel.life)<=0: return false
	for patch in patches:
		var at: Vector2=patch.position
		var velocity: Vector2=patch.velocity
		if not at.is_finite() or not velocity.is_finite() or absf(at.y-floor_y)>0.001: return false
		if not is_finite(float(patch.width)) or float(patch.width)>110.001: return false
		if not is_finite(float(patch.height)) or not is_finite(float(patch.spread_speed)): return false
	for body in c.bodies:
		if not bool(body.alive): continue
		if body.role=="surface_front" and (absf(float(body.position.y)-floor_y)>0.001 or not is_finite(float(body.front_width))): return false
		if body.role=="sticky_charge" and float(body.position.y)>floor_y+0.001: return false
	return true

func draw(c) -> void:
	for patch in patches: _draw_patch(c,patch)
	c.draw_material(particles)
	for body in c.bodies:
		if not bool(body.alive): continue
		if body.role=="sticky_charge": _draw_charge(c,body)
		elif body.role=="surface_front": _draw_front(c,body)
	if mode==19 and emitting:
		var direction: Vector2=c.origin.direction_to(c.landing)
		c.draw_line(c.origin-direction*8.0,c.origin+direction*5.0,c._tint("hot_color",0.8),4.0,true)

func _draw_patch(c,patch: Dictionary) -> void:
	var fade := clampf((float(patch.life)-float(patch.age))/0.8,0.0,1.0)
	var at: Vector2=patch.position
	var width := float(patch.width)
	if patch.kind=="frost":
		var height := float(patch.height)
		# A freshly deposited crystal has zero area until its spring begins rising.
		if height<0.1: return
		for i in 5:
			var root := at+Vector2((i-2)*width*0.3,0)
			var h := height*(0.65+0.3*sin(i*2.7+at.x))
			var points := PackedVector2Array([root-Vector2(4,0),root+Vector2(-2,-h),root+Vector2(3,-h*0.7),root+Vector2(5,0)])
			c.draw_colored_polygon(points,c._tint("body_color",fade*0.65))
			c.draw_line(root,root+Vector2(-2,-h),c._tint("hot_color",fade*0.9),1.2,true)
	elif patch.kind=="hot":
		var pulse := 0.55+0.45*exp(-fposmod(float(patch.age)-0.15,maxf(0.15,(float(patch.life)-0.2)/maxi(1,int(c.plan.pulse_count))))*8.0)
		c._ellipse(at-Vector2(0,2),width,0.08,c._tint("body_color",fade*0.6),4.0)
		c.draw_line(at-Vector2(width,1),at+Vector2(width,-1),c._tint("hot_color",fade*pulse),2.0,true)
	else:
		var squash := 0.10 if patch.kind!="slurry" else 0.16
		c._ellipse(at-Vector2(0,2),width,squash,c._tint("body_color",fade*0.48),4.0)
		c._ellipse(at-Vector2(0,2),width*0.85,squash*0.8,c._tint("hot_color",fade*0.65),1.2)

func _draw_charge(c,body: Dictionary) -> void:
	var at: Vector2=body.position-Vector2(0,5 if int(body.charge_state)>0 else 0)
	var rotation := float(body.age)*2.5 if int(body.charge_state)==0 else 0.0
	var points := PackedVector2Array()
	for i in 6: points.append(at+Vector2.from_angle(rotation+TAU*i/6.0)*7.0)
	c.draw_colored_polygon(points,c._tint("body_color",0.95))
	points.append(points[0])
	c.draw_polyline(points,c._tint("hot_color",0.85),1.5,true)
	if bool(body.armed):
		var pulse := 0.5+0.5*sin(float(body.stuck_age)*12.0)
		c._ellipse(at,3.0,1.0,c._tint("hot_color",0.5+pulse*0.5),2.0)
		if variant==1:
			c._ellipse(body.position,float(c.plan.field_radius),0.15,c._tint("body_color",0.15+pulse*0.08),1.0)
	elif int(body.charge_state)>0:
		var progress := clampf(float(body.stuck_age)/maxf(0.001,float(c.plan.arm_delay)),0.0,1.0)
		c.draw_line(at+Vector2(-6,-10),at+Vector2(-6+12*progress,-10),c._tint("hot_color",0.8),1.5,true)

func _draw_front(c,body: Dictionary) -> void:
	var at: Vector2=body.position
	var width := float(body.front_width)
	var height: float=float(c.plan.ground_height)*[0.6,0.38,0.5][variant]*(0.45+float(body.pressure)*0.55)
	var direction := float(body.direction)
	var points := PackedVector2Array()
	points.append(at-Vector2(direction*width,0))
	for i in range(1,13):
		var fraction := float(i)/12.0
		var x := -width+fraction*width*1.35
		var crest := pow(sin(fraction*PI),0.8)*height
		points.append(at+Vector2(x*direction,-crest))
	points.append(at+Vector2(direction*width*0.35,0))
	c.draw_colored_polygon(points,c._tint("body_color",0.65))
	c.draw_polyline(points,c._tint("hot_color",0.9),1.8,true)
