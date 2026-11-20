extends Node3D
## Starlane Frontier: local-sector flight/combat and persistent hangar fitting.
const PauseMenu=preload("res://scripts/encounter_pause_menu.gd")
const CENTERS=[Vector3(1000,0,1000),Vector3(7000,0,1000),Vector3(13000,0,1000)]
const ROUTES={"0:1":20,"1:0":20,"1:2":25,"2:1":25}
const PAINTS={"cyan":Color("44bfc9"),"cobalt":Color("516fc9"),"amber":Color("d89a45"),"ivory":Color("cbd5d8")}
@export var save_slot:String="starlane_frontier"
var ai_enabled:bool=true
var ready_to_play:bool=false
var transitioning:bool=false
var docked:bool=true
var sector:int=0
var credits:int=450
var owned:Array=[]
var paint:String="cyan"
var cargo:bool=false
var relay_online:bool=false
var completed:bool=false
var rewards:Array[bool]=[false,false,false,false]
var jump_destination:int=-1
var jump_remaining:float=0
var target_index:int=-1
var lock_seconds:float=0
var manager:SKEntityManager
var streamer:CellStreamer
var player:SKEntity
var ship:StarshipComponent
var enemies:Array[SKEntity]=[]
var body:CharacterBody3D
var camera:Camera3D
var enemy_bodies:Dictionary={}
var hurtboxes:Dictionary={}
var pause_menu:Control
var _projectiles:Node3D
var _model:Node3D
var _held:Dictionary={}
var _fire_held:bool=false
var _enemy_timers:Dictionary={}
var _hud:Label
var _message:String="Fit your ship, launch with E, then use M to plot a jump to the belt."
var _overlay:PanelContainer
var _overlay_kind:String=""
var _beam:MeshInstance3D
var _beam_time:float=0
var _impact_cooldown:float=0
var _baseline:Dictionary

func _ready() -> void:
	name="StarlaneFrontier";add_to_group("savegame_other");SaveSystem._snapshot={}
	GameInfo.world=&"starlane_frontier";GameInfo.is_loading=false
	manager=SKEntityManager.new();add_child(manager)
	player=_actor("flight_player",CENTERS[0]+Vector3(0,0,28),false)
	ship=player.get_node("StarshipComponent")
	owned=StarshipLoadout.STARTER.values().duplicate()
	ship.hit_received.connect(_cancel_jump)
	for i in 4:
		var actor:=_actor("flight_pirate_%d"%i,CENTERS[1+i/2]+Vector3(-70 if i%2==0 else 80,0 if i%2==0 else 20,-160 if i%2==0 else -280),true)
		actor.get_node("StarshipComponent").destroyed.connect(_enemy_destroyed.bind(i));enemies.append(actor)
	body=_make_body(player,false);camera=Camera3D.new();camera.position=Vector3(0,8,25);camera.rotation.x=-0.14;camera.far=3000;camera.current=true;body.add_child(camera)
	_model=body.get_node("Model");GameInfo.world_origin=body
	_projectiles=Node3D.new();add_child(_projectiles)
	_beam=MeshInstance3D.new();_beam.mesh=BoxMesh.new();_beam.visible=false
	var beam_mat:=StandardMaterial3D.new();beam_mat.albedo_color=Color("64e5ef");beam_mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED;_beam.material_override=beam_mat;add_child(_beam)
	_make_world();_make_ui()
	streamer=CellStreamer.new();add_child(streamer)
	var world:=WorldspaceDefinition.new();world.id=&"starlane_frontier";world.cell_size=2000;world.active_radius=0;world.preload_radius=0
	for i in 3:
		var cell:=CellDefinition.new();cell.id=StringName("flight_%d"%i);cell.grid_position=Vector2i(i*3,0);cell.scene_path="res://space_cell.tscn";world.cells.append(cell)
	streamer.start(world)
	await _mount_sector(0,false)
	_baseline={"schema_version":SaveSystem.SAVE_SCHEMA_VERSION,"entity_data":{},"game_info":{},"other_data":{},"removed_entities":[]}
	for actor:SKEntity in manager.entities.values():_baseline.entity_data[str(actor.name)]=actor.save()
	for info:Node in get_tree().get_nodes_in_group("savegame_gameinfo"):_baseline.game_info[str(info.name)]=info.save().duplicate(true)
	_baseline.other_data[str(name)]=save()
	ready_to_play=true;_open_overlay("hangar");_update_hud()

func _actor(id:String,pos:Vector3,pirate:bool) -> SKEntity:
	var actor:=SKEntity.new();actor.name=id;actor.form_id=&"starship";actor.world="starlane_frontier";actor.position=pos
	var state:=StarshipComponent.new()
	if pirate:state.hull_scale=0.75;state.shield_scale=0.6;state.damage_scale=0.5;state.missiles=2
	actor.add_child(state);actor.add_child(DamageableComponent.new());actor.add_child(CombatantComponent.new());manager._add_entity_raw(actor)
	return actor
func _box(parent:Node3D,pos:Vector3,size:Vector3,color:Color) -> void:
	var mesh:=MeshInstance3D.new();mesh.position=pos;mesh.mesh=BoxMesh.new();mesh.mesh.size=size
	var material:=StandardMaterial3D.new();material.albedo_color=color;mesh.material_override=material;parent.add_child(mesh)
func _make_body(actor:SKEntity,pirate:bool) -> CharacterBody3D:
	var puppet:=CharacterBody3D.new();puppet.motion_mode=CharacterBody3D.MOTION_MODE_FLOATING;puppet.position=actor.position;puppet.collision_layer=8 if pirate else 2;puppet.collision_mask=1|2|8
	var collision:=CollisionShape3D.new();collision.shape=SphereShape3D.new();collision.shape.radius=4;puppet.add_child(collision)
	var model:=Node3D.new();model.name="Model";puppet.add_child(model)
	_draw_ship(model,Color("b96359") if pirate else PAINTS[paint],actor.get_node("StarshipComponent"))
	add_child(puppet)
	var hurt:=SKHurtbox.new();hurt.owner_entity_ref=actor.name;hurt.collision_layer=4;hurt.collision_mask=0
	var shape:=CollisionShape3D.new();shape.shape=SphereShape3D.new();shape.shape.radius=4.5;hurt.add_child(shape);puppet.add_child(hurt);hurtboxes[actor.name]=hurt
	return puppet
func _draw_ship(model:Node3D,color:Color,state:StarshipComponent) -> void:
	for child in model.get_children():model.remove_child(child);child.queue_free()
	_box(model,Vector3.ZERO,Vector3(5,2,12),color)
	_box(model,Vector3(0,-0.5,1),Vector3(17,0.6,5),color.darkened(0.15))
	_box(model,Vector3(0,1.3,-2),Vector3(3,1.4,4),Color("294e6b"))
	for x in [-2,2]:_box(model,Vector3(x,0,6),Vector3(1.5,1.3,1),Color("5ce0f0"))
	_box(model,Vector3(0,0,-7),Vector3(1.5 if state.loadout.fitted.weapon=="heavy_lance" else 0.5,0.7,4),Color("c2d3dd"))
	if state.loadout.fitted.hull=="reinforced_frame":
		for x in [-3,3]:_box(model,Vector3(x,0,0),Vector3(1,3,9),color.lightened(0.25))
func _make_world() -> void:
	var world:=WorldEnvironment.new();world.environment=Environment.new();world.environment.background_mode=Environment.BG_COLOR;world.environment.background_color=Color("02040d");world.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR;world.environment.ambient_light_color=Color("99b4d7");world.environment.ambient_light_energy=0.7;add_child(world)
	var sun:=DirectionalLight3D.new();sun.rotation_degrees=Vector3(-35,-25,0);sun.light_energy=1.2;add_child(sun)
func _can_act() -> bool:return ready_to_play and not transitioning and not get_tree().paused and not ship.dead
func _can_pilot() -> bool:return _can_act() and not docked and jump_destination<0 and not _overlay.visible
func _reset_input() -> void:_held.clear();_fire_held=false
func _sync_mouse() -> void:
	if DisplayServer.get_name()!="headless":Input.mouse_mode=Input.MOUSE_MODE_VISIBLE if docked or _overlay.visible or get_tree().paused else Input.MOUSE_MODE_CAPTURED

func flight_step(thrust:Vector3,boost:bool,brake:bool,delta:float) -> void:
	if not _can_act() or docked or jump_destination>=0 or not thrust.is_finite() or not is_finite(delta) or delta<=0:return
	var powered:bool=boost and ship.spend_energy(35*delta)
	var old_speed:float=ship.velocity.length()
	var max_speed:float=ship.stats.boost_speed if powered else maxf(ship.stats.speed,old_speed-ship.stats.acceleration*delta)
	ship.velocity+=body.global_basis*thrust.limit_length(1)*ship.stats.acceleration*(2.5 if powered else 1.0)*delta
	ship.velocity=ship.velocity.limit_length(max_speed)
	if brake:ship.velocity=ship.velocity.move_toward(Vector3.ZERO,55*delta)
	elif thrust.is_zero_approx():ship.velocity=ship.velocity.move_toward(Vector3.ZERO,4*delta)
	body.velocity=ship.velocity
	var before:Vector3=body.velocity
	body.move_and_slide();ship.velocity=body.velocity;player.position=body.position;ship.attitude=body.rotation
	if _impact_cooldown<=0:
		for i in body.get_slide_collision_count():
			var impact:float=maxf(0,-before.dot(body.get_slide_collision(i).get_normal()))
			if impact>6:ship.apply_damage((impact-6)*1.5);_impact_cooldown=0.4;break
	if body.position.distance_to(CENTERS[sector])>1400:
		body.position=CENTERS[sector]+(body.position-CENTERS[sector]).normalized()*1390;ship.velocity=Vector3.ZERO;player.position=body.position;_message="Sector boundary. Use M for inter-sector travel."

func _physics_process(delta:float) -> void:
	if not ready_to_play or transitioning:return
	_beam_time=maxf(0,_beam_time-delta);_beam.visible=_beam_time>0;_impact_cooldown=maxf(0,_impact_cooldown-delta)
	if _can_act():
		for actor:SKEntity in manager.entities.values():actor.get_node("StarshipComponent").step(delta)
		if jump_destination>=0:_step_jump(delta)
		elif not docked:
			var thrust:=Vector3(float(_held.has(KEY_D))-float(_held.has(KEY_A)),float(_held.has(KEY_R))-float(_held.has(KEY_F)),float(_held.has(KEY_S))-float(_held.has(KEY_W)))
			flight_step(Vector3.ZERO if _overlay.visible else thrust,_held.has(KEY_SHIFT) and not _overlay.visible,_held.has(KEY_SPACE) or _overlay.visible,delta)
			if _can_pilot():body.rotate_object_local(Vector3.BACK,(float(_held.has(KEY_Z))-float(_held.has(KEY_C)))*1.3*delta)
			_step_lock(delta)
			if _fire_held and _can_pilot():fire_primary()
		if ai_enabled and not docked:_step_enemies(delta)
	else:_reset_input()
	_update_hud()

func _action(damage:float,range_value:float) -> CombatAction:
	var action:=CombatAction.new();action.action_type=CombatAction.ActionType.RANGED;action.crit_chance=0;action.hitscan_range=range_value;action.base_damage.assign({&"energy":damage});return action
func _exclude(puppet:CharacterBody3D,actor:SKEntity) -> Array[RID]:return [puppet.get_rid(),hurtboxes[actor.name].get_rid()]
func _aim_point() -> Vector3:
	var origin:Vector3=camera.global_position;var end:Vector3=origin-camera.global_basis.z*1200
	var query:=PhysicsRayQueryParameters3D.create(origin,end,1|2|4|8,_exclude(body,player));query.collide_with_areas=true
	var hit:=get_world_3d().direct_space_state.intersect_ray(query)
	return hit.position if not hit.is_empty() else end
func fire_primary() -> bool:
	if not _can_pilot() or not ship.try_fire():return false
	var direction:Vector3=(_aim_point()-body.position).normalized()
	var action:=_action(ship.stats.damage,ship.stats.range)
	HitPipeline.resolve_hitscan(get_world_3d().direct_space_state,body.position,direction,action,str(player.name),StringName(ship.loadout.fitted.weapon),_exclude(body,player))
	var query:=PhysicsRayQueryParameters3D.create(body.position,body.position+direction*ship.stats.range,1|2|4|8,_exclude(body,player));query.collide_with_areas=true
	var hit:=get_world_3d().direct_space_state.intersect_ray(query)
	var end:Vector3=hit.position if not hit.is_empty() else body.position+direction*ship.stats.range
	_beam.mesh.size=Vector3(0.3,0.3,maxf(0.1,body.position.distance_to(end)));_beam.position=body.position.lerp(end,0.5)
	if _beam.position.distance_to(end)>0.01:_beam.look_at(end,Vector3.UP if absf(direction.dot(Vector3.UP))<0.99 else Vector3.RIGHT)
	_beam_time=0.08
	return true
func _target() -> SKEntity:
	if target_index<0 or target_index>=enemies.size():return null
	var actor:SKEntity=enemies[target_index]
	return actor if target_index/2+1==sector and not actor.get_node("StarshipComponent").dead else null
func cycle_target() -> void:
	if not _can_act():return
	for offset in range(1,enemies.size()+1):
		var index:int=(target_index+offset)%enemies.size()
		if index/2+1==sector and not enemies[index].get_node("StarshipComponent").dead:target_index=index;lock_seconds=0;return
	target_index=-1;lock_seconds=0
func _step_lock(delta:float) -> void:
	var target:SKEntity=_target()
	if target==null or target.position.distance_to(body.position)>900:lock_seconds=0;return
	var query:=PhysicsRayQueryParameters3D.create(body.position,target.position,1|2|4|8,_exclude(body,player));query.collide_with_areas=true
	var hit:=get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty() and (hit.collider==enemy_bodies.get(target.name) or hit.collider==hurtboxes.get(target.name)):lock_seconds=minf(1,lock_seconds+delta)
	else:lock_seconds=0
func fire_missile() -> bool:
	var target:SKEntity=_target()
	if not _can_pilot() or target==null or lock_seconds<1 or not ship.try_missile():return false
	_launch_missile(player,body,target)
	return true
func _launch_missile(actor:SKEntity,puppet:CharacterBody3D,target:SKEntity) -> void:
	var missile:=StarshipMissile.new();missile.speed=180;missile.lifetime=7;missile.target_ref=target.name
	missile.launch(_action(50*actor.get_node("StarshipComponent").damage_scale,1000),str(actor.name),target.position-puppet.position,_exclude(puppet,actor),&"guided_missile")
	_box(missile,Vector3.ZERO,Vector3(0.8,0.8,3),Color("edb95e"));_projectiles.add_child(missile);missile.global_position=puppet.global_position
func _step_enemies(delta:float) -> void:
	if not _can_act():return
	for index in range(maxi(0,(sector-1)*2),mini(enemies.size(),sector*2)):
		if sector==0:break
		var actor:SKEntity=enemies[index];var state:StarshipComponent=actor.get_node("StarshipComponent")
		if state.dead or not enemy_bodies.has(actor.name):continue
		var puppet:CharacterBody3D=enemy_bodies[actor.name];var offset:Vector3=body.position-puppet.position
		if offset.length()>1000:continue
		if offset.length()>90:puppet.velocity=offset.normalized()*35
		else:puppet.velocity=offset.cross(Vector3.UP).normalized()*18
		puppet.move_and_slide();actor.position=puppet.position;state.velocity=puppet.velocity
		if offset.length()>0.01:puppet.look_at(body.position,Vector3.UP if absf(offset.normalized().dot(Vector3.UP))<0.99 else Vector3.RIGHT)
		_enemy_timers[actor.name]=maxf(0,_enemy_timers.get(actor.name,1.5)-delta)
		var query:=PhysicsRayQueryParameters3D.create(puppet.position,body.position,1|2|4|8,_exclude(puppet,actor));query.collide_with_areas=true
		var hit:=get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty() or (hit.collider!=body and hit.collider!=hurtboxes[player.name]):continue
		if offset.length()<650 and _enemy_timers[actor.name]<=0 and state.try_fire():
			_enemy_timers[actor.name]=1.2
			HitPipeline.resolve_hitscan(get_world_3d().direct_space_state,puppet.position,body.position-puppet.position,_action(state.stats.damage*state.damage_scale,650),str(actor.name),&"pirate_pulse",_exclude(puppet,actor))
		if offset.length()>120 and offset.length()<500 and _enemy_timers[actor.name]>0.5 and state.try_missile():_launch_missile(actor,puppet,player)

func jump_cost(destination:int) -> int:
	var base:int=int(ROUTES.get("%d:%d"%[sector,destination],0))
	return ceili(base*ship.stats.fuel_factor) if base>0 else -1
func _hostile_nearby() -> bool:
	for index in enemies.size():
		if index/2+1==sector and not enemies[index].get_node("StarshipComponent").dead and enemies[index].position.distance_to(body.position)<350:return true
	return false
func request_jump(destination:int) -> bool:
	var cost:int=jump_cost(destination)
	if not _can_act() or docked or jump_destination>=0 or cost<0 or ship.fuel<cost or ship.velocity.length()>15 or _hostile_nearby():_message="Jump denied: connected route, fuel, speed <=15 and clear space within 350m required.";return false
	jump_destination=destination;jump_remaining=2.5;_reset_input();_close_overlay();_message="Drive charging. J cancels; incoming damage interrupts."
	return true
func _cancel_jump() -> void:
	if jump_destination>=0:_message="Jump interrupted. Fuel preserved."
	jump_destination=-1;jump_remaining=0
func _step_jump(delta:float) -> void:
	if jump_destination<0:return
	if _hostile_nearby() or ship.dead:_cancel_jump();return
	jump_remaining=maxf(0,jump_remaining-delta)
	if jump_remaining<=0:_complete_jump()
func _complete_jump() -> void:
	var destination:int=jump_destination;var cost:int=jump_cost(destination)
	_cancel_jump()
	if cost<0 or ship.fuel<cost:return
	if await _mount_sector(destination,true):ship.fuel-=cost;_message="Arrived. Fuel committed."
func _mount_sector(destination:int,reposition:bool=true) -> bool:
	if transitioning:return false
	transitioning=true;_reset_input();_clear_projectiles()
	var previous:int=sector;var old_position:Vector3=player.position;var old_velocity:Vector3=ship.velocity
	var next:int=clampi(destination,0,2)
	await streamer.update_origin(CENTERS[next])
	if streamer.loaded_cells()!=[StringName("flight_%d"%next)]:
		await streamer.update_origin(CENTERS[previous]);player.position=old_position;body.position=old_position;ship.velocity=old_velocity;transitioning=false;_message="Sector load failed; travel was not charged.";return false
	sector=next
	if reposition:player.position=CENTERS[sector]+Vector3(0,0,80);ship.velocity=Vector3.ZERO;ship.attitude=Vector3.ZERO;docked=false
	body.position=player.position;body.rotation=ship.attitude
	_sync_enemies();target_index=-1;lock_seconds=0
	await get_tree().physics_frame
	transitioning=false;_sync_mouse()
	return true
func _sync_enemies() -> void:
	for actor in enemies:hurtboxes.erase(actor.name)
	for puppet:Node in enemy_bodies.values():remove_child(puppet);puppet.queue_free()
	enemy_bodies.clear()
	for index in enemies.size():
		var actor:SKEntity=enemies[index]
		if index/2+1!=sector or actor.get_node("StarshipComponent").dead:continue
		enemy_bodies[actor.name]=_make_body(actor,true)
		if not _enemy_timers.has(actor.name):_enemy_timers[actor.name]=1.5
func _enemy_destroyed(index:int) -> void:
	if not rewards[index]:rewards[index]=true;credits+=35
	var actor:SKEntity=enemies[index]
	if enemy_bodies.has(actor.name):var puppet:Node=enemy_bodies[actor.name];remove_child(puppet);puppet.queue_free();enemy_bodies.erase(actor.name);hurtboxes.erase(actor.name)
	if target_index==index:lock_seconds=0
func _clear_projectiles() -> void:
	if not is_instance_valid(_projectiles):return
	for node in _projectiles.get_children():_projectiles.remove_child(node);node.queue_free()
	_beam_time=0

func interact() -> bool:
	if not _can_act() or jump_destination>=0:return false
	if docked:
		docked=false;body.position=CENTERS[0]+Vector3(0,0,80);player.position=body.position;ship.velocity=Vector3.ZERO;_close_overlay();_message="Launched. M opens the route chart.";return true
	if sector==0 and body.position.distance_to(CENTERS[0])<35 and ship.velocity.length()<=8:
		docked=true;ship.velocity=Vector3.ZERO;body.position=CENTERS[0]+Vector3(0,0,28);player.position=body.position;_clear_projectiles();_reset_input()
		if cargo and relay_online and not completed:credits+=250;completed=true;_message="CONTRACT COMPLETE — cruiser route restored; 250 credits awarded."
		_open_overlay("hangar");return true
	if sector>0 and body.position.distance_to(CENTERS[sector]+Vector3(0,0,-240 if sector==1 else -200))<45:
		for index in range((sector-1)*2,sector*2):
			if not enemies[index].get_node("StarshipComponent").dead:_message="Clear the sector's two pirates first.";return false
		if sector==1 and not cargo:cargo=true;credits+=75;ship.fuel=minf(ship.stats.max_fuel,ship.fuel+25);_message="Black box recovered: 75 credits and 25 jump fuel.";return true
		if sector==2 and cargo and not relay_online:relay_online=true;_message="Relay online. Return to Astra Anchorage and dock.";return true
	_message="E: slow dock at anchorage, salvage the cleared derelict, or activate the cleared relay."
	return false
func fit_module(id:String) -> bool:
	if not ready_to_play or transitioning or get_tree().paused or ship.dead or not docked:return false
	var module:ShipModuleDefinition=ship.loadout.catalog.get(id)
	if module==null:return false
	var proposal:Dictionary=ship.loadout.fitted.duplicate();proposal[str(module.slot)]=id
	if not ship.loadout.valid_configuration(proposal):_message=ship.loadout.error;return false
	var price:int=0 if owned.has(id) else module.price
	if credits<price:_message="Insufficient credits.";return false
	# Validation finishes before any currency/ownership mutation.
	if not ship.refit(proposal):return false
	credits-=price
	if not owned.has(id):owned.append(id)
	_draw_ship(_model,PAINTS[paint],ship);_message="Module fitted. Existing damage and pools preserved.";return true
func set_paint(id:String) -> bool:
	if not docked or not _can_act() or not PAINTS.has(id):return false
	paint=id;_draw_ship(_model,PAINTS[paint],ship);return true
func service(kind:String) -> bool:
	if not docked or not ready_to_play or transitioning or get_tree().paused or ship.dead:return false
	var cost:int=0
	match kind:
		"repair":cost=ceili(ship.stats.max_hull-ship.hull)
		"fuel":cost=ceili(ship.stats.max_fuel-ship.fuel)
		"missiles":cost=(6-ship.missiles)*25
		_:return false
	if cost<=0 or credits<cost:_message="Service unavailable or insufficient credits.";return false
	credits-=cost
	match kind:
		"repair":ship.hull=ship.stats.max_hull
		"fuel":ship.fuel=ship.stats.max_fuel
		"missiles":ship.missiles=6
	_message="Service complete: %d credits."%cost;return true

func _make_ui() -> void:
	var canvas:=CanvasLayer.new();add_child(canvas)
	_hud=Label.new();_hud.position=Vector2(20,16);_hud.add_theme_font_size_override("font_size",17);canvas.add_child(_hud)
	_overlay=PanelContainer.new();_overlay.position=Vector2(20,220);_overlay.size=Vector2(900,470);canvas.add_child(_overlay);_overlay.hide()
	var panel_style:=StyleBoxFlat.new();panel_style.bg_color=Color("101925");panel_style.content_margin_left=12;panel_style.content_margin_right=12;panel_style.content_margin_top=8;panel_style.content_margin_bottom=8
	_overlay.add_theme_stylebox_override("panel",panel_style)
	var crosshair:=Label.new();crosshair.text="+";crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER);canvas.add_child(crosshair)
	var pause_canvas:=CanvasLayer.new();pause_canvas.layer=20;add_child(pause_canvas)
	pause_menu=PauseMenu.new();pause_menu.title_text="STARLANE FRONTIER";pause_menu.encounter=self;pause_menu.pause_changed.connect(func(_paused):_reset_input();_sync_mouse());pause_canvas.add_child(pause_menu)
func _button(parent:Node,text:String,callback:Callable) -> void:
	var button:=Button.new();button.text=text;button.custom_minimum_size=Vector2(310,32);button.pressed.connect(callback);parent.add_child(button)
func _open_overlay(kind:String) -> void:
	if not ready_to_play or get_tree().paused or ship.dead:return
	if kind=="hangar" and not docked:_message="Dock at Astra Anchorage to refit.";return
	_overlay_kind=kind;_reset_input()
	for child in _overlay.get_children():_overlay.remove_child(child);child.queue_free()
	var column:=VBoxContainer.new();column.add_theme_constant_override("separation",6);_overlay.add_child(column)
	var title:=Label.new();title.text="ASTRA ANCHORAGE / HANGAR" if kind=="hangar" else "STAR CHART / CONNECTED ROUTES";title.add_theme_font_size_override("font_size",23);column.add_child(title)
	var info:=Label.new();info.text="Credits %d / Power %.0f of 14 / Mass %.0f / Cruise %.0f / Hull %.0f / Shield %.0f\n%s"%[credits,ship.stats.power,ship.stats.mass,ship.stats.speed,ship.stats.max_hull,ship.stats.max_shield,_message];column.add_child(info)
	if kind=="hangar":
		var grid:=GridContainer.new();grid.columns=2;column.add_child(grid)
		for id:String in ship.loadout.catalog:
			var module:ShipModuleDefinition=ship.loadout.catalog[id]
			var label:String="%s: %s [%s]"%[module.slot,module.display_name,"FITTED" if ship.loadout.fitted[str(module.slot)]==id else ("owned" if owned.has(id) else str(module.price)+" cr")]
			_button(grid,label,func():fit_module(id);_open_overlay("hangar"))
		var colors:=HBoxContainer.new();column.add_child(colors)
		for id:String in PAINTS:_button(colors,id,func():set_paint(id);_open_overlay("hangar"));colors.get_child(-1).custom_minimum_size.x=100
		var services:=HBoxContainer.new();column.add_child(services)
		for pair in [["repair","Repair hull"],["fuel","Refuel"],["missiles","Rearm missiles"]]:_button(services,pair[1],func():service(pair[0]);_open_overlay("hangar"));services.get_child(-1).custom_minimum_size.x=180
		_button(column,"Launch / E",interact)
	else:
		var routes:=Label.new();routes.text="Anchorage <-> Belt <-> Relay\nFuel is spent only on arrival. Damage interrupts charging. Brake to <=15.\nClear hostiles within 350m before charging. J cancels a charge.";column.add_child(routes)
		for destination in 3:
			if jump_cost(destination)>0:_button(column,"Jump to %s / %d fuel"%[["Anchorage","Belt","Relay"][destination],jump_cost(destination)],request_jump.bind(destination))
	_button(column,"Close",_close_overlay);_overlay.show();_sync_mouse()
func _close_overlay() -> void:_overlay.hide();_overlay_kind="";_sync_mouse()
func _update_hud() -> void:
	var target:SKEntity=_target()
	_hud.text="STARLANE FRONTIER / %s / %s\nHull %.0f / %.0f   Shield %.0f / %.0f   Energy %.0f   Fuel %.0f   Missiles %d   Speed %.1f\nCredits %d   Cargo %s   Relay %s   Target %s / Lock %.1fs\nWASD thrust  R/F vertical  Z/C roll  Mouse steer  Space brake  Shift boost\nLMB cannon  Q target  RMB missile  M chart  H hangar  E dock/interact  J cancel jump\nF5/F9 save/load  Enter restart  Esc pause\n%s"%[["ASTRA ANCHORAGE","DEBRIS BELT","JUMP RELAY"][sector],"DESTROYED" if ship.dead else ("CONTRACT COMPLETE" if completed else ("DOCKED" if docked else ("CHARGING %.1fs"%jump_remaining if jump_destination>=0 else "FLIGHT"))),ship.hull,ship.stats.max_hull,ship.shield,ship.stats.max_shield,ship.energy,ship.fuel,ship.missiles,ship.velocity.length(),credits,"SECURED" if cargo else "PENDING","ONLINE" if relay_online else "OFFLINE",str(target.name) if target else "NONE",lock_seconds,_message]

func _input(event:InputEvent) -> void:
	if event is InputEventKey and not event.echo:
		if not event.pressed:_held.erase(event.physical_keycode)
		if event.pressed and event.physical_keycode==KEY_ESCAPE and _overlay.visible:_close_overlay();get_viewport().set_input_as_handled()
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and not event.pressed:_fire_held=false
func _unhandled_input(event:InputEvent) -> void:
	if not ready_to_play:return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_F5:save_run()
			KEY_F9:load_run()
			KEY_ENTER:restart()
			KEY_M:_open_overlay("chart")
			KEY_H:_open_overlay("hangar")
			KEY_E:interact()
			KEY_Q:cycle_target()
			KEY_J:_cancel_jump()
		if _can_pilot():_held[event.physical_keycode]=true
	if event is InputEventMouseMotion and _can_pilot():
		body.rotate_object_local(Vector3.UP,-event.relative.x*0.0025);body.rotate_object_local(Vector3.RIGHT,-event.relative.y*0.0025);body.transform.basis=body.transform.basis.orthonormalized();ship.attitude=body.rotation
	if event is InputEventMouseButton and _can_pilot():
		if event.button_index==MOUSE_BUTTON_LEFT:_fire_held=event.pressed
		if event.button_index==MOUSE_BUTTON_RIGHT and event.pressed:fire_missile()

func save_run() -> bool:
	if transitioning:return false
	player.position=body.position;ship.attitude=body.rotation
	return SaveSystem.save(save_slot)
func load_run() -> bool:return SaveSystem.load_slot(save_slot) if not transitioning else false
func save() -> Dictionary:
	return {"sector":sector,"docked":docked,"credits":credits,"owned":owned.duplicate(),"paint":paint,"cargo":cargo,"relay":relay_online,"completed":completed,"rewards":rewards.duplicate(),"jump_destination":jump_destination,"jump_remaining":jump_remaining,"enemy_timers":_enemy_timers.duplicate()}
func _number(value:Variant,maximum:float,fallback:float=0) -> float:
	return clampf(float(value),0,maximum) if typeof(value) in [TYPE_INT,TYPE_FLOAT] and is_finite(float(value)) else fallback
func load_data(data:Dictionary) -> void:
	_reset_input();_close_overlay();_clear_projectiles()
	sector=int(_number(data.get("sector",0),2));credits=int(_number(data.get("credits",450),1000000000))
	owned=StarshipLoadout.STARTER.values().duplicate()
	var saved_owned:Variant=data.get("owned",[])
	if saved_owned is Array:
		for id in saved_owned:
			if ship.loadout.catalog.has(str(id)) and not owned.has(str(id)):owned.append(str(id))
	ship.reconcile_ownership(owned)
	paint=str(data.get("paint","cyan"))
	if not PAINTS.has(paint):paint="cyan"
	cargo=bool(data.get("cargo",false));relay_online=bool(data.get("relay",false));completed=bool(data.get("completed",false)) and cargo and relay_online
	var saved_rewards:Variant=data.get("rewards",[])
	for i in 4:rewards[i]=bool(saved_rewards[i]) if saved_rewards is Array and saved_rewards.size()>i else false
	docked=bool(data.get("docked",false)) and sector==0 and not ship.dead
	if not player.position.is_finite() or player.position.distance_to(CENTERS[sector])>1400:player.position=CENTERS[sector]+Vector3(0,0,80)
	if docked:player.position=CENTERS[0]+Vector3(0,0,28);ship.velocity=Vector3.ZERO
	var destination:Variant=data.get("jump_destination",-1)
	jump_destination=int(destination) if typeof(destination) in [TYPE_INT,TYPE_FLOAT] and is_finite(float(destination)) and float(destination)>=0 and float(destination)<=2 else -1
	jump_remaining=_number(data.get("jump_remaining",0),2.5)
	if docked or ship.dead or jump_destination<0 or jump_destination>2 or jump_cost(jump_destination)<0 or ship.fuel<jump_cost(jump_destination):_cancel_jump()
	_enemy_timers.clear();var timers:Variant=data.get("enemy_timers",{})
	for actor in enemies:_enemy_timers[actor.name]=_number(timers.get(str(actor.name),1.5),2,1.5) if timers is Dictionary else 1.5
	_draw_ship(_model,PAINTS[paint],ship);_mount_sector(sector,false)
func reset_data() -> void:load_data({})
func restart() -> void:
	if not transitioning:SaveSystem.restore_snapshot(_baseline.duplicate(true))
func _notification(what:int) -> void:
	if what==NOTIFICATION_APPLICATION_FOCUS_OUT and ready_to_play and is_instance_valid(pause_menu):pause_menu.open()
func _exit_tree() -> void:
	if is_instance_valid(body) and GameInfo.world_origin==body:GameInfo.world_origin=null
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
