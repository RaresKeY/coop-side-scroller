extends "res://src/weapons/more_attacks.gd"
## Nine modular families share ownership, fixed time and the established renderer.
const Streams = preload("res://src/weapons/family_streams.gd")
const Ground = preload("res://src/weapons/family_ground.gd")
const Links = preload("res://src/weapons/family_links.gd")
const FIRST_FAMILY := 18
var family: RefCounted

func clear() -> void:
	super.clear()
	family=null

func start() -> void:
	super.start()
	var mode := int(plan.cast_mode)
	if mode<FIRST_FAMILY: return
	if mode in [19,22]: origin=Vector2(host.source.x,landing.y-150)
	elif mode==26: origin=Vector2(host.source.x,landing.y)
	family=(Streams if mode in [18,20,25] else Ground if mode in [19,22,26] else Links).new()
	family.start(self)
	events[0].at=origin
	update_art()

func uses_surface() -> bool:
	return int(plan.cast_mode) in [19,22,26] or super.uses_surface()

func guide_source() -> Vector2:
	var mode := int(settings.cast_mode)
	if mode in [19,22]: return Vector2(host.source.x,host.target.y-150)
	if mode==26: return Vector2(host.source.x,host.target.y)
	if mode==24: return host.source.clamp(Links.WALLS.position+Vector2(17,17),Links.WALLS.end-Vector2(17,17))
	return super.guide_source()

func spawn_body(at: Vector2,velocity: Vector2,role: String,slot: int) -> Dictionary:
	if bodies.size()>=12: return {}
	var body := _spawn(at,velocity,role,slot)
	if body.is_empty(): return body
	body.emitting=true
	body.hide_core=false
	body.counts_outcome=true
	body.radius=8.0
	return body

func retire_body(body: Dictionary,at: Vector2,contact: bool=false,flat: bool=false) -> void:
	if not body.alive: return
	body.position=at
	body.alive=false
	if contact: hit(at,int(body.slot),flat)

func hit(at: Vector2,slot: int=0,flat: bool=false) -> void:
	# Sustained streams can contact many times; their transient impact storage is bounded.
	if bursts.size()>=96: bursts.pop_front()
	_impact(at,slot,flat)

func _body_count() -> int:
	var count := 0
	for body in bodies:
		if body.alive: count+=1
	return count

func active_count() -> int:
	if int(plan.cast_mode)<FIRST_FAMILY or family==null: return super.active_count()
	return _body_count()+int(family.live_count())

func sample_count() -> int:
	var count := super.sample_count()
	if int(plan.cast_mode)>=FIRST_FAMILY and family!=null: count+=int(family.material_count())
	return count

func _release() -> void:
	if int(plan.cast_mode)<FIRST_FAMILY:
		super._release()
		return
	phase=1
	phase_age=0
	release_time=elapsed
	host.shots+=1
	charge_wake.release_charge()
	_event("release",origin)
	family.release(self)

func advance(dt: float) -> void:
	if int(plan.cast_mode)<FIRST_FAMILY:
		super.advance(dt)
		return
	if phase==4 or family==null: return
	elapsed+=dt
	phase_age+=dt
	charge_wake.advance(dt)
	_advance_residue(dt)
	for i in range(channels.size()-1,-1,-1):
		channels[i].age+=dt
		if channels[i].age>=channels[i].life: channels.remove_at(i)
	if phase==0:
		if int(plan.cast_mode) in [19,22,26]: origin.x=host.source.x
		elif int(plan.cast_mode)==24: origin=host.source.clamp(Links.WALLS.position+Vector2(17,17),Links.WALLS.end-Vector2(17,17))
		else: origin=host.source
		var q := clampf(phase_age/float(plan.charge),0,1)
		charge_wake.emit_between(origin,origin,dt,float(settings.size)*0.45,q*0.2)
		if phase_age>=float(plan.charge): _release()
	var previous: Dictionary={}
	for body in bodies:
		body.wake.advance(dt)
		if body.alive:
			previous[body.id]=body.position
			body.age+=dt
	if phase in [1,2]: family.step(self,dt)
	for body in bodies.duplicate():
		if body.get("emitting",true) and (body.alive or previous.has(body.id)):
			body.wake.emit_between(previous.get(body.id,body.position),body.position,dt,float(settings.size)*0.7,1)
		if body.alive and (body.age>=float(plan.attack_life) or not Rect2(-450,-650,1900,1800).has_point(body.position)):
			body.alive=false
			if body.get("counts_outcome",true): host.misses+=1
			_event("expire",body.position,body.id)
		if not body.alive and body.wake.particles.is_empty():
			body.core.free()
			body.wake.free()
			bodies.erase(body)
	if phase==1 and not family.active() and active_count()==0:
		phase=2
		phase_age=0
	if phase==2 and family.settled() and bodies.is_empty() and pending.is_empty() and eruptions.is_empty() and bursts.is_empty() and motes.is_empty() and channels.is_empty() and charge_wake.particles.is_empty():
		phase=3
		phase_age=0
		_event("settled",landing)
	if phase==3 and phase_age>=float(plan.rest):
		if host.looping: start()
		else: phase=4
	update_art()

func update_art() -> void:
	super.update_art()
	if int(plan.cast_mode)<FIRST_FAMILY or charge_core==null: return
	charge_core.visible=phase==0 and int(plan.cast_mode)!=26
	for body in bodies:
		if body.get("hide_core",false): body.core.visible=false
	queue_redraw()

func phase_name() -> String:
	if int(plan.cast_mode)<FIRST_FAMILY or phase!=1: return super.phase_name()
	return {18:"FLAME STREAM",19:"JET / DEPOSITION",20:"BEAM CONTACT",21:"CHAIN DISCHARGE",22:"STICK / ARM / TRIGGER",23:"ORBIT / RELEASE",24:"RICOCHET",25:"SPIRAL EMISSION",26:"SURFACE FLOW"}.get(int(plan.cast_mode),"ACTIVE")

func timeline() -> String:
	return {18:"Jet momentum · Buoyancy + turbulence · Cooling material",19:"Pressure jet · Gravity + drag · Splash and surface deposition",20:"Angular motion · Ray contact · Fading discharge",21:"Conductive targets · Branching or relay · Attenuation",22:"Ballistic delivery · Surface attachment · Armed release",23:"Radial support + tangential force · Release · Guided flight",24:"Swept wall contact · Restitution · Energy loss",25:"Rotating emitter · Independent flights · Detached wake",26:"Surface pressure · Friction · Persistent deposition"}.get(int(plan.cast_mode),super.timeline())

func _draw() -> void:
	super._draw()
	if int(plan.cast_mode)>=FIRST_FAMILY and family!=null and phase!=4: family.draw(self)

func draw_material(particles: Array) -> void:
	# Stored parcels keep their own positions and velocity when the emitter moves.
	for p in particles:
		var age := clampf(float(p.age)/maxf(0.001,float(p.life)),0,1)
		var alpha := pow(1-age,float(settings.fade))*float(settings.opacity)
		var color := Recipes.color(settings,age,float(p.slot),host.clock)
		color.a=alpha
		var radius := maxf(0.6,float(p.size)*float(settings.size)*(1-age*float(settings.taper)*0.7))
		var velocity: Vector2=p.velocity
		var direction := velocity.normalized() if velocity.length_squared()>0.001 else Vector2.RIGHT
		var at: Vector2=p.position
		var length := minf(22,2+velocity.length()*0.035)*float(settings.width)
		match int(settings.kind):
			0:
				draw_line(at-direction*length,at,Color(color,alpha*0.16),radius*4,true)
				draw_line(at-direction*length,at,color,radius*1.4,true)
			1:
				draw_line(at-direction*length*float(settings.spark_length),at,color,radius,true)
			2:
				var side := direction.orthogonal()*sin(host.clock*23+float(p.slot)*2.3)*float(settings.flicker)*4
				draw_polyline(PackedVector2Array([at-direction*length,at-direction*length*0.5+side,at]),color,maxf(0.7,radius*0.6),true)
			3:
				var side := direction.orthogonal()*radius
				draw_colored_polygon(PackedVector2Array([at-direction*length-side,at-side*0.4,at+side*0.4,at-direction*length+side]),color)
			4:
				var expansion := 1+age*float(settings.tail_expansion)*2
				draw_circle(at,radius*expansion*2,Color(color,alpha*0.22),true,-1,true)
				draw_circle(at-direction*radius,radius*expansion,Color(color,alpha*0.42),true,-1,true)
			5:
				_ellipse(at,radius*(1+age*float(settings.tail_expansion)*3),0.65,color,maxf(0.6,float(settings.ring_width)*radius),velocity.angle())

func debug_family_state() -> Dictionary:
	return family.state() if family!=null else {}
