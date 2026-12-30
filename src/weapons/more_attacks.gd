extends "res://src/weapons/attacks.gd"
## New modes reuse the cast clock and bounded lifecycle without changing earlier attacks.
const FIRST_MORE := 12
const ROPE_NODES := 16

func start() -> void:
	super.start()
	match int(plan.cast_mode):
		12: origin=Vector2(host.source.x,landing.y-float(plan.ground_width)*0.5)
		13,16: origin=landing
		14: origin=Vector2(landing.x,-float(plan.spawn_height))
	if int(plan.cast_mode)>=FIRST_MORE:
		events[0].at=origin
		update_art()

func uses_surface() -> bool:
	return int(plan.cast_mode) in [12,13,14] or super.uses_surface()

func guide_source() -> Vector2:
	if int(settings.cast_mode)==12: return Vector2(host.source.x,host.target.y-float(settings.ground_width)*0.5)
	return super.guide_source()

func advance(dt: float) -> void:
	if int(plan.cast_mode)>=FIRST_MORE and phase==0:
		if int(plan.cast_mode) in [15,17]: origin=host.source
		elif int(plan.cast_mode)==12: origin.x=host.source.x
	super.advance(dt)

func _release() -> void:
	if int(plan.cast_mode) in [15,17]: landing=host.target
	super._release()
	if int(plan.cast_mode) in [16,17]:
		for item in pending: item.due=elapsed

func _release_pending(item: Dictionary) -> void:
	if int(plan.cast_mode)<FIRST_MORE:
		super._release_pending(item)
		return
	var speed := float(plan.speed)
	var aim := origin.direction_to(landing)
	if aim.length_squared()<0.01: aim=Vector2.RIGHT
	var at := origin
	var velocity := aim*speed
	var role := ""
	var radius := float(plan.ground_width)*0.5
	match int(plan.cast_mode):
		12:
			role="roller"
			velocity=Vector2((-1 if landing.x<origin.x else 1)*speed*0.65,0)
		13:
			role="geyser"
			at.x+=float(item.fraction)*float(plan.scatter)
			velocity=Vector2(rng.randf_range(-0.15,0.15)*speed,-speed*rng.randf_range(0.88,1.08))
		14:
			role="flare"
			at+=Vector2(float(item.fraction)*float(plan.scatter),-rng.randf_range(0,35))
			velocity=Vector2(float(plan.wind)*0.4,speed*0.35)
		15: role="tether"
		16:
			role="repulsor"
			var radial := Vector2.from_angle(float(item.slot)*TAU/float(plan.projectile_count)+rng.randf_range(-0.08,0.08))
			at=landing+radial*minf(18,float(plan.field_radius)*0.12)
			velocity=(radial*0.45+radial.orthogonal()*0.28)*speed
		17:
			role="braid"
			var side := -1.0 if int(item.slot)%2==0 else 1.0
			at+=aim.orthogonal()*side*6
			velocity=aim.rotated(float(item.fraction)*deg_to_rad(plan.fan_angle))*speed+aim.orthogonal()*side*speed*0.25
	var body := _spawn(at,velocity,role,item.slot)
	if body.is_empty(): return
	body.contacts=0
	body.angle=0.0
	body.radius=radius
	body.end=landing
	body.nodes=[]
	body.node_previous=[]
	if role=="tether":
		for i in ROPE_NODES:
			body.nodes.append(at)
			body.node_previous.append(at)
	if role=="geyser":
		bursts.append({"position":at,"age":0.0,"life":0.45,"radius":float(plan.ground_width),"style":0,"flat":true,"slot":int(item.slot)})
		_event("vent",at,body.id)

func _integrate(body: Dictionary,dt: float,flock: Array) -> void:
	if int(plan.cast_mode)<FIRST_MORE:
		super._integrate(body,dt,flock)
		return
	var force := Vector2.ZERO
	var speed := float(plan.speed)
	match body.role:
		"roller":
			var sign_x := -1.0 if landing.x<origin.x else 1.0
			force=Vector2((sign_x*speed-float(body.velocity.x))*2.8-sign_x*20+float(plan.wind)*0.2,650)
		"geyser": force=Vector2(float(plan.wind)*0.8,650)
		"flare":
			# A sail's drag grows with squared air speed, giving a terminal fall speed.
			var terminal := maxf(30,speed*0.65)
			var vertical: float=body.velocity.y
			force=Vector2((float(plan.wind)-float(body.velocity.x))*1.8+sin(body.age*3.5+body.noise)*float(plan.drift)*100,230-vertical*absf(vertical)*230/(terminal*terminal))
		"tether":
			force=(body.position.direction_to(host.target)*speed-body.velocity)*5
			force=force.limit_length(float(plan.steering))
		"repulsor":
			var radial: Vector2=body.position-landing
			var radius := float(plan.field_radius)
			var pressure := float(plan.steering)*0.55/(1+radial.length_squared()/(radius*radius*0.25))
			force=radial.normalized()*pressure+radial.normalized().orthogonal()*float(plan.drift)*100-body.velocity*0.35
		"braid":
			var to_target: Vector2=host.target-body.position
			force=(to_target.normalized()*speed-body.velocity)*4
			for peer in flock:
				if int(peer.id)!=(int(body.slot)^1): continue
				var radial: Vector2=body.position-peer.position
				var normal := radial.normalized()
				var spring := -normal*(radial.length()-float(plan.field_radius))*18
				var damping: Vector2=-(body.velocity-peer.velocity)*0.8
				var spin := normal.orthogonal()*float(plan.steering)*0.5
				force+=(spring+damping+spin)*clampf((to_target.length()-30)/150,0,1)
			force=force.limit_length(float(plan.steering))
	body.velocity+=force*dt
	if body.role in ["tether","braid"]: body.velocity=body.velocity.limit_length(speed*1.25)
	body.position+=body.velocity*dt
	if body.role=="roller":
		body.position.y=landing.y-float(body.radius)
		body.velocity.y=0
		body.angle+=float(body.velocity.x)*dt/float(body.radius)
	elif body.role=="flare":
		body.angle=lerpf(float(body.angle),clampf(-float(body.velocity.x)/180,-0.6,0.6),minf(1,dt*4))
	elif body.role=="tether": _solve_rope(body,dt)

func _solve_rope(body: Dictionary,dt: float) -> void:
	var before: Vector2=body.nodes.back()
	for i in range(1,ROPE_NODES-1):
		var point: Vector2=body.nodes[i]
		var inertia: Vector2=(point-body.node_previous[i])*0.985
		body.nodes[i]=point+inertia+Vector2(float(plan.wind)*0.4,160)*dt*dt
		body.node_previous[i]=point
	body.node_previous[ROPE_NODES-1]=before
	body.nodes[ROPE_NODES-1]=body.position
	var length := float(plan.field_radius)*4/(ROPE_NODES-1)
	# Only extension is constrained: slack can sag, fold and travel along the cable.
	for iteration in 24:
		body.nodes[0]=body.origin
		for i in range(1,ROPE_NODES):
			var delta: Vector2=body.nodes[i]-body.nodes[i-1]
			var distance := delta.length()
			if distance<=length: continue
			var correction := delta*(1-length/distance)
			if i==1: body.nodes[i]-=correction
			else:
				# A heavy tip pulls light links; equal masses let cable drag stall it.
				var share := 0.08/1.08 if i==ROPE_NODES-1 else 0.5
				body.nodes[i-1]+=correction*(1-share)
				body.nodes[i]-=correction*share
	body.position=body.nodes.back()
	body.velocity=(body.position-before)/dt

func _contact(body: Dictionary,previous: Vector2) -> void:
	if int(plan.cast_mode)<FIRST_MORE:
		super._contact(body,previous)
		return
	match body.role:
		"roller":
			if (landing.x-previous.x)*(landing.x-float(body.position.x))>0: return
			body.position.x=landing.x
			body.alive=false
			body.contacts+=1
			_event("crush",Vector2(landing.x,landing.y),body.id)
			_impact(Vector2(landing.x,landing.y),body.slot,true)
		"geyser","flare":
			if body.position.y<landing.y or body.velocity.y<=0: return
			var fraction := clampf((landing.y-previous.y)/maxf(0.0001,float(body.position.y)-previous.y),0,1)
			body.position=previous.lerp(body.position,fraction)
			body.position.y=landing.y
			body.alive=false
			body.contacts+=1
			_impact(body.position,body.slot,true)
		"repulsor":
			if body.position.distance_to(landing)<float(plan.field_radius): return
			# Intersect this integrated segment with the sampled field boundary.
			var delta: Vector2=body.position-previous
			var offset := previous-landing
			var a := delta.length_squared()
			var b := 2*offset.dot(delta)
			var c := offset.length_squared()-pow(float(plan.field_radius),2)
			var fraction := clampf((-b+sqrt(maxf(0,b*b-4*a*c)))/maxf(0.0001,2*a),0,1)
			body.position=previous+delta*fraction
			body.alive=false
			_event("scatter",body.position,body.id)
			_impact(body.position,body.slot,false)
		"tether","braid":
			var nearest := Geometry2D.get_closest_point_to_segment(host.target,previous,body.position)
			if nearest.distance_to(host.target)>=16: return
			body.position=nearest
			body.alive=false
			if body.role=="tether":
				body.nodes[ROPE_NODES-1]=nearest
				channels.append({"points":body.nodes.duplicate(),"branches":[],"age":0.0,"life":float(plan.impact_life)})
				_event("lash",nearest,body.id)
			_impact(nearest,body.slot,false)

func update_art() -> void:
	super.update_art()
	if int(plan.cast_mode)<FIRST_MORE or charge_core==null: return
	charge_core.visible=phase==0 and int(plan.cast_mode) in [15,17]
	for body in bodies:
		if body.role=="roller": body.core.visible=false
	queue_redraw()

func phase_name() -> String:
	if int(plan.cast_mode)<FIRST_MORE or phase!=1: return super.phase_name()
	return {12:"ROLL / CRUSH",13:"VENT / FALL",14:"DRIFT / LAND",15:"TETHER FLIGHT",16:"REPULSION",17:"PAIRED FLIGHT"}.get(int(plan.cast_mode),"FLIGHT")

func timeline() -> String:
	return {12:"Surface contact · Rolling momentum · Crush",13:"Ground pressure · Upward jet · Gravity return",14:"Sky entry · Sail drag + wind · Ground contact",15:"Tip attraction · Slack cable constraints · Lash",16:"Central pressure · Transverse drift · Boundary bursts",17:"Pair springs + spin · Target attraction · Individual hits"}.get(int(plan.cast_mode),super.timeline())

func _draw() -> void:
	super._draw()
	if int(plan.cast_mode)<FIRST_MORE or phase==4: return
	if int(plan.cast_mode)==16:
		var fade := 1.0 if phase in [0,1] else maxf(0,1-phase_age/0.5)
		_ellipse(landing,float(plan.field_radius),1,_tint("body_color",fade*0.15),1)
		_ellipse(landing,13+sin(elapsed*6)*2,1,_tint("hot_color",fade*0.65),2)
	if phase==0 and int(plan.cast_mode) in [13,14]:
		var q := clampf(phase_age/float(plan.charge),0,1)
		var at := landing if int(plan.cast_mode)==13 else Vector2(landing.x,4)
		_ellipse(at,float(plan.scatter)*0.5+float(plan.charge_radius)*0.45,0.12,_tint("body_color",q*0.5),2)
	for body in bodies:
		if not body.alive: continue
		match body.role:
			"roller": _draw_rock(body)
			"geyser":
				var fade := clampf(1-float(body.age)/2,0,1)
				_ellipse(body.origin,float(plan.ground_width)*0.8,0.2,_tint("hot_color",fade*0.6),2)
			"flare": _draw_sail(body)
			"tether": _draw_channel(body.nodes,[],0.7)
			"braid":
				if int(body.slot)%2==0:
					for peer in bodies:
						if peer.alive and int(peer.slot)==int(body.slot)+1:
							draw_line(body.position,peer.position,_tint("body_color",0.22),1,true)

func _draw_rock(body: Dictionary) -> void:
	var points := PackedVector2Array()
	for i in 9:
		var radial := Vector2.from_angle(TAU*i/9+float(body.angle))
		points.append(body.position+radial*float(body.radius)*(0.9+0.1*sin(i*4.7+body.noise)))
	var lowest := -INF
	for point in points: lowest=maxf(lowest,point.y)
	# The asymmetric outline rocks on its lowest vertex instead of hovering over its circle.
	var settle := Vector2(0,landing.y-lowest)
	for i in points.size(): points[i]+=settle
	draw_colored_polygon(points,_tint("body_color",1))
	for i in 9:
		var next := (i+1)%9
		var shade := _tint("hot_color",0.3) if i%3==0 else _tint("tail_color",0.55)
		draw_colored_polygon(PackedVector2Array([body.position+settle,points[i],points[next]]),shade)
	points.append(points[0])
	draw_polyline(points,_tint("hot_color",0.5),1.5,true)
	_ellipse(Vector2(body.position.x,landing.y),float(body.radius)*1.15,0.13,_tint("tail_color",0.65),3)

func _draw_sail(body: Dictionary) -> void:
	var scale := float(settings.size)
	var center: Vector2=body.position+Vector2(0,-23*scale).rotated(body.angle)
	var rim := PackedVector2Array()
	for i in 13:
		var angle := PI+PI*i/12
		var local := Vector2(cos(angle)*19,sin(angle)*10)*scale
		rim.append(center+local.rotated(body.angle))
	draw_colored_polygon(rim,_tint("body_color",0.7))
	draw_polyline(rim,_tint("hot_color",0.85),1.5,true)
	for i in [0,6,12]: draw_line(body.position,rim[i],_tint("hot_color",0.45),0.8,true)
	var height := maxf(0,landing.y-float(body.position.y))
	_ellipse(Vector2(body.position.x,landing.y),12*scale,0.2,_tint("body_color",0.3/(1+height/120)),1)
