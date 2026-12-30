extends Node2D
## A cast owns its children, detached wakes, landing events and ground residue.
## Trajectories sample a plan at Cast; material and palette edits remain live.
const Recipes = preload("res://src/weapons/recipes.gd")
const Flow = preload("res://src/weapons/flow.gd")
const MAX_BODIES := 13 # One parent plus twelve children, including retiring wakes.
const MAX_MOTES := 768
var host
var settings := Recipes.defaults()
var plan := Recipes.defaults()
var bodies: Array[Dictionary]=[]
var pending: Array[Dictionary]=[]
var bursts: Array[Dictionary]=[]
var eruptions: Array[Dictionary]=[]
var motes: Array[Dictionary]=[]
var events: Array[Dictionary]=[]
var gathering: Array[Dictionary]=[]
var gather_clock := 0.0
var rng := RandomNumberGenerator.new()
var fx_rng := RandomNumberGenerator.new()
var charge_core: Sprite2D
var charge_wake
var origin := Vector2.ZERO
var landing := Vector2.ZERO
var elapsed := 0.0
var release_time := 0.0
var phase_age := 0.0
var phase := 4
var split_done := false
var serial := 0

func setup(owner_stage) -> void:
	host=owner_stage
	charge_core=_core()
	charge_wake=Flow.new()
	charge_wake.sample_limit=256
	add_child(charge_wake)
	move_child(charge_wake,0)
	charge_core.visible=false

func configure(p: Dictionary) -> void:
	settings=p.duplicate()
	if charge_core==null: return
	charge_core.material=host.orb.material.duplicate()
	charge_wake.configure(settings)
	for body in bodies:
		body.core.material=host.orb.material.duplicate()
		body.wake.configure(settings)
	queue_redraw()

func clear() -> void:
	for body in bodies:
		body.core.free()
		body.wake.free()
	bodies.clear()
	pending.clear()
	bursts.clear()
	eruptions.clear()
	motes.clear()
	events.clear()
	gathering.clear()
	gather_clock=0.0
	if charge_core!=null: charge_core.visible=false
	if charge_wake!=null: charge_wake.clear()
	phase=4
	queue_redraw()

func start() -> void:
	clear()
	plan=settings.duplicate()
	rng.seed=int(plan.seed)
	fx_rng.seed=int(plan.seed)^0x5f3759df
	elapsed=0
	phase_age=0
	serial=0
	split_done=false
	phase=0
	landing=host.target
	origin=host.source
	if int(plan.cast_mode)==4:
		# An actual sky entry: enough offscreen travel to form a detached wake.
		origin=Vector2(landing.x,-float(plan.spawn_height))
	elif int(plan.cast_mode)==5: origin=landing
	_event("form",origin)
	update_art()

func _event(name: String,at: Vector2,id: int=-1) -> void:
	if events.size()<256: events.append({"event":name,"time":elapsed,"at":at,"id":id})

func _core() -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture=host.orb.texture
	sprite.material=host.orb.material.duplicate()
	add_child(sprite)
	return sprite

func _spawn(at: Vector2,velocity: Vector2,role: String,slot: int,end: Vector2=Vector2.ZERO,duration: float=0,gravity: Vector2=Vector2.ZERO) -> Dictionary:
	if bodies.size()>=MAX_BODIES: return {}
	var wake = Flow.new()
	wake.sample_limit=512
	add_child(wake)
	move_child(wake,0)
	wake.configure(settings)
	var body := {"id":serial,"position":at,"velocity":velocity,"origin":at,"age":0.0,
		"alive":true,"role":role,"slot":slot,"end":end,"duration":duration,"gravity":gravity,
		"core":_core(),"wake":wake,"homing":false,"noise":rng.randf()*TAU}
	serial+=1
	bodies.append(body)
	_event("spawn",at,body.id)
	return body

func _release() -> void:
	phase=1
	phase_age=0
	release_time=elapsed
	host.shots+=1
	charge_wake.release_charge()
	_event("release",origin)
	# Direct and ballistic aiming are sampled here, never re-aimed in flight.
	if int(plan.cast_mode) in [1,2,3]: landing=host.target
	var aim: Vector2=origin.direction_to(landing)
	match int(plan.cast_mode):
		1:
			if int(plan.split_when)==0: _split(origin,aim)
			else: _spawn(origin,aim*float(plan.speed),"parent",0)
		2,3,4,5:
			var due := elapsed
			for i in int(plan.projectile_count):
				var fraction := float(i)/maxf(1,float(plan.projectile_count)-1)-0.5 if int(plan.projectile_count)>1 else 0.0
				var offset := fraction*float(plan.scatter)
				if int(plan.cast_mode)==4 and int(plan.projectile_count)>1:
					offset+=rng.randf_range(-0.3,0.3)*float(plan.scatter)/float(plan.projectile_count)
				pending.append({"due":due,"slot":i,"offset":offset,"angle":fraction*deg_to_rad(plan.fan_angle),"at":origin,"aim":aim})
				due+=float(plan.release_interval)*(rng.randf_range(0.55,1.45) if int(plan.cast_mode) in [4,5] else 1.0)
			# Rain arrives across the field, not as a left-to-right typewriter row.
			if int(plan.cast_mode)==4:
				for i in range(pending.size()-1,0,-1):
					var j := rng.randi_range(0,i)
					var offset: float=pending[i].offset
					pending[i].offset=pending[j].offset
					pending[j].offset=offset

func _split(at: Vector2,aim: Vector2) -> void:
	split_done=true
	_event("split",at)
	bursts.append({"position":at,"age":0.0,"life":0.3,"radius":35.0,"style":0,"flat":false,"slot":0})
	for i in int(plan.projectile_count):
		var fraction := float(i)/maxf(1,float(plan.projectile_count)-1)-0.5 if int(plan.projectile_count)>1 else 0.0
		pending.append({"due":elapsed+i*float(plan.release_interval),"slot":i,"at":at,"aim":aim,"angle":fraction*deg_to_rad(plan.fan_angle),"offset":0.0})

func _release_pending(item: Dictionary) -> void:
	var at: Vector2=item.at
	var speed := float(plan.speed)
	match int(plan.cast_mode):
		1,2:
			var variation := rng.randf_range(0.86,1.12) if int(plan.cast_mode)==1 else 1.0
			_spawn(at,item.aim.rotated(item.angle)*speed*variation,"child" if int(plan.cast_mode)==1 else "straight",item.slot)
		3:
			var end := landing+Vector2(item.offset,0)
			var duration := clampf(at.distance_to(end)/speed,0.5,4.0)
			var gravity := Vector2(0,8*float(plan.arc_height)/(duration*duration))
			var velocity := (end-at)/duration-Vector2(0,4*float(plan.arc_height)/duration)
			_spawn(at,velocity,"arc",item.slot,end,duration,gravity)
		4:
			at+=Vector2(item.offset,rng.randf_range(-65,0))
			var end := landing+Vector2(item.offset,0)
			var velocity := Vector2(rng.randf_range(-22,22)*float(plan.drift),speed*rng.randf_range(0.35,0.55))
			_spawn(at,velocity,"rain",item.slot,end,0,Vector2(float(plan.wind)*0.3,maxf(180,speed*1.65)))
		5:
			var base := landing+Vector2(item.offset,0)
			var height := float(plan.ground_height)*rng.randf_range(0.75,1.2)
			var spike := {"position":base,"age":0.0,"life":float(plan.ground_hold)+0.85,
				"height":height,"width":float(plan.ground_width)*rng.randf_range(0.8,1.2),
				"lean":rng.randf_range(-0.24,0.24),"slot":item.slot,"style":int(plan.ground_style),
				"extension":0.0,"speed":height*rng.randf_range(3.0,4.5),"nodes":[],"velocities":[]}
			for i in 9:
				spike.nodes.append(base+Vector2(0,-height*0.12*float(i)/8))
				spike.velocities.append(Vector2(rng.randf_range(-45,45),-height*2.0))
			eruptions.append(spike)
			_event("ground_exit",base,item.slot)
			_impact(base,item.slot,true)

func advance(dt: float) -> void:
	if phase==4: return
	elapsed+=dt
	phase_age+=dt
	charge_wake.advance(dt)
	_advance_residue(dt)
	_advance_gathering(dt)
	if phase==0:
		if int(plan.cast_mode) in [1,2,3]: origin=host.source
		var q := clampf(phase_age/float(plan.charge),0,1)
		if int(plan.cast_mode)<4: charge_wake.emit_between(origin,origin,dt,float(settings.size)*0.7,q*0.45)
		if phase_age>=float(plan.charge): _release()
	if phase==1:
		while not pending.is_empty() and float(pending[0].due)<=elapsed:
			_release_pending(pending.pop_front())
	for body in bodies.duplicate():
		body.wake.advance(dt)
		if not body.alive:
			if body.wake.particles.is_empty():
				body.core.free()
				body.wake.free()
				bodies.erase(body)
			continue
		var previous: Vector2=body.position
		var before: float=body.age
		body.age+=dt
		if body.role=="child": _steer_child(body,dt)
		var travel := minf(dt,maxf(0,float(body.duration)-before)) if body.role=="arc" else dt
		body.position+=body.velocity*travel+body.gravity*travel*travel*0.5
		body.velocity+=body.gravity*travel
		if body.role=="parent":
			if float(body.age)>=float(plan.split_delay):
				body.alive=false
				_split(body.position,body.velocity.normalized())
		elif body.role=="rain":
			if body.position.y>=body.end.y and body.velocity.y>0:
				# Swept contact, independent of any prescribed flight duration.
				var fraction := clampf((float(body.end.y)-previous.y)/(float(body.position.y)-previous.y),0,1)
				body.position=previous.lerp(body.position,fraction)
				body.position.y=body.end.y
				body.alive=false
				_impact(body.position,body.slot,true)
		elif body.role=="arc":
			if float(body.age)>=float(body.duration):
				body.alive=false
				_impact(body.position,body.slot,true)
		else:
			var nearest := Geometry2D.get_closest_point_to_segment(host.target,previous,body.position)
			if nearest.distance_to(host.target)<13:
				body.position=nearest
				body.alive=false
				_impact(nearest,body.slot,false)
		body.wake.emit_between(previous,body.position,dt,float(settings.size)*0.7,1.0)
		if body.alive and (float(body.age)>6.0 or not Rect2(-250,-650,1500,1700).has_point(body.position)):
			body.alive=false
			host.misses+=1
			_event("miss",body.position,body.id)
	if phase==1 and pending.is_empty() and active_count()==0:
		phase=2
		phase_age=0
	if phase==2 and bodies.is_empty() and bursts.is_empty() and eruptions.is_empty() and motes.is_empty() and gathering.is_empty() and charge_wake.particles.is_empty():
		phase=3
		phase_age=0
		_event("settled",landing)
	if phase==3 and phase_age>=float(plan.rest):
		if host.looping: start()
		else: phase=4
	update_art()

func _steer_child(body: Dictionary,dt: float) -> void:
	var force := Vector2.ZERO
	var influence := 0.0
	if bool(plan.child_homing) and float(body.age)>=float(plan.initial_time):
		if not body.homing:
			body.homing=true
			_event("home",body.position,body.id)
		# Guidance builds continuously; momentum survives the start of attraction.
		influence=1.0-exp(-(float(body.age)-float(plan.initial_time))*5.0)
		var desired: Vector2=body.position.direction_to(host.target)*float(plan.speed)
		force=(desired-body.velocity)*3.5*influence
	var distance: float=body.position.distance_to(host.target)
	var wander := sin(float(body.age)*3.1+float(body.noise))+sin(float(body.age)*1.7+float(body.noise)*2.0)*0.45
	force+=body.velocity.normalized().orthogonal()*wander*float(plan.drift)*220*clampf(distance/160,0,1)
	force+=Vector2(float(plan.wind)*0.25,0)*(1-influence)
	body.velocity+=force.limit_length(float(plan.steering))*dt
	body.velocity=body.velocity.limit_length(float(plan.speed)*1.2)

func _advance_gathering(dt: float) -> void:
	if int(plan.cast_mode)<4: return
	if phase==0:
		gather_clock+=dt*48
		while gather_clock>=1.0:
			gather_clock-=1.0
			var ground := int(plan.cast_mode)==5
			var radius := maxf(float(plan.charge_radius),float(plan.scatter)*0.55)
			var at := landing+Vector2(fx_rng.randf_range(-radius,radius),-fx_rng.randf_range(1,10)) if ground else Vector2(landing.x+fx_rng.randf_range(-radius,radius),-8)
			if gathering.size()>=96: gathering.pop_front()
			gathering.append({"position":at,"velocity":Vector2(fx_rng.randf_range(-20,20),fx_rng.randf_range(-30,-5) if ground else fx_rng.randf_range(45,100)),"age":0.0,"life":fx_rng.randf_range(0.45,0.9)})
	for i in range(gathering.size()-1,-1,-1):
		var p: Dictionary=gathering[i]
		p.age+=dt
		if int(plan.cast_mode)==5:
			p.velocity+=((landing-p.position)*8.0+Vector2(0,-70))*dt
			p.velocity*=exp(-dt*2.5)
		else: p.velocity+=Vector2(float(plan.wind)*0.1,90)*dt
		p.position+=p.velocity*dt
		if int(plan.cast_mode)==5: p.position.y=minf(p.position.y,landing.y)
		if p.age>=p.life: gathering.remove_at(i)

func _impact(at: Vector2,slot: int,flat: bool) -> void:
	host.hits+=1
	_event("impact",at,slot)
	bursts.append({"position":at,"age":0.0,"life":float(settings.impact_life),
		"radius":float(settings.aoe_radius)*float(settings.impact_size),"style":int(plan.impact_style),"flat":flat,"slot":slot})
	for i in int(settings.impact_count):
		var angle := fx_rng.randf_range(-PI,0) if flat else fx_rng.randf()*TAU
		var velocity := Vector2.from_angle(angle)*fx_rng.randf_range(0.25,1.0)*float(settings.impact_speed)
		if motes.size()>=MAX_MOTES: motes.pop_front()
		motes.append({"position":at,"velocity":velocity,"age":0.0,"life":float(settings.impact_life)*fx_rng.randf_range(0.5,1.4),
			"size":fx_rng.randf_range(1.5,4.0),"slot":slot+i,"style":int(plan.impact_style),"gravity":460.0 if flat else 0.0,
			"grounded":flat,"floor":at.y,"resting":false})

func _advance_residue(dt: float) -> void:
	for collection in [bursts,eruptions,motes]:
		for i in range(collection.size()-1,-1,-1):
			var p: Dictionary=collection[i]
			p.age+=dt
			if p.has("extension"): _advance_eruption(p,dt)
			if p.has("velocity"):
				if not p.resting: p.velocity+=Vector2(0,p.gravity)*dt
				p.position+=p.velocity*dt
				p.velocity*=exp(-dt*1.4)
				if p.grounded and p.position.y>=p.floor:
					p.position.y=p.floor
					p.velocity.y=-absf(p.velocity.y)*0.22 if absf(p.velocity.y)>35 else 0.0
					p.velocity.x*=0.65
					p.resting=p.velocity.y==0.0
			if p.age>=p.life: collection.remove_at(i)

func _advance_eruption(p: Dictionary,dt: float) -> void:
	# Stored energy, damping and a hard root replace the old timed growth curve.
	var supported := float(p.age)<float(plan.ground_hold)
	var rest: float=p.height if supported else 0.0
	p.speed+=((rest-float(p.extension))*95.0-float(p.speed)*15.0)*dt
	p.extension=clampf(float(p.extension)+float(p.speed)*dt,0,float(p.height)*1.12)
	if p.extension==0.0: p.speed=maxf(0,p.speed)
	if int(p.style)!=2: return
	var base: Vector2=p.position
	var length: float=p.height/8.0
	for i in range(1,9):
		var velocity: Vector2=p.velocities[i]
		var gust := sin(elapsed*1.6+float(p.slot)*2.1+float(i)*0.3)*float(plan.drift)*65.0
		velocity+=Vector2(float(plan.wind)*0.5+gust,-310 if supported else 350)*dt
		velocity*=exp(-dt*1.8)
		p.velocities[i]=velocity
	var previous: Array=p.nodes.duplicate()
	for i in range(1,9): p.nodes[i]+=p.velocities[i]*dt
	# Inextensible links let each stem bend and recoil without moving its root.
	for iteration in 8:
		p.nodes[0]=base
		for i in range(1,9):
			var delta: Vector2=p.nodes[i]-p.nodes[i-1]
			if delta.length()>length:
				var correction := delta.normalized()*(delta.length()-length)
				p.nodes[i]-=correction if i==1 else correction*0.5
				if i>1: p.nodes[i-1]+=correction*0.5
			p.nodes[i].y=minf(p.nodes[i].y,base.y)
	p.nodes[0]=base
	for i in range(1,9): p.velocities[i]=(p.nodes[i]-previous[i])/dt

func active_count() -> int:
	var count := 0
	for body in bodies:
		if body.alive: count+=1
	return count

func sample_count() -> int:
	var count: int=charge_wake.particles.size()
	for body in bodies: count+=body.wake.particles.size()
	return count

func update_art() -> void:
	if charge_core==null: return
	charge_core.visible=phase==0 and int(plan.cast_mode)<4
	charge_core.position=origin
	var q := clampf(phase_age/float(plan.charge),0,1)
	_style_core(charge_core,0.3+0.7*q,0.25+0.65*q)
	charge_wake.material.set_shader_parameter("clock",host.clock)
	for body in bodies:
		body.core.visible=body.alive
		body.core.position=body.position
		body.core.rotation=body.velocity.angle()
		_style_core(body.core,1.0 if body.role=="parent" else 0.7,1.0)
		# Palette combinations give child cores a shared family with their own color.
		if int(settings.color_mode)>0:
			body.core.material.set_shader_parameter("body_color",Recipes.color(settings,0.15,float(body.slot),host.clock))
		body.wake.material.set_shader_parameter("clock",host.clock)
	queue_redraw()

func _style_core(sprite: Sprite2D,scale_factor: float,intensity: float) -> void:
	sprite.scale=Vector2.ONE*128*float(host.core_extent)*float(settings.size)*scale_factor
	sprite.material.set_shader_parameter("clock",host.clock)
	sprite.material.set_shader_parameter("intensity",intensity*float(settings.opacity))

func phase_name() -> String:
	if phase==0: return "FORM / CHARGE"
	if phase==4: return "READY"
	if phase==3: return "SETTLING"
	if phase==2: return "GROUND / HOLD" if not eruptions.is_empty() else "IMPACT / DECAY"
	if int(plan.cast_mode)==5: return "GROUND EXIT"
	if int(plan.cast_mode)==4: return "RAIN / IMPACT"
	if int(plan.cast_mode)==3: return "BALLISTIC ARC"
	if int(plan.cast_mode)==2: return "STRAIGHT FLIGHT"
	if not split_done: return "LAUNCH"
	for body in bodies:
		if body.homing and body.alive: return "HOMING"
	return "SPLIT / FAN"

func timeline() -> String:
	match int(plan.cast_mode):
		1: return "Form  ›  "+("Split + launch" if int(plan.split_when)==0 else "Launch  ›  Split")+"  ›  Fan out  ›  "+("Home  ›  " if plan.child_homing else "Straight  ›  ")+"Hit"
		2: return "Form  ›  Charge  ›  Straight flight  ›  Hit or miss"
		3: return "Form  ›  Charge  ›  Ballistic arc  ›  Area impact  ›  Fade"
		4: return "Sky field  ·  Gravity + wind  ·  Ground contact"
		5: return "Rooted pressure  ·  Release + recoil  ·  Settling debris"
	return ""

func _tint(key: String,alpha: float=1.0) -> Color:
	var c := Recipes.grade(Color(settings[key]),settings)
	c.a=clampf(alpha*float(settings.opacity),0,1)
	return c

func _ellipse(at: Vector2,radius: float,squash: float,color: Color,width: float=1.0,angle: float=0.0) -> void:
	var points := PackedVector2Array()
	for i in 65:
		var p := Vector2.from_angle(float(i)/64*TAU+angle)*radius
		points.append(at+Vector2(p.x,p.y*squash))
	draw_polyline(points,color,width,true)

func _draw() -> void:
	if phase==4: return
	if host.marks and int(plan.cast_mode) in [3,4,5]:
		_ellipse(landing,float(plan.scatter)*0.5+float(plan.aoe_radius),0.24,Color(0.45,0.6,0.7,0.2))
		if int(plan.cast_mode)==4:
			draw_dashed_line(origin,landing,Color(0.4,0.6,0.7,0.18),1,6)
	if phase==0 and int(plan.cast_mode)<4:
		var q := clampf(phase_age/float(plan.charge),0,1)
		var flat := 0.65
		var radius := float(settings.charge_radius)*(1.15-q*0.45)
		_ellipse(origin,radius,flat,_tint("body_color",0.2+q*0.5),1.4)
		_ellipse(origin,radius*0.75,flat,_tint("hot_color",q*0.35),1.0)
		for i in 28:
			var a := i*2.39996+float(host.clock)*1.1
			var f := fposmod(i*0.381966+phase_age*0.6,1)
			var p := origin+Vector2(cos(a),sin(a)*flat)*radius*(0.25+f)
			draw_circle(p,1.2+q*1.4,_tint("hot_color",(1-f)*q),true,-1,true)
	if phase==0 and int(plan.cast_mode)==5:
		var q := clampf(phase_age/float(plan.charge),0,1)
		_cracks(landing,maxf(float(plan.charge_radius),float(plan.scatter)*0.55),q*0.6,0)
	if int(plan.cast_mode)==4 and (phase==0 or not pending.is_empty()):
		var radius := maxf(65,float(plan.scatter)*0.65)
		for i in 6:
			var center := Vector2(landing.x+(float(i)/5-0.5)*radius*2,-22)
			draw_circle(center,radius*0.32,_tint("body_color",0.035),true,-1,true)
	for p in gathering:
		var fade: float=1.0-p.age/p.life
		draw_line(p.position-p.velocity*0.04,p.position,_tint("hot_color",fade*0.65),1.4,true)
	for burst in bursts: _draw_burst(burst)
	for spike in eruptions: _draw_eruption(spike)
	for p in motes:
		var age: float=p.age/p.life
		var color := Recipes.color(settings,age,p.slot,host.clock)
		color.a=(1-age)*float(settings.opacity)
		var at: Vector2=p.position
		var s: float=p.size*(1-age*0.65)
		if int(p.style) in [2,3]:
			draw_colored_polygon(PackedVector2Array([at+Vector2(-s,s*0.5),at+Vector2(s,0),at+Vector2(0,-s*1.8)]),color)
		else:
			draw_line(at-p.velocity.normalized()*s*3,at,color,maxf(0.6,s*0.7),true)

func draw_surface(canvas: Node2D) -> void:
	# The contact plane remains present with debug markers disabled.
	var left: float=-host.world.position.x/host.world.scale.x
	var right: float=(host.size.x-host.world.position.x)/host.world.scale.x
	var bottom: float=(host.size.y-host.world.position.y)/host.world.scale.y
	var bright := float(settings.background)
	var ground := Color("111b22").lerp(Color("a5aaa9"),bright)
	ground.a=0.75
	canvas.draw_rect(Rect2(left,landing.y,right-left,maxf(0,bottom-landing.y)),ground)
	var edge := Color("47545a").lerp(Color("687170"),bright)
	edge.a=0.65
	canvas.draw_line(Vector2(left,landing.y),Vector2(right,landing.y),edge,1.5,true)
	for i in 36:
		var x := float(i)*29+sin(float(i)*7.3)*8
		var y := landing.y+5+fposmod(float(i)*13.7,38)
		canvas.draw_line(Vector2(x,y),Vector2(x+5+fposmod(float(i)*3.7,12),y+1),Color(edge,0.16),1,true)

func _cracks(at: Vector2,radius: float,alpha: float,slot: int) -> void:
	for i in 7:
		var angle := float(i)*TAU/7+slot*0.7
		var direction := Vector2(cos(angle),sin(angle)*0.28)
		var middle := at+direction*radius*0.48
		var tip := at+direction*radius+Vector2(sin(i*3.0)*8,0)
		draw_polyline(PackedVector2Array([at,middle+Vector2(3,-3),tip]),_tint("hot_color",alpha),1.5,true)

func _draw_burst(p: Dictionary) -> void:
	var t: float=clampf(p.age/p.life,0,1)
	var fade := pow(1-t,1.5)
	var radius: float=p.radius*(0.2+0.8*pow(t,0.45))
	var flat := 0.34 if p.flat else 1.0
	var at: Vector2=p.position
	var style := int(p.style)
	if style==1:
		for i in 9:
			var angle := i*TAU/9
			var offset := Vector2(cos(angle),sin(angle)*flat)*radius*0.5
			draw_circle(at+offset,radius*0.32,_tint("body_color",fade*0.16),true,-1,true)
		_ellipse(at,radius,flat,_tint("hot_color",fade*0.8),2.5)
		_ellipse(at,radius*0.7,flat,_tint("body_color",fade*0.5),4)
	elif style==2:
		_ellipse(at,radius,flat,_tint("body_color",fade*0.65),1.5)
		for i in 12:
			var angle := i*TAU/12+0.2
			var direction := Vector2(cos(angle),sin(angle)*flat)
			draw_line(at+direction*radius*0.35,at+direction*radius,_tint("hot_color",fade*0.75),1.6,true)
	elif style==3:
		_cracks(at,radius,fade,p.slot)
		_ellipse(at,radius,0.24,_tint("body_color",fade*0.6),3.5)
	elif style==4:
		for i in 3:
			_ellipse(at,radius*(1-float(i)*0.22),flat,_tint("body_color" if i!=1 else "hot_color",fade*(0.7-i*0.15)),1.7)
	else:
		_ellipse(at,radius,flat,_tint("hot_color",fade*0.8),2)
		_ellipse(at,radius*0.65,flat,_tint("body_color",fade*0.35),3)

func _draw_eruption(p: Dictionary) -> void:
	var age: float=p.age
	var fade := 1.0-smoothstep(float(p.life)-0.45,p.life,age)
	var base: Vector2=p.position
	var height: float=p.extension
	var width: float=p.width
	var tip := base+Vector2(p.lean*height,-height)
	var style := int(p.style)
	if style==2:
		tip=p.nodes[8]
		var points := PackedVector2Array(p.nodes)
		draw_polyline(points,_tint("body_color",fade*0.65),3,true)
		draw_circle(tip,width*0.38,_tint("tail_color",fade),true,-1,true)
		_ellipse(tip,width*0.4,1,_tint("hot_color",fade*0.85),2)
		draw_circle(tip,width*0.1,_tint("hot_color",fade),true,-1,true)
		_ellipse(base,width*1.1,0.25,_tint("body_color",fade*0.8),2)
		return
	if height<0.5: return
	# Buried roots and a contact shadow give the mass a grounded base.
	draw_colored_polygon(PackedVector2Array([base+Vector2(-width*0.8,0),base+Vector2(-width*0.4,5),base+Vector2(width*0.65,4),base+Vector2(width*0.85,0)]),_tint("tail_color",fade*0.85))
	var left := base+Vector2(-width*0.55,0)
	var right := base+Vector2(width*0.55,0)
	var ridge := base.lerp(tip,0.12)
	var shoulder := left.lerp(tip,0.5)-Vector2(width*0.08,0)
	var color := Recipes.color(settings,0.32,float(p.slot),host.clock)
	color.a=clampf(fade*float(settings.opacity),0,1)
	draw_colored_polygon(PackedVector2Array([left,shoulder,ridge]),color)
	draw_colored_polygon(PackedVector2Array([shoulder,tip,ridge]),color)
	draw_colored_polygon(PackedVector2Array([ridge,tip,right]),_tint("tail_color",fade))
	draw_colored_polygon(PackedVector2Array([shoulder,tip,ridge]),_tint("hot_color",fade*(0.65 if style==1 else 0.45)))
	if style==1:
		draw_polyline(PackedVector2Array([left,shoulder,tip,right]),_tint("hot_color",fade*0.85),1.3,true)
		draw_line(tip,ridge,_tint("core_color",fade*0.6),1,true)
	else:
		for i in 3:
			var at := base.lerp(tip,0.2+i*0.19)
			draw_line(at-Vector2(width*0.22,0),at+Vector2(width*0.2,-height*0.05),_tint("tail_color",fade*0.6),1.2,true)
	_ellipse(base,width*0.85,0.2,_tint("body_color",fade*0.5),2)
