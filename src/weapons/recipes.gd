extends RefCounted
## Each row: key, label, minimum, maximum, step, default, units. One schema drives
## UI, persistence validation and tests so every preset gets the full inspector.
const GROUPS := {
	"Tail": [
		["size","Effect size",0.4,4.0,0.05,1.5,"×"],
		["width","Strand width",0.2,4.0,0.05,1.0,"×"],
		["halo","Halo strength",0.0,3.0,0.05,1.0,"×"],
		["lanes","Streams",1,8,1,5,""],
		["emission","Emission / stream",20,120,1,120,"/s"],
		["spark_length","Spark length",0.5,8.0,0.1,2.0,"×"],
		["flicker","Electric flicker",0.0,1.0,0.02,0.3,""],
		["motif_rate","Puffs / rings",2,30,1,12,"/s"],
		["tail_expansion","Puff / ring growth",0,3,0.05,1.0,"×"],
		["ring_width","Ring thickness",0.03,0.5,0.01,0.12,"× radius"],
		["tail_twist","Ribbon / puff turn",-2,2,0.05,0.3,"Hz"],
	],
	"Core": [
		["core_size","Core radius",0.2,3.0,0.05,1.0,"×"],
		["core_stretch","Core elongation",0.5,3,0.05,1.0,"×"],
		["core_pulse","Pulse amount",0,0.7,0.02,0,""],
		["core_pulse_rate","Pulse speed",0,6,0.05,1.2,"Hz"],
		["core_spin","Spin speed",-3,3,0.05,0.4,"Hz"],
		["core_edge","Rim thickness",0.05,0.5,0.01,0.16,"× radius"],
		["core_turbulence","Surface movement",0,1,0.02,0.5,""],
		["core_orbit","Satellite orbit",0.3,2,0.05,1.0,"×"],
		["core_satellites","Satellites",1,8,1,3,""],
		["core_blend","Core / body blend",0,1,0.02,0.6,""],
	],
	"Motion": [
		["speed","Flight speed",80,850,5,390,"px/s"],
		["drift","Flight drift",0,2.0,0.02,0.4,""],
		["steering","Steering",100,2400,25,1100,"px/s²"],
		["curl","Wake curl",0,5.0,0.05,1.0,"×"],
		["spread","Wake spread",0,3.0,0.05,1.0,"×"],
		["wind","Horizontal wind",-200,200,5,0,"px/s²"],
		["lift","Upward lift",-150,250,1,12,"px/s²"],
		["drag","Wake drag",0,4.0,0.05,0.9,"/s"],
		["charge","Charge time",0.1,2.0,0.05,0.85,"s"],
		["lifetime","Wake lifetime",0.15,2.5,0.05,0.85,"s"],
	],
	"Color": [
		["color_mix","Multicolor blend",0,1,0.01,0.8,""],
		["cycle_speed","Color cycle speed",0,2.0,0.02,0.18,"Hz"],
		["hue_spread","Hue spread",0,1,0.02,0.4,""],
		["gradient_bias","Gradient bias",0.2,4.0,0.05,1.0,""],
		["saturation","Saturation",0,2.0,0.05,1.0,"×"],
		["contrast","Contrast",0.3,2.0,0.05,1.0,"×"],
		["exposure","Exposure",-2.0,2.0,0.05,0,"EV"],
	],
	"Finish": [
		["fade","Wake fade curve",0.2,4.0,0.05,1.5,""],
		["taper","Tail taper",0,2.0,0.05,0.55,""],
		["fade_in","Release fade in",0,0.3,0.005,0.055,"s"],
		["opacity","Emission strength",0.05,2.0,0.05,1.0,"×"],
		["impact_size","Impact radius",0.2,3.0,0.05,1.0,"×"],
		["impact_life","Impact duration",0.15,2.0,0.05,0.7,"s"],
		["impact_count","Impact sparks",0,100,1,44,""],
		["impact_speed","Spark velocity",0,600,10,280,"px/s"],
		["rest","Repeat delay",0.05,2.0,0.05,0.55,"s"],
		["background","Background light",0,1,0.02,0.0,""],
	],
	"Cast": [
		["projectile_count","Projectiles / eruptions",1,12,1,5,""],
		["split_delay","Split after launch",0.05,1.5,0.05,0.4,"s"],
		["fan_angle","Launch fan",0,160,1,65,"°"],
		["initial_time","Guidance delay",0,1.5,0.05,0.35,"s"],
		["release_interval","Release spacing",0,0.5,0.01,0.08,"s"],
		["spawn_height","Sky entry altitude",60,420,5,220,"px"],
		["scatter","Landing / ground spread",0,360,5,180,"px"],
		["arc_height","Arc above aim line",20,320,5,180,"px"],
		["aoe_radius","Impact area radius",15,180,5,70,"px"],
		["ground_height","Eruption height",30,220,5,120,"px"],
		["ground_width","Spike base width",10,70,1,35,"px"],
		["ground_hold","Ground pressure time",0.1,3,0.05,1.0,"s"],
		["charge_radius","Charge field radius",10,130,5,55,"px"],
		["attack_life","Attack lifetime",0.4,5.0,0.1,4.0,"s"],
		["bounce_count","Ground contacts",1,6,1,3,""],
		["restitution","Bounce restitution",0.1,0.9,0.05,0.65,""],
		["field_radius","Movement field radius",20,220,5,150,"px"],
		["emit_duration","Emission duration",0.15,4.0,0.05,1.2,"s"],
		["emit_rate","Emission rate",2,80,1,24,"/s"],
		["sweep_rate","Emission sweep",-360,360,5,90,"°/s"],
		["chain_hops","Chain contacts",1,8,1,5,""],
		["arm_delay","Arming / orbit time",0,3.0,0.05,0.6,"s"],
		["pulse_count","Emission pulses",1,6,1,3,""],
		["surface_friction","Surface friction",0,4.0,0.05,1.0,"/s"],
	]
}
const COLORS := ["core_color","hot_color","body_color","tail_color","halo_color"]
const COLOR_LABELS := ["Core","Fresh / hot","Body / middle","Tail / cool","Halo"]
const TAILS := ["Flowing strands","Ember streaks","Electric filaments","Silk ribbon","Nebula puffs","Expanding rings"]
const CORES := ["Original steady core","Plasma orb","Vortex eye","Crystal spear","Orbit cluster"]
const CASTS := ["Original homing","Split from one","Straight / volley","Ballistic arc","Overhead rain","Ground eruption","Ground skipping","Returning glaive","Seismic surge","Storm lattice","Gravity snare","Firefly swarm","Basalt roller","Pressure geyser","Drifting flare","Tether lash","Repulsor bloom","Magnetic braid","Flamethrower","Water cannon","Sweeping beam","Chain lightning","Sticky charges","Orbit sentries","Ricochet shards","Spiral barrage","Tidal wash"]
const FAMILY_VARIANTS := [
	["Flamethrower","Dragon breath","Pulse flame"],
	["Water cannon","Mist fan","Heavy slurry"],
	["Sweeping beam","Scissor beams","Pulse drill"],
	["Chain lightning","Forked chain","Storm relay"],
	["Sticky charges","Spore mines","Cluster charges"],
	["Orbit sentries","Counter orbit","Halo salvo"],
	["Ricochet shards","Pinball core","Scatter rebound"],
	["Spiral barrage","Counter spiral","Spiral seekers"],
	["Tidal wash","Ember carpet","Frost front"],
]
const SPLITS := ["Split on release","Split during flight"]
const GROUNDS := ["Earth spikes","Ice crystals","Void bloom"]
const IMPACTS := ["Shock ring","Fire bloom","Ice shatter","Earth burst","Void ripple"]
const NAMES := ["Original spectral","Solar flame","Ember spray","Plasma braid","Aurora veil","Toxic wisp","Prismatic pulse","Ion arc","Silk lance","Vortex rings","Nebula orb","Orbit comet","Seeking starburst","Prism fork","Rail lance","Cinder mortar","Falling star","Glacial rain","Earth uprising","Ice garden","Void bloom","Skipping cinder","Returning glaive","Seismic surge","Storm lattice","Gravity snare","Firefly swarm","Basalt roller","Pressure geyser","Drifting flare","Tether lash","Repulsor bloom","Magnetic braid","Flamethrower","Dragon breath","Pulse flame","Water cannon","Mist fan","Heavy slurry","Sweeping beam","Scissor beams","Pulse drill","Chain lightning","Forked chain","Storm relay","Sticky charges","Spore mines","Cluster charges","Orbit sentries","Counter orbit","Halo salvo","Ricochet shards","Pinball core","Scatter rebound","Spiral barrage","Counter spiral","Spiral seekers","Tidal wash","Ember carpet","Frost front"]
const DESCRIPTIONS := [
	"Ported blue flame • five flowing strands, steady core, cooling wake.",
	"Gold to orange to crimson • rising flame with a hot compact tip.",
	"A dense wake of hot flecks • varied short sparks, cooling and falling.",
	"Cyan and violet streams • interwoven, drifting plasma.",
	"Broad green–blue curtains • slow curl and soft, lingering color.",
	"Acid green to deep teal • restless vapor and a small bright core.",
	"Cycling spectral colors • animated combinations across the wake.",
	"Thin fractured filaments • rapid flicker and a sharp violet impact.",
	"A faceted crystal tip • layered silk ribbons shedding along its path.",
	"A spinning vortex eye • expanding rings left behind in the wake.",
	"A turbulent plasma orb • soft, rolling clouds of colored nebula.",
	"Orbiting satellites around a bright center • a flowing ribbon wake.",
	"One core splits into drifting children • momentum and attraction shape each approach.",
	"Colored shards scatter with varied momentum • guidance draws their paths back together.",
	"A charged crystal lance • straight flight, no homing; move the target to test a miss.",
	"A ballistic fireball • sampled landing point, arced flight and a broad area blast.",
	"A hot core enters from beyond the sky edge • gravity accelerates it into ground contact.",
	"Wind-carried shards fall from offscreen • uneven arrivals, frost impacts and settling fragments.",
	"Dust gathers at the target • warm shaded earth spikes break through the ground.",
	"Frost gathers along the surface • rooted crystals rise under pressure and shed falling shards.",
	"Buoyant bulbs pull flexible stems upward • fixed roots, wind, recoil and ground ripples.",
	"A low ember skips across the ground • gravity, contact and fading rebound carry each bounce.",
	"A silver-green blade sweeps outward • a spring and sideways lift draw it back to its source.",
	"A pressure crest travels along the surface • rooted stone teeth rise and recoil behind it.",
	"Branching lightning enters from above the view • electric attraction bends it toward the ground.",
	"A violet gravity well gathers orbiting motes • tangential momentum curls into inward spirals.",
	"Small golden seekers spill from the source • flocking and target attraction shape their flight.",
	"A heavy stone stays on the surface • driven rolling motion leaves a low dust wake.",
	"Aqua parcels launch from the ground • pressure lifts them, gravity returns them to the floor.",
	"Warm flares drift down from above the view • drag and crosswind turn their falling canopies.",
	"A bright tip pulls a flexible tether • slack links unfold from a fixed source toward the target.",
	"A compact field pushes motes outward • radial repulsion and sideways force open a curling bloom.",
	"Paired crystal shots twist together • companion springs and shared guidance braid their paths.",
	"A sustained cone of flame • forward momentum, buoyancy and turbulence carry separate hot parcels.",
	"A broad heavy breath • slower rolling flame spreads from a wide cone and lifts as it cools.",
	"Distinct flame pulses leave the nozzle • each expanding packet keeps its own motion between bursts.",
	"A sustained water jet arcs onto the floor • separate droplets splash and spread into low pools.",
	"A wide mist fan sheds fine droplets • strong drag softens their flight and fine mist evaporates quickly.",
	"Heavy slurry launches in thick parcels • gravity and strong surface friction leave slow spreading deposits.",
	"A narrow beam sweeps across visible contacts • the rotating source and contact sparks share one clock.",
	"Two opposed beams cross and separate • independent contact points trace the same visible target field.",
	"A focused beam fires in timed pulses • repeated contact flashes mark each drilling burst.",
	"Lightning jumps between visible conductors • nearest contacts extend one short-lived electric chain.",
	"A branching chain divides across conductors • each fork carries its own fading channel.",
	"Delayed lightning relays repeat through the field • armed conductors launch successive electric pulses.",
	"Ballistic charges stick on the floor • an arming delay precedes their ground-level explosions.",
	"Soft spore mines stick on the surface • armed pods release a lingering cloud when the target moves within reach.",
	"Attached charges scatter secondary fragments • each cluster burst sheds independent falling pieces.",
	"Sentries circulate around the source • after an orbit interval they launch toward the target in sequence.",
	"Neighboring sentries circle in opposite directions • counter-rotation resolves into staggered guided shots.",
	"A ring of orbiting sentries launches together • a simultaneous halo salvo converges on the target.",
	"Sharp shards rebound inside visible lab walls • reflected velocity loses energy at each contact.",
	"A single heavy core falls and ricochets • gravity curves each flight between wall reflections.",
	"A fan of shards sheds chips at rebounds • secondary fragments depart with their own momentum.",
	"A rotating nozzle emits straight shots • successive launch angles draw an expanding spiral barrage.",
	"Opposed rotating emitters interleave their shots • counter-rotating streams form two opening spirals.",
	"Rotating emission releases guided motes • initial spiral flights bend toward the live target.",
	"A low water front spreads along the floor • momentum and friction shape its flowing surface sheet.",
	"A spreading ember sheet leaves hot patches • the front slows while deposited material continues burning.",
	"A cold front advances across the surface • friction slows the sheet while rooted frost crystals grow behind it."
]
const OVERRIDES := [
	{},
	{"hot_color":"fff1a0","body_color":"ff8c24","tail_color":"bd2442","halo_color":"ec4918","core_color":"fff4da","curl":1.8,"spread":1.25,"lift":65.0,"width":1.35,"lifetime":1.0,"size":1.9},
	{"kind":1,"hot_color":"ffdd6e","body_color":"ff7d29","tail_color":"b22538","halo_color":"ff4621","core_color":"fff1ad","lanes":5,"emission":100,"spread":0.8,"lift":-42.0,"drag":0.8,"curl":0.35,"spark_length":1.4,"lifetime":1.15,"width":1.15,"halo":0.65,"fade":1.2},
	{"color_mode":1,"hot_color":"61ffe0","body_color":"55cfff","tail_color":"d249ff","halo_color":"683bde","core_color":"efffff","curl":2.0,"spread":1.6,"width":1.1,"color_mix":1.0,"lifetime":1.2},
	{"color_mode":2,"hot_color":"c8ff93","body_color":"43ffc4","tail_color":"7879ff","halo_color":"265ba8","core_color":"e4ffce","width":2.2,"curl":1.4,"spread":2.2,"drag":1.3,"speed":240.0,"lifetime":1.7,"fade":0.8,"taper":0.3,"opacity":0.6,"halo":0.55,"cycle_speed":0.1},
	{"hot_color":"f5ff9c","body_color":"acff35","tail_color":"078c77","halo_color":"4fad1d","core_color":"f5ffcf","curl":3.2,"spread":1.7,"lift":90.0,"lifetime":1.2,"core_size":0.75,"drift":0.8,"size":1.7},
	{"color_mode":3,"hot_color":"ffb6ee","body_color":"68f6ff","tail_color":"9965ff","halo_color":"5348c9","core_color":"ffffff","cycle_speed":0.22,"hue_spread":0.8,"color_mix":0.85,"width":1.25,"lifetime":1.4,"spread":1.5,"curl":1.8},
	{"kind":2,"color_mode":1,"hot_color":"f2e2ff","body_color":"a890ff","tail_color":"4768ff","halo_color":"7356cf","core_color":"ffffff","lanes":3,"width":0.55,"halo":0.55,"lifetime":0.45,"speed":560.0,"spread":1.6,"curl":3.0,"flicker":0.8,"charge":0.35,"impact_life":0.35},
	{"kind":3,"core_kind":3,"core_color":"fff1dd","body_color":"ff72af","hot_color":"ffdbc9","tail_color":"723fde","halo_color":"732f9e","lanes":2,"width":1.8,"spread":0.7,"curl":0.7,"lifetime":1.2,"core_stretch":1.5,"color_mode":1,"color_mix":0.65,"halo":0.5},
	{"kind":5,"core_kind":2,"core_color":"e4fcff","body_color":"46dbed","hot_color":"b0fff1","tail_color":"6750e7","halo_color":"1951a1","motif_rate":10,"tail_expansion":1.25,"core_spin":0.7,"core_pulse":0.1,"spread":0.1,"curl":0.3,"lifetime":1.25,"width":1.3,"speed":320.0},
	{"kind":4,"core_kind":1,"core_color":"ffdfaa","body_color":"ff9568","hot_color":"ffe9b1","tail_color":"8d50b5","halo_color":"732f9e","lanes":3,"motif_rate":18,"spread":0.6,"curl":1.5,"lift":35.0,"width":1.15,"lifetime":1.65,"tail_expansion":1.2,"core_pulse":0.14,"core_turbulence":0.8,"speed":300.0,"fade":1.2},
	{"kind":3,"core_kind":4,"core_color":"eaffdd","body_color":"51e4ac","hot_color":"fff1a6","tail_color":"2980cd","halo_color":"126e85","lanes":3,"width":1.1,"spread":0.6,"curl":1.0,"core_satellites":3,"core_spin":0.65,"core_orbit":1.2,"core_pulse":0.1,"lifetime":1.1},
	{"cast_mode":1,"split_when":1,"core_kind":1,"kind":3,"projectile_count":5,"split_delay":0.4,"fan_angle":105.0,"initial_time":0.45,"release_interval":0.03,"size":1.3,"core_size":0.8,"lanes":2,"emission":70,"lifetime":0.65,"width":0.7,"spread":0.45,"curl":0.6,"drift":0.65,"speed":340.0,"hot_color":"fff6bd","body_color":"61dbff","tail_color":"6954d9","halo_color":"255ca5","impact_count":18,"impact_size":0.7,"aoe_radius":42.0},
	{"cast_mode":1,"split_when":0,"core_kind":3,"kind":2,"projectile_count":7,"fan_angle":130.0,"initial_time":0.55,"release_interval":0.04,"color_mode":3,"color_mix":0.75,"size":1.4,"core_stretch":1.3,"lanes":2,"emission":60,"lifetime":0.6,"width":0.55,"spread":0.5,"drift":0.85,"speed":330.0,"impact_count":16,"impact_style":4,"aoe_radius":38.0},
	{"cast_mode":2,"projectile_count":1,"fan_angle":0.0,"core_kind":3,"core_stretch":2.0,"kind":2,"body_color":"d58bff","hot_color":"fff1fc","tail_color":"483db4","halo_color":"7037a8","lanes":2,"width":0.6,"lifetime":0.35,"speed":700.0,"drift":0.0,"charge":0.7,"aoe_radius":55.0},
	{"cast_mode":3,"projectile_count":1,"core_kind":1,"kind":1,"body_color":"e88032","hot_color":"ffdc88","core_color":"ffe5a9","tail_color":"a92d29","halo_color":"b83b20","size":2.0,"lanes":3,"width":1.4,"lifetime":0.75,"speed":320.0,"arc_height":220.0,"aoe_radius":135.0,"impact_style":1,"impact_count":65,"impact_life":1.25,"charge":0.8},
	{"cast_mode":4,"projectile_count":1,"core_kind":1,"kind":3,"body_color":"ffbe68","hot_color":"fff0bd","core_color":"fff4d9","tail_color":"da5b55","halo_color":"a84926","size":1.8,"lanes":2,"lifetime":0.65,"spawn_height":140.0,"wind":28.0,"drift":0.5,"speed":390.0,"aoe_radius":115.0,"impact_style":1,"impact_life":1.1,"charge":1.1},
	{"cast_mode":4,"projectile_count":9,"core_kind":3,"core_stretch":1.5,"kind":2,"body_color":"6ecbe0","hot_color":"c7ffff","core_color":"e2ffff","tail_color":"3d5a99","halo_color":"357ba9","size":1.3,"lanes":2,"emission":60,"lifetime":0.4,"width":0.5,"spawn_height":110.0,"wind":-45.0,"drift":1.1,"scatter":280.0,"release_interval":0.12,"speed":340.0,"aoe_radius":47.0,"impact_style":2,"impact_count":22,"impact_life":1.0,"charge":1.2},
	{"cast_mode":5,"ground_style":0,"impact_style":3,"projectile_count":6,"kind":4,"core_kind":1,"body_color":"93603d","hot_color":"d6af70","core_color":"ecc38a","tail_color":"382a28","halo_color":"94602e","size":1.5,"lanes":2,"emission":50,"lifetime":0.65,"scatter":260.0,"ground_height":140.0,"ground_width":44.0,"ground_hold":1.4,"release_interval":0.11,"aoe_radius":54.0,"impact_count":28,"impact_speed":170.0,"charge":1.0,"charge_radius":75.0},
	{"cast_mode":5,"ground_style":1,"impact_style":2,"projectile_count":7,"kind":2,"core_kind":3,"body_color":"5ab9d2","hot_color":"c4f4f3","core_color":"e5ffff","tail_color":"294d80","halo_color":"356ba6","size":1.4,"lanes":2,"emission":50,"scatter":260.0,"ground_height":155.0,"ground_width":36.0,"ground_hold":1.8,"release_interval":0.09,"aoe_radius":44.0,"impact_count":24,"impact_speed":145.0,"charge":1.2,"charge_radius":70.0},
	{"cast_mode":5,"ground_style":2,"impact_style":4,"projectile_count":5,"kind":5,"core_kind":2,"body_color":"a855e5","hot_color":"f4a6ff","core_color":"f8deff","tail_color":"271c46","halo_color":"5d2d99","color_mode":2,"color_mix":0.35,"size":1.5,"lanes":2,"scatter":250.0,"ground_height":130.0,"wind":25.0,"drift":1.0,"ground_width":40.0,"ground_hold":1.6,"release_interval":0.16,"aoe_radius":65.0,"impact_count":20,"impact_speed":80.0,"charge":1.2,"charge_radius":90.0},
	{"cast_mode":6,"projectile_count":1,"kind":1,"core_kind":1,"core_color":"ffe6b2","hot_color":"ffd27a","body_color":"dc793b","tail_color":"843e32","halo_color":"a74b22","speed":350.0,"charge":0.45,"attack_life":5.0,"bounce_count":3,"restitution":0.65,"size":1.4,"core_size":0.85,"lanes":2,"emission":75,"width":0.8,"halo":0.45,"spread":0.55,"curl":0.5,"lift":-35.0,"lifetime":0.65,"impact_style":1,"impact_count":18,"impact_speed":140.0,"impact_life":0.55,"aoe_radius":45.0},
	{"cast_mode":7,"projectile_count":1,"kind":5,"core_kind":3,"core_color":"e8f1d6","hot_color":"d5edb8","body_color":"73b996","tail_color":"385f72","halo_color":"397f70","speed":550.0,"charge":0.45,"field_radius":180.0,"attack_life":5.0,"fan_angle":55.0,"size":1.5,"core_size":0.9,"core_stretch":1.6,"core_spin":1.4,"lanes":1,"motif_rate":22,"tail_expansion":0.8,"ring_width":0.16,"width":1.2,"halo":0.4,"spread":0.12,"curl":0.3,"lifetime":0.85,"impact_count":16,"impact_life":0.45,"aoe_radius":42.0},
	{"cast_mode":8,"projectile_count":1,"kind":4,"core_kind":3,"core_color":"e2c99b","hot_color":"cbaa74","body_color":"926d48","tail_color":"43362f","halo_color":"80562b","speed":330.0,"charge":0.55,"ground_height":90.0,"ground_width":32.0,"ground_hold":0.35,"size":1.1,"lanes":2,"emission":45,"motif_rate":12,"width":0.8,"halo":0.25,"spread":0.45,"curl":0.3,"lifetime":0.6,"impact_style":3,"impact_count":18,"impact_speed":130.0,"impact_life":0.6,"aoe_radius":48.0},
	{"cast_mode":9,"projectile_count":3,"kind":2,"core_kind":0,"core_color":"edf5ff","hot_color":"cbdfff","body_color":"769fd7","tail_color":"405281","halo_color":"526da0","speed":750.0,"charge":0.7,"spawn_height":90.0,"scatter":200.0,"release_interval":0.18,"drift":1.5,"steering":1800.0,"size":1.1,"core_size":0.6,"lanes":2,"emission":95,"width":0.45,"halo":0.45,"spread":0.35,"curl":0.65,"flicker":0.75,"lifetime":0.35,"impact_count":22,"impact_speed":170.0,"impact_life":0.55,"aoe_radius":48.0},
	{"cast_mode":10,"projectile_count":10,"kind":3,"core_kind":2,"core_color":"ead5f3","hot_color":"cfa5e3","body_color":"8d63b6","tail_color":"3c305c","halo_color":"68468e","speed":240.0,"charge":0.7,"field_radius":150.0,"steering":1000.0,"attack_life":4.5,"size":0.9,"core_size":0.6,"lanes":1,"emission":50,"width":0.65,"halo":0.35,"spread":0.18,"curl":0.5,"lifetime":0.6,"core_spin":0.8,"impact_style":4,"impact_count":10,"impact_speed":70.0,"impact_life":0.65,"aoe_radius":38.0},
	{"cast_mode":11,"projectile_count":12,"field_radius":45.0,"kind":0,"core_kind":4,"core_color":"fff1c7","hot_color":"efd58a","body_color":"bcaa5c","tail_color":"52754d","halo_color":"8c8740","speed":300.0,"charge":0.55,"fan_angle":130.0,"drift":0.8,"steering":1100.0,"release_interval":0.04,"size":0.8,"core_size":0.55,"core_satellites":1,"core_orbit":0.55,"core_spin":0.7,"lanes":1,"emission":45,"width":0.55,"halo":0.35,"spread":0.25,"curl":0.6,"lifetime":0.55,"impact_count":8,"impact_speed":100.0,"impact_life":0.4,"aoe_radius":28.0},
	{"cast_mode":12,"projectile_count":1,"kind":4,"core_kind":1,"core_color":"d0b292","hot_color":"ba9871","body_color":"80654e","tail_color":"3c332d","halo_color":"6f5238","speed":300.0,"charge":0.55,"attack_life":5.0,"ground_width":48.0,"size":1.2,"core_size":1.0,"lanes":1,"emission":35,"motif_rate":10,"width":0.8,"halo":0.15,"opacity":0.75,"spread":0.3,"curl":0.2,"lift":-15.0,"lifetime":0.5,"tail_expansion":0.6,"impact_style":3,"impact_count":20,"impact_speed":130.0,"impact_life":0.55,"aoe_radius":46.0},
	{"cast_mode":13,"projectile_count":8,"kind":3,"core_kind":0,"core_color":"d8f4ed","hot_color":"b2e6de","body_color":"62bdb9","tail_color":"386c85","halo_color":"38858a","speed":490.0,"charge":0.7,"scatter":160.0,"release_interval":0.07,"attack_life":4.0,"ground_width":24.0,"size":0.95,"core_size":0.6,"lanes":1,"emission":45,"width":0.85,"halo":0.3,"opacity":0.8,"spread":0.18,"curl":0.35,"lift":-20.0,"lifetime":0.55,"impact_count":12,"impact_speed":100.0,"impact_life":0.45,"aoe_radius":32.0},
	{"cast_mode":14,"projectile_count":4,"kind":1,"core_kind":1,"core_color":"f2d8b4","hot_color":"e6b587","body_color":"b96f50","tail_color":"6d3d40","halo_color":"984c35","speed":260.0,"spawn_height":80.0,"scatter":180.0,"drift":1.0,"wind":40.0,"attack_life":5.0,"release_interval":0.15,"charge":0.6,"size":1.1,"core_size":0.7,"lanes":1,"emission":40,"width":0.7,"halo":0.25,"opacity":0.85,"spread":0.25,"curl":0.4,"lift":25.0,"lifetime":0.65,"impact_style":1,"impact_count":14,"impact_speed":110.0,"impact_life":0.55,"aoe_radius":36.0},
	{"cast_mode":15,"projectile_count":1,"kind":2,"core_kind":3,"core_color":"daf4ed","hot_color":"b2e7dc","body_color":"5ab6b1","tail_color":"32637d","halo_color":"337d86","speed":420.0,"steering":1500.0,"field_radius":190.0,"charge":0.5,"attack_life":4.0,"size":1.1,"core_size":0.75,"core_stretch":1.6,"lanes":1,"emission":50,"width":0.55,"flicker":0.35,"halo":0.25,"spread":0.12,"curl":0.3,"lifetime":0.4,"impact_count":16,"impact_speed":130.0,"impact_life":0.5,"aoe_radius":40.0},
	{"cast_mode":16,"projectile_count":10,"kind":3,"core_kind":2,"core_color":"f1d6e7","hot_color":"d8a8cc","body_color":"ae719f","tail_color":"553b6d","halo_color":"80517e","speed":200.0,"field_radius":170.0,"steering":1000.0,"charge":0.6,"attack_life":3.0,"size":0.8,"core_size":0.5,"lanes":1,"emission":40,"width":0.6,"halo":0.25,"opacity":0.8,"spread":0.15,"curl":0.4,"lifetime":0.5,"impact_style":4,"impact_count":8,"impact_speed":65.0,"impact_life":0.45,"aoe_radius":28.0},
	{"cast_mode":17,"projectile_count":6,"kind":3,"core_kind":3,"core_color":"e2ecd2","hot_color":"bedcba","body_color":"76afcc","tail_color":"a3ba69","halo_color":"4e8293","color_mode":1,"color_mix":0.85,"speed":330.0,"field_radius":45.0,"steering":1400.0,"fan_angle":35.0,"release_interval":0.0,"charge":0.55,"attack_life":4.0,"size":0.9,"core_size":0.6,"core_stretch":1.3,"lanes":2,"emission":40,"width":0.55,"halo":0.25,"spread":0.1,"curl":0.3,"lifetime":0.6,"impact_count":10,"impact_speed":90.0,"impact_life":0.45,"aoe_radius":30.0},
	{"cast_mode":18,"family_variant":0,"charge":0.55,"attack_life":2.2,"size":1.0,"core_size":0.6,"lanes":1,"emission":45,"width":0.7,"halo":0.25,"opacity":0.85,"spread":0.25,"curl":0.45,"lifetime":0.8,"impact_count":12,"impact_speed":120.0,"impact_life":0.5,"aoe_radius":38.0,"core_color":"fff0cb","hot_color":"ffd296","body_color":"dd813c","tail_color":"7e3e32","halo_color":"a75b28","kind":1,"core_kind":1,"speed":600.0,"fan_angle":18.0,"emit_duration":1.5,"emit_rate":64,"lift":100.0,"drag":0.7,"drift":0.7,"impact_style":1,"field_radius":120.0},
	{"cast_mode":18,"family_variant":1,"charge":0.55,"attack_life":2.7,"size":1.4,"core_size":0.6,"lanes":1,"emission":45,"width":1.4,"halo":0.25,"opacity":0.85,"spread":0.25,"curl":0.45,"lifetime":1.1,"impact_count":12,"impact_speed":120.0,"impact_life":0.5,"aoe_radius":38.0,"core_color":"f2e0ae","hot_color":"dcbc7b","body_color":"b7754c","tail_color":"633d43","halo_color":"84502e","kind":4,"core_kind":1,"speed":470.0,"fan_angle":48.0,"emit_duration":1.6,"emit_rate":64,"lift":130.0,"drag":1.2,"drift":1.1,"tail_expansion":1.3,"impact_style":1,"field_radius":150.0},
	{"cast_mode":18,"family_variant":2,"charge":0.55,"attack_life":2.2,"size":1.0,"core_size":0.6,"lanes":1,"emission":45,"width":0.7,"halo":0.25,"opacity":0.85,"spread":0.25,"curl":0.45,"lifetime":0.75,"impact_count":12,"impact_speed":120.0,"impact_life":0.5,"aoe_radius":38.0,"core_color":"fff1da","hot_color":"ffd5a9","body_color":"d78d6d","tail_color":"714953","halo_color":"a35d4b","kind":1,"core_kind":1,"speed":650.0,"fan_angle":15.0,"emit_duration":1.8,"emit_rate":72,"pulse_count":3,"lift":85.0,"drag":0.65,"drift":0.5,"impact_style":1,"field_radius":110.0},
	{"cast_mode":19,"family_variant":0,"charge":0.55,"attack_life":3.0,"size":1.0,"core_size":0.6,"lanes":1,"emission":45,"width":0.7,"halo":0.25,"opacity":0.85,"spread":0.25,"curl":0.45,"lifetime":0.8,"impact_count":8,"impact_speed":120.0,"impact_life":0.5,"aoe_radius":25.0,"core_color":"e0f4f0","hot_color":"bde8df","body_color":"71b7be","tail_color":"3b6486","halo_color":"408992","kind":3,"core_kind":0,"speed":500.0,"fan_angle":8.0,"emit_duration":1.5,"emit_rate":48,"surface_friction":0.8,"drag":0.3,"ground_hold":1.8,"ground_width":28.0},
	{"cast_mode":19,"family_variant":1,"charge":0.55,"attack_life":2.6,"size":0.7,"core_size":0.6,"lanes":1,"emission":45,"width":0.7,"halo":0.25,"opacity":0.85,"spread":0.25,"curl":0.45,"lifetime":1.0,"impact_count":4,"impact_speed":120.0,"impact_life":0.5,"aoe_radius":22.0,"core_color":"e2f1f3","hot_color":"c0dfe5","body_color":"8ebbc5","tail_color":"57788f","halo_color":"719ca7","kind":4,"core_kind":0,"speed":380.0,"fan_angle":55.0,"emit_duration":1.8,"emit_rate":65,"surface_friction":1.2,"drag":1.5,"tail_expansion":0.7,"ground_hold":0.5,"ground_width":26.0},
	{"cast_mode":19,"family_variant":2,"charge":0.55,"attack_life":3.5,"size":1.3,"core_size":0.6,"lanes":1,"emission":45,"width":0.7,"halo":0.25,"opacity":0.85,"spread":0.25,"curl":0.45,"lifetime":1.0,"impact_count":10,"impact_speed":120.0,"impact_life":0.5,"aoe_radius":30.0,"core_color":"e7ddc4","hot_color":"c8bc8c","body_color":"979567","tail_color":"4a6154","halo_color":"6e7a52","kind":4,"core_kind":1,"speed":460.0,"fan_angle":10.0,"emit_duration":1.6,"emit_rate":30,"surface_friction":2.0,"drag":0.5,"ground_hold":2.4,"impact_style":3,"ground_width":36.0},
	{"cast_mode":20,"family_variant":0,"charge":0.55,"attack_life":5.0,"size":1.0,"core_size":0.6,"lanes":1,"emission":45,"width":0.7,"halo":0.25,"opacity":0.85,"spread":0.25,"curl":0.45,"lifetime":0.35,"impact_count":8,"impact_speed":120.0,"impact_life":0.5,"aoe_radius":38.0,"core_color":"f0e5fa","hot_color":"dcb4ed","body_color":"a97bc5","tail_color":"554a82","halo_color":"80639e","kind":2,"core_kind":3,"emit_duration":1.9,"sweep_rate":85.0,"fan_angle":70.0,"field_radius":140.0,"ground_width":14.0,"flicker":0.35,"speed":600.0,"pulse_count":3},
	{"cast_mode":20,"family_variant":1,"charge":0.55,"attack_life":5.0,"size":1.0,"core_size":0.6,"lanes":1,"emission":45,"width":0.7,"halo":0.25,"opacity":0.85,"spread":0.25,"curl":0.45,"lifetime":0.4,"impact_count":6,"impact_speed":120.0,"impact_life":0.5,"aoe_radius":38.0,"core_color":"e6f5e7","hot_color":"b6dfbe","body_color":"6eaf9f","tail_color":"416b82","halo_color":"578a7d","kind":2,"core_kind":3,"emit_duration":1.9,"sweep_rate":95.0,"fan_angle":85.0,"field_radius":140.0,"ground_width":12.0,"flicker":0.25},
	{"cast_mode":20,"family_variant":2,"charge":0.55,"attack_life":5.0,"size":1.0,"core_size":0.6,"lanes":1,"emission":45,"width":0.7,"halo":0.25,"opacity":0.85,"spread":0.25,"curl":0.45,"lifetime":0.3,"impact_count":14,"impact_speed":120.0,"impact_life":0.5,"aoe_radius":38.0,"core_color":"ffeed5","hot_color":"e9cb93","body_color":"c19e5d","tail_color":"775d48","halo_color":"9c793d","kind":2,"core_kind":3,"emit_duration":1.8,"sweep_rate":0.0,"pulse_count":4,"fan_angle":0.0,"field_radius":110.0,"ground_width":20.0,"flicker":0.5},
	{"cast_mode":21,"family_variant":0,"charge":0.55,"attack_life":5.0,"size":1.0,"core_size":0.6,"lanes":1,"emission":45,"width":0.7,"halo":0.25,"opacity":0.85,"spread":0.25,"curl":0.45,"lifetime":0.35,"impact_count":8,"impact_speed":120.0,"impact_life":0.4,"aoe_radius":38.0,"core_color":"eef4ff","hot_color":"c8d9f8","body_color":"83a5da","tail_color":"485c8c","halo_color":"5d7ba8","kind":2,"core_kind":0,"chain_hops":5,"field_radius":130.0,"release_interval":0.12,"flicker":0.65},
	{"cast_mode":21,"family_variant":1,"charge":0.55,"attack_life":5.0,"size":1.0,"core_size":0.6,"lanes":1,"emission":45,"width":0.7,"halo":0.25,"opacity":0.85,"spread":0.25,"curl":0.45,"lifetime":0.4,"impact_count":6,"impact_speed":120.0,"impact_life":0.4,"aoe_radius":38.0,"core_color":"f1e7ff","hot_color":"d6b9ec","body_color":"ac88c6","tail_color":"624f87","halo_color":"8868a1","kind":2,"core_kind":0,"chain_hops":7,"field_radius":165.0,"release_interval":0.1,"flicker":0.75},
	{"cast_mode":21,"family_variant":2,"charge":0.55,"attack_life":5.0,"size":1.0,"core_size":0.6,"lanes":1,"emission":45,"width":0.7,"halo":0.25,"opacity":0.85,"spread":0.25,"curl":0.45,"lifetime":0.45,"impact_count":8,"impact_speed":120.0,"impact_life":0.5,"aoe_radius":38.0,"core_color":"e6f2eb","hot_color":"b8ddd6","body_color":"7eb8b5","tail_color":"466579","halo_color":"5c8b94","kind":2,"core_kind":0,"chain_hops":6,"field_radius":145.0,"release_interval":0.14,"arm_delay":0.35,"pulse_count":3,"flicker":0.55},
	{"cast_mode":22,"family_variant":0,"charge":0.55,"attack_life":5.0,"size":1.0,"core_size":0.6,"lanes":1,"emission":45,"width":0.7,"halo":0.25,"opacity":0.85,"spread":0.25,"curl":0.45,"lifetime":0.65,"impact_count":22,"impact_speed":120.0,"impact_life":0.5,"aoe_radius":60.0,"core_color":"f3ddbf","hot_color":"e0b78b","body_color":"b17e5c","tail_color":"6b4b42","halo_color":"8d5d3d","kind":1,"core_kind":1,"projectile_count":3,"speed":430.0,"fan_angle":28.0,"release_interval":0.16,"arm_delay":0.6,"ground_hold":0.8,"scatter":100.0,"impact_style":1,"arc_height":90.0,"split_delay":0.7},
	{"cast_mode":22,"family_variant":1,"charge":0.55,"attack_life":5.0,"size":0.85,"core_size":0.6,"lanes":1,"emission":45,"width":0.7,"halo":0.25,"opacity":0.85,"spread":0.25,"curl":0.45,"lifetime":0.65,"impact_count":14,"impact_speed":120.0,"impact_life":0.5,"aoe_radius":50.0,"core_color":"e8edd3","hot_color":"c8d3a3","body_color":"95b47d","tail_color":"506f64","halo_color":"719355","kind":4,"core_kind":1,"projectile_count":3,"speed":430.0,"fan_angle":50.0,"release_interval":0.16,"arm_delay":0.35,"ground_hold":1.8,"scatter":100.0,"drag":1.2,"impact_style":4,"arc_height":90.0,"field_radius":145.0},
	{"cast_mode":22,"family_variant":2,"charge":0.55,"attack_life":5.0,"size":1.0,"core_size":0.6,"lanes":1,"emission":45,"width":0.7,"halo":0.25,"opacity":0.85,"spread":0.25,"curl":0.45,"lifetime":0.65,"impact_count":18,"impact_speed":120.0,"impact_life":0.5,"aoe_radius":55.0,"core_color":"f2d9cd","hot_color":"dcac98","body_color":"ba7f70","tail_color":"6d4958","halo_color":"955d59","kind":1,"core_kind":3,"projectile_count":2,"speed":430.0,"fan_angle":20.0,"release_interval":0.16,"arm_delay":0.45,"pulse_count":4,"ground_hold":0.7,"scatter":100.0,"impact_style":1,"arc_height":90.0,"split_delay":0.65,"bounce_count":5},
	{"cast_mode":23,"family_variant":0,"charge":0.55,"attack_life":5.0,"size":0.8,"core_size":0.6,"lanes":1,"emission":45,"width":0.7,"halo":0.25,"opacity":0.85,"spread":0.25,"curl":0.45,"lifetime":0.5,"impact_count":8,"impact_speed":120.0,"impact_life":0.5,"aoe_radius":38.0,"core_color":"edf1dd","hot_color":"d4deb3","body_color":"a6bb7c","tail_color":"557d72","halo_color":"7b995d","kind":3,"core_kind":4,"projectile_count":6,"field_radius":90.0,"speed":360.0,"steering":1400.0,"arm_delay":0.85,"release_interval":0.12,"core_satellites":1,"core_orbit":0.5},
	{"cast_mode":23,"family_variant":1,"charge":0.55,"attack_life":5.0,"size":0.8,"core_size":0.6,"lanes":1,"emission":45,"width":0.7,"halo":0.25,"opacity":0.85,"spread":0.25,"curl":0.45,"lifetime":0.6,"impact_count":8,"impact_speed":120.0,"impact_life":0.5,"aoe_radius":38.0,"core_color":"e0edf4","hot_color":"b7d4e2","body_color":"7aafc3","tail_color":"505e85","halo_color":"65899f","kind":3,"core_kind":3,"projectile_count":8,"field_radius":110.0,"speed":400.0,"steering":1550.0,"arm_delay":1.1,"release_interval":0.1,"core_spin":0.8},
	{"cast_mode":23,"family_variant":2,"charge":0.55,"attack_life":5.0,"size":0.75,"core_size":0.6,"lanes":1,"emission":45,"width":0.7,"halo":0.25,"opacity":0.85,"spread":0.25,"curl":0.45,"lifetime":0.55,"impact_count":8,"impact_speed":120.0,"impact_life":0.5,"aoe_radius":38.0,"core_color":"f0e3f2","hot_color":"d8b9d7","body_color":"ae8cb6","tail_color":"655a88","halo_color":"8c71a1","kind":0,"core_kind":4,"projectile_count":10,"field_radius":125.0,"speed":430.0,"steering":1700.0,"arm_delay":1.25,"release_interval":0.0,"core_satellites":1,"core_orbit":0.45},
	{"cast_mode":24,"family_variant":0,"charge":0.55,"attack_life":5.0,"size":0.9,"core_size":0.6,"lanes":1,"emission":45,"width":0.5,"halo":0.25,"opacity":0.85,"spread":0.25,"curl":0.45,"lifetime":0.45,"impact_count":8,"impact_speed":120.0,"impact_life":0.5,"aoe_radius":38.0,"core_color":"e8f0ed","hot_color":"c3ddd8","body_color":"86b8bc","tail_color":"426d87","halo_color":"5e969f","kind":2,"core_kind":3,"projectile_count":6,"speed":560.0,"restitution":0.8,"bounce_count":4,"fan_angle":65.0,"core_stretch":1.5,"impact_style":2,"release_interval":0.04},
	{"cast_mode":24,"family_variant":1,"charge":0.55,"attack_life":5.0,"size":1.4,"core_size":1.0,"lanes":1,"emission":45,"width":0.9,"halo":0.25,"opacity":0.85,"spread":0.25,"curl":0.45,"lifetime":0.6,"impact_count":16,"impact_speed":120.0,"impact_life":0.5,"aoe_radius":38.0,"core_color":"f0e4cc","hot_color":"dcc09b","body_color":"b78f6b","tail_color":"695447","halo_color":"9a724b","kind":4,"core_kind":1,"projectile_count":1,"speed":650.0,"restitution":0.85,"bounce_count":5,"fan_angle":0.0,"impact_style":3},
	{"cast_mode":24,"family_variant":2,"charge":0.55,"attack_life":5.0,"size":0.9,"core_size":0.6,"lanes":1,"emission":45,"width":0.65,"halo":0.25,"opacity":0.85,"spread":0.25,"curl":0.45,"lifetime":0.55,"impact_count":10,"impact_speed":120.0,"impact_life":0.5,"aoe_radius":38.0,"core_color":"f0dbdf","hot_color":"ddb0be","body_color":"b982a3","tail_color":"655078","halo_color":"976687","kind":1,"core_kind":3,"projectile_count":4,"speed":600.0,"restitution":0.75,"bounce_count":4,"fan_angle":80.0,"pulse_count":3,"impact_style":2,"release_interval":0.06},
	{"cast_mode":25,"family_variant":0,"charge":0.55,"attack_life":2.5,"size":0.7,"core_size":0.45,"lanes":1,"emission":45,"width":0.7,"halo":0.25,"opacity":0.85,"spread":0.25,"curl":0.45,"lifetime":0.45,"impact_count":6,"impact_speed":120.0,"impact_life":0.5,"aoe_radius":38.0,"core_color":"f2ebce","hot_color":"ddcb98","body_color":"bdad6c","tail_color":"607a66","halo_color":"938749","kind":1,"core_kind":1,"speed":330.0,"emit_duration":1.8,"emit_rate":28,"sweep_rate":200.0,"fan_angle":90.0,"drift":0.15},
	{"cast_mode":25,"family_variant":1,"charge":0.55,"attack_life":2.7,"size":0.7,"core_size":0.45,"lanes":1,"emission":45,"width":0.7,"halo":0.25,"opacity":0.85,"spread":0.25,"curl":0.45,"lifetime":0.5,"impact_count":6,"impact_speed":120.0,"impact_life":0.5,"aoe_radius":38.0,"core_color":"e7e4f4","hot_color":"c3bbe4","body_color":"9697ce","tail_color":"505d8e","halo_color":"7375a6","kind":3,"core_kind":3,"speed":300.0,"emit_duration":1.9,"emit_rate":20,"sweep_rate":180.0,"fan_angle":0.0,"color_mode":1,"color_mix":0.4},
	{"cast_mode":25,"family_variant":2,"charge":0.55,"attack_life":3.3,"size":0.7,"core_size":0.45,"lanes":1,"emission":45,"width":0.7,"halo":0.25,"opacity":0.85,"spread":0.25,"curl":0.45,"lifetime":0.55,"impact_count":6,"impact_speed":120.0,"impact_life":0.5,"aoe_radius":38.0,"core_color":"e5f0de","hot_color":"bfdfb4","body_color":"88b89e","tail_color":"486f7a","halo_color":"638f76","kind":0,"core_kind":4,"speed":420.0,"emit_duration":1.7,"emit_rate":24,"sweep_rate":220.0,"initial_time":0.45,"steering":1500.0,"fan_angle":0.0,"core_satellites":1,"drift":0.25},
	{"cast_mode":26,"family_variant":0,"charge":0.55,"attack_life":5.0,"size":0.9,"core_size":0.6,"lanes":1,"emission":45,"width":0.7,"halo":0.25,"opacity":0.85,"spread":0.25,"curl":0.45,"lifetime":0.8,"impact_count":8,"impact_speed":120.0,"impact_life":0.5,"aoe_radius":40.0,"core_color":"e2f0e7","hot_color":"bdddcf","body_color":"79b2ad","tail_color":"406c7c","halo_color":"528c86","kind":3,"core_kind":0,"speed":390.0,"emit_duration":1.6,"emit_rate":28,"surface_friction":0.65,"ground_width":44.0,"ground_hold":1.8,"projectile_count":1,"ground_height":75.0},
	{"cast_mode":26,"family_variant":1,"charge":0.55,"attack_life":5.0,"size":0.9,"core_size":0.6,"lanes":1,"emission":45,"width":0.7,"halo":0.25,"opacity":0.85,"spread":0.25,"curl":0.45,"lifetime":0.85,"impact_count":10,"impact_speed":120.0,"impact_life":0.5,"aoe_radius":42.0,"core_color":"f4dfbd","hot_color":"dfb37c","body_color":"b77c4d","tail_color":"67473e","halo_color":"9b6434","kind":1,"core_kind":1,"speed":360.0,"emit_duration":2.0,"emit_rate":26,"surface_friction":0.75,"ground_width":40.0,"ground_hold":2.0,"lift":75.0,"impact_style":1,"projectile_count":1,"pulse_count":3},
	{"cast_mode":26,"family_variant":2,"charge":0.55,"attack_life":5.0,"size":1.0,"core_size":0.6,"lanes":1,"emission":45,"width":0.7,"halo":0.25,"opacity":0.85,"spread":0.25,"curl":0.45,"lifetime":0.9,"impact_count":10,"impact_speed":120.0,"impact_life":0.5,"aoe_radius":45.0,"core_color":"edf4ef","hot_color":"cde8e8","body_color":"91c3cf","tail_color":"577596","halo_color":"709cae","kind":2,"core_kind":3,"speed":300.0,"emit_duration":2.5,"emit_rate":24,"surface_friction":0.8,"ground_width":50.0,"ground_hold":2.5,"impact_style":2,"projectile_count":1,"ground_height":90.0}
]

static func defaults(index: int = 0) -> Dictionary:
	var p := {"kind":0,"core_kind":0,"color_mode":0,"hurl":false,"seed":56137,
		"cast_mode":0,"family_variant":0,"split_when":1,"child_homing":true,"ground_style":0,"impact_style":0,
		"core_color":"bffaff","hot_color":"52ebff","body_color":"14b3ff","tail_color":"0840cc","halo_color":"0630d9"}
	for group in GROUPS.values():
		for row in group: p[row[0]] = float(row[5])
	p.merge(OVERRIDES[clampi(index,0,NAMES.size()-1)],true)
	return p

static func sanitize(raw: Dictionary) -> Dictionary:
	var p := defaults()
	for group in GROUPS.values():
		for row in group:
			var value = raw.get(row[0],p[row[0]])
			if (value is float or value is int) and is_finite(float(value)):
				p[row[0]]=clampf(float(value),row[2],row[3])
	for key in COLORS:
		if raw.get(key) is String and Color.html_is_valid(raw[key]): p[key]=Color(raw[key]).to_html(false)
	for key in ["kind","core_kind","color_mode","seed","cast_mode","family_variant","split_when","ground_style","impact_style"]:
		if (raw.get(key) is float or raw.get(key) is int) and is_finite(float(raw[key])): p[key]=clampi(int(raw[key]),0,2147483646)
	p.kind=clampi(p.kind,0,TAILS.size()-1)
	p.core_kind=clampi(p.core_kind,0,CORES.size()-1)
	p.color_mode=clampi(p.color_mode,0,3)
	p.cast_mode=clampi(p.cast_mode,0,CASTS.size()-1)
	p.family_variant=clampi(p.family_variant,0,2)
	p.split_when=clampi(p.split_when,0,SPLITS.size()-1)
	p.ground_style=clampi(p.ground_style,0,GROUNDS.size()-1)
	p.impact_style=clampi(p.impact_style,0,IMPACTS.size()-1)
	p.child_homing=raw.get("child_homing",true)==true
	p.hurl=raw.get("hurl",false)==true
	return p

static func color(p: Dictionary, age: float, lane: float, clock: float) -> Color:
	var a := pow(clampf(age,0,1),float(p.gradient_bias))
	var c := Color(p.body_color).lerp(Color(p.tail_color),a*0.5)
	c=c.lerp(Color(p.hot_color),exp(-a*10)*0.8)
	if p.color_mode==1:
		c=c.lerp(Color(p.body_color).lerp(Color(p.tail_color),fposmod(lane*0.618,1)),p.color_mix)
	elif p.color_mode==2:
		c=c.lerp(Color(p.hot_color).lerp(Color(p.tail_color),0.5+0.5*sin((a*1.8+clock*p.cycle_speed)*TAU)),p.color_mix)
	elif p.color_mode==3:
		c=c.lerp(Color.from_hsv(fposmod(clock*p.cycle_speed+a*p.hue_spread+lane*0.12,1),0.78,1),p.color_mix)
	return grade(c,p)

static func grade(c: Color, p: Dictionary) -> Color:
	var gray := c.r*0.2126+c.g*0.7152+c.b*0.0722
	var v := Vector3(gray,gray,gray).lerp(Vector3(c.r,c.g,c.b),p.saturation)
	v=(v-Vector3.ONE*0.18)*float(p.contrast)+Vector3.ONE*0.18
	v*=pow(2,float(p.exposure))
	return Color(maxf(0,v.x),maxf(0,v.y),maxf(0,v.z),c.a)
